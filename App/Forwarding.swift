import Foundation
import HealthKit

struct ForwardRule: Identifiable, Codable {
  let route: Transfer
  let since: Date
  var status: String?
  var failed = false
  var id: String { route.id }
}

enum HealthWriter {
  static func authorize(_ ask: Bool) async throws {
    guard HKHealthStore.isHealthDataAvailable() else { throw SyncIssue.unavailable }
    let store = HKHealthStore()
    let types: Set<HKSampleType> = [
      HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning),
    ]
    if ask {
      try await store.requestAuthorization(
        toShare: types, read: [HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning)])
    }
    guard types.allSatisfy({ store.authorizationStatus(for: $0) == .sharingAuthorized }) else {
      throw SyncIssue.refused
    }
  }

  static func send(_ run: Run) async throws -> (String, Bool) {
    let store = HKHealthStore()
    let distance = HKQuantityType(.distanceWalkingRunning)
    let start = run.start
    let end = start.addingTimeInterval(Double(run.seconds))
    let range = HKQuery.predicateForSamples(
      withStart: start.addingTimeInterval(-46), end: start.addingTimeInterval(46),
      options: .strictStartDate)
    let pred = NSCompoundPredicate(andPredicateWithSubpredicates: [
      HKQuery.predicateForWorkouts(with: .running), range,
    ])
    let query = HKSampleQueryDescriptor(
      predicates: [.workout(pred)], sortDescriptors: [SortDescriptor(\.startDate)])
    let marker = Transfer.marker(run)
    for workout in try await query.result(for: store) {
      if workout.metadata?[HKMetadataKeySyncIdentifier] as? String == marker {
        return (workout.uuid.uuidString, false)
      }
      guard
        let meters = workout.statistics(for: distance)?.sumQuantity()?.doubleValue(for: .meter())
      else { throw SyncIssue.refused }
      let other = Run(
        title: "", start: workout.startDate, km: meters / 1000, seconds: Int(workout.duration),
        source: Feed.health.name)
      if Transfer.same(run, other) { return (workout.uuid.uuidString, false) }
    }
    let cfg = HKWorkoutConfiguration()
    cfg.activityType = .running
    let builder = HKWorkoutBuilder(healthStore: store, configuration: cfg, device: nil)
    do {
      try await builder.beginCollection(at: start)
      try await builder.addMetadata([
        HKMetadataKeySyncIdentifier: marker, HKMetadataKeySyncVersion: 1,
      ])
      let sample = HKQuantitySample(
        type: distance, quantity: HKQuantity(unit: .meter(), doubleValue: run.km * 1000),
        start: start, end: end)
      try await builder.addSamples([sample])
      try await builder.endCollection(at: end)
      guard let saved = try await builder.finishWorkout() else { throw SyncIssue.unavailable }
      return (saved.uuid.uuidString, true)
    } catch {
      builder.discardWorkout()
      throw error
    }
  }
}

extension Store {
  func ready(_ route: Transfer) -> Bool {
    !demo && !tempMode && !locked && Transfer.all.contains(route) && connection(route.from) != nil
      && connection(route.to) != nil
  }
  func disable(_ route: Transfer) {
    guard !busy else { return }
    var p = personal
    p.rules?.removeAll { $0.route == route }
    save(p)
  }
  func startTransfer(_ route: Transfer, ids: [UUID], enable: Bool) async -> String {
    guard ready(route), !busy else { return "请先在个人记录中连接这两个来源。" }
    busy = true
    defer {
      busy = false
      forwarding = nil
    }
    do {
      if route.to == .health { try await HealthWriter.authorize(true) }
      if enable {
        var p = personal
        let old = p.rules ?? []
        if !old.contains(where: { $0.route == route }) {
          p.rules = old + [ForwardRule(route: route, since: .now)]
          guard save(p) else { return "保存自动同步规则失败。" }
        }
      }
      if ids.isEmpty { return "已开启。今后从\(route.from.name)同步到的新跑步将写入\(route.to.name)。" }
      let selected = Set(ids)
      let items = route.pending(personal.runs, since: .distantPast).filter {
        selected.contains($0.id)
      }
      return await forward(items, via: route).0
    } catch { return "请在 Apple 健康中允许写入锻炼和步行跑步距离。" }
  }
  func forwardNew(_ refreshed: Set<Feed>, background: Bool) async -> [String] {
    var reports = [String]()
    for rule in personal.rules ?? [] where refreshed.contains(rule.route.from) && ready(rule.route)
    {
      guard !Task.isCancelled else { break }
      let route = rule.route
      let items = route.pending(personal.runs, since: rule.since)
      guard !items.isEmpty else { continue }
      let (summary, failed) = await forward(Array(items.prefix(background ? 2 : 12)), via: route)
      reports.append(route.name + " · " + summary)
      var p = personal
      if let i = p.rules?.firstIndex(where: { $0.route == route }) {
        p.rules?[i].status = summary
        p.rules?[i].failed = failed
        save(p)
      }
    }
    return reports
  }
  private func forward(_ items: [Run], via route: Transfer) async -> (String, Bool) {
    guard ready(route) else { return ("连接已变更，请重新选择。", true) }
    forwarding = route
    syncing = nil
    defer { forwarding = nil }
    var sent = 0
    var skipped = 0
    do {
      var intervals: IntervalsFeed?
      var existing = [IntervalsFeed.Activity]()
      if route.to == .intervals {
        guard let owner = connection(.intervals)?.accountID else { throw SyncIssue.credentials }
        let client = IntervalsFeed(key: try Vault.access(.intervals), send: SyncJob.send)
        _ = try await client.owner(owner)
        if let oldest = items.map(\.start).min(), let newest = items.map(\.start).max() {
          existing = try await client.list(
            since: day(-1, from: oldest), through: day(1, from: newest))
        }
        intervals = client
      } else {
        try await HealthWriter.authorize(false)
      }
      for run in items {
        try Task.checkCancellation()
        let result: (String, Bool)
        if let intervals {
          if let duplicate = existing.first(where: { row in
            row.external_id == Transfer.marker(run)
              || row.record().map { Transfer.same(run, $0) } == true
          }), let id = duplicate.id {
            result = (id, false)
          } else {
            result = (try await intervals.write(run), true)
          }
        } else {
          result = try await HealthWriter.send(run)
        }
        if result.1 { sent += 1 } else { skipped += 1 }
        var p = personal
        guard let i = p.runs.firstIndex(where: { $0.id == run.id }) else { throw SyncIssue.badData }
        let links = p.runs[i].linkedIDs ?? []
        p.runs[i].linkedIDs = links + [route.to.name + ":" + result.0]
        guard save(p) else { return ("目标端已处理，本机保存失败。请先重新同步。", true) }
      }
      return ("写入 \(sent) 次 · 已有 \(skipped) 次", false)
    } catch {
      let detail = (error as? SyncIssue)?.localizedDescription ?? "请检查网络与权限，重新同步后再试。"
      return ("已写入 \(sent) 次，已有 \(skipped) 次，其余未确认。" + detail, true)
    }
  }
}
