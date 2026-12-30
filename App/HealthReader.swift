import CoreLocation
import Foundation
import HealthKit

enum HealthReader {
  static let pulse = HKQuantityType(.heartRate)
  static let bpm = HKUnit.count().unitDivided(by: .minute())
  static func samples(_ store: HKHealthStore, _ type: HKSampleType, _ predicate: NSPredicate)
    async throws -> [HKSample]
  {
    try await withCheckedThrowingContinuation { continuation in
      let q = HKSampleQuery(
        sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit,
        sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
      ) { _, rows, error in
        if let error {
          continuation.resume(throwing: error)
        } else {
          continuation.resume(returning: rows ?? [])
        }
      }
      store.execute(q)
    }
  }

  // Use one source per metric throughout the comparison window.
  private static func select(_ input: [HKSample], coros: Bool = false) -> [HKSample] {
    let groups = Dictionary(grouping: input) { $0.sourceRevision.source.bundleIdentifier }
    if coros {
      return groups.filter { pair in
        let source = pair.value.first?.sourceRevision.source
        let name = source?.name.lowercased() ?? ""
        return pair.key.lowercased().contains("coros") || name.contains("coros")
          || name.contains("高驰")
      }.values.max(by: { $0.count < $1.count }) ?? []
    }
    let apple = groups.filter { $0.key.hasPrefix("com.apple.") }
    return (apple.isEmpty ? groups : apple).values.max(by: { $0.count < $1.count }) ?? []
  }
  static func recovery(_ date: Date, corosOnly: Bool = false) async throws -> Recovery {
    guard HKHealthStore.isHealthDataAvailable() else { throw SyncIssue.unavailable }
    let store = HKHealthStore()
    let sleep = HKCategoryType(.sleepAnalysis)
    let variability = HKQuantityType(.heartRateVariabilitySDNN)
    let resting = HKQuantityType(.restingHeartRate)
    let read: Set<HKObjectType> = corosOnly ? [sleep] : [sleep, variability, resting]
    try await store.requestAuthorization(toShare: [], read: read)
    try Task.checkCancellation()
    let period = HKQuery.predicateForSamples(
      withStart: day(-29, from: date), end: date, options: [])
    var out = Recovery(.health, date: date)
    let allSleep = (try? await samples(store, sleep, period)) ?? []
    let asleep = allSleep.filter { sample in
      guard let v = (sample as? HKCategorySample)?.value else { return false }
      return [
        HKCategoryValueSleepAnalysis.asleepCore.rawValue,
        HKCategoryValueSleepAnalysis.asleepDeep.rawValue,
        HKCategoryValueSleepAnalysis.asleepREM.rawValue,
        HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue,
      ].contains(v)
    }
    let sleepRows = select(asleep, coros: corosOnly)
    let intervals = sleepRows.filter { $0.endDate > $0.startDate }.map {
      DateInterval(start: $0.startDate, end: $0.endDate)
    }
    for i in -28...0 {
      let from = Calendar.current.date(
        bySettingHour: 12, minute: 0, second: 0, of: day(i - 1, from: date))!
      let until = Calendar.current.date(
        bySettingHour: 12, minute: 0, second: 0, of: day(i, from: date))!
      let hours = Recovery.sleepHours(intervals, from: from, until: min(date, until))
      out.add(.sleep, hours, dayKey: Recovery.key(day(i, from: date)))
    }
    if let source = sleepRows.first?.sourceRevision.source.name {
      out.notes.append("睡眠 · " + source)
    }
    if corosOnly { return out }
    for (kind, type) in [(Vital.hrv, variability), (Vital.resting, resting)] {
      try Task.checkCancellation()
      let rows = select((try? await samples(store, type, period)) ?? [])
      if let source = rows.first?.sourceRevision.source.name {
        out.notes.append(kind.rawValue + " · " + source)
      }
      let unit: HKUnit = kind == .hrv ? .secondUnit(with: .milli) : bpm
      for case let sample as HKQuantitySample in rows {
        out.add(
          kind, sample.quantity.doubleValue(for: unit), dayKey: Recovery.key(sample.startDate))
      }
    }
    return out
  }

  static func route(_ workout: HKWorkout, store: HKHealthStore) async throws -> [[Point]] {
    let q = HKSampleQueryDescriptor(
      predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
      sortDescriptors: [SortDescriptor(\.startDate)])
    var result = [[Point]]()
    for route in try await q.result(for: store) {
      var segment = [Point]()
      var last: Date?
      for try await loc in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
        try Task.checkCancellation()
        let p = Point(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
        guard p.valid, loc.horizontalAccuracy >= 0 else { continue }
        if let last, loc.timestamp.timeIntervalSince(last) > 120 {
          if segment.count > 1 { result.append(segment) }
          segment = []
        }
        segment.append(p)
        last = loc.timestamp
      }
      if segment.count > 1 { result.append(segment) }
    }
    return result
  }
  static func detail(_ id: UUID) async throws -> ([[Point]], PulseSeries?) {
    let store = HKHealthStore()
    try await store.requestAuthorization(
      toShare: [], read: [HKObjectType.workoutType(), HKSeriesType.workoutRoute(), pulse])
    let query = HKQuery.predicateForObject(with: id)
    let records = try await samples(store, HKObjectType.workoutType(), query)
    guard let workout = records.first as? HKWorkout, workout.workoutActivityType == .running else {
      throw SyncIssue.refused
    }
    let lines = (try? await route(workout, store: store)) ?? []
    let rates = (try? await samples(store, pulse, HKQuery.predicateForObjects(from: workout))) ?? []
    let data = rates.compactMap { ($0 as? HKQuantitySample)?.quantity.doubleValue(for: bpm) }.filter
    { (25...250).contains($0) }
    return (lines, PulseSeries(data.map { Int($0.rounded()) }))
  }
}

extension Store {
  func detailSources(_ run: Run) -> [Feed] {
    guard !demo, !locked, !tempMode else { return [] }
    return linked.filter { f in
      (f.garmin || f.coros || f == .health)
        && run.identities.contains(where: { $0.hasPrefix(f.name + ":") })
    }
  }
  func supplement(_ id: UUID, from feed: Feed) async -> String {
    guard !busy, let run = personal.runs.first(where: { $0.id == id }),
      detailSources(run).contains(feed),
      let identity = run.identities.first(where: { $0.hasPrefix(feed.name + ":") })
    else { return "请稍后重试，或检查来源是否仍然连接。" }
    busy = true
    defer { busy = false }
    let external = String(identity.dropFirst(feed.name.count + 1))
    do {
      var lines: [[Point]] = []
      var readings: PulseSeries?
      if feed == .health, let uuid = UUID(uuidString: external) {
        (lines, readings) = try await HealthReader.detail(uuid)
      } else if feed.garmin || feed.coros {
        let value = try Vault.access(feed)
        let file: Data
        if feed.garmin {
          file = try await GarminFeed(feed: feed, key: value, send: SyncJob.send).original(external)
        } else {
          file = try await CorosFeed(feed: feed, send: SyncJob.send).original(
            external, value: value)
        }
        let parsed = try FIT.read(FITArchive.unpack(file))
        guard let match = parsed.first(where: { Transfer.same($0, run) }) else {
          throw SyncIssue.invalidArchive
        }
        lines = match.segments
        readings = match.pulseSeries
      }
      try Task.checkCancellation()
      guard !lines.isEmpty || readings != nil else { return "来源没有返回轨迹或运动心率，请检查原始记录和读取权限。" }
      var p = personal
      guard let i = p.runs.firstIndex(where: { $0.id == id }) else { throw SyncIssue.badData }
      var updated = p.runs[i]
      if !lines.isEmpty {
        updated.segments = lines
        updated.routeSource = feed.name
        p.connections?[feed.id]?.pending.removeAll { $0 == external }
        p.connections?[feed.id]?.routeFailures.removeValue(forKey: external)
      }
      if let readings {
        updated.pulseSeries = readings
        updated.pulseSource = feed.name
        if updated.pulse == nil {
          updated.pulse = readings.average
          updated.averagePulseSource = feed.name
        }
      }
      updated.simplify()
      p.runs[i] = updated
      guard save(p) else { return "保存失败，请检查可用空间。" }
      return [lines.isEmpty ? "未返回轨迹" : "已读取轨迹", readings == nil ? "未返回运动心率" : "已读取心率"].joined(
        separator: " · ")
    } catch { return (error as? SyncIssue)?.localizedDescription ?? "读取失败，请检查网络及授权。" }
  }
}
