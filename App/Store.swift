import CoreLocation
import Foundation
import FoundationModels
import HealthKit
import SwiftUI

enum Module: String, Codable, CaseIterable, Identifiable {
  case volume = "跑量与目标"
  case recent = "最近跑步"
  case calendar = "训练日历"
  var id: Self { self }
  var icon: String {
    switch self {
    case .volume: "chart.bar.fill"
    case .recent: "figure.run"
    case .calendar: "calendar"
    }
  }
}

struct Profile: Codable {
  var runs: [Run] = []
  var goal = 35
  var minutes = 25
  var status = Feeling.normal
  var checkIn: Date?
  var order = Module.allCases
  var routes = true
  var rules: [ForwardRule]?
  var heartZones: ZoneLimits?
  var straps: [StrapSummary]?
  var connections: [String: Connection]?
}
@MainActor @Observable final class Store {
  var tab = 0
  var now = Date()
  var personal = Profile()
  var sample = Profile(runs: Sample.runs())
  var demo = true
  var busy = false
  var message: String?
  var error: String?
  var locked = false
  var tempMode = false
  var syncing: Feed?
  var forwarding: Transfer?
  var lastAttempt: Date?
  var lastSyncSummary: String?
  var coachModel = ModelConfig()
  var recovery: Recovery?
  var showInsights = false
  var previewHeart = false
  var heartFacts: (date: Date, text: String)?
  var previewFocus = false
  var previewSettings = false
  var previewCenter = false
  var previewExchange = false
  private var folder: URL {
    URL.applicationSupportDirectory.appending(path: "RunTrace", directoryHint: .isDirectory)
  }
  private var url: URL { folder.appending(path: "profile.json") }
  var profile: Profile { demo ? sample : personal }
  var runs: [Run] { profile.runs }
  var feeling: Feeling {
    guard let stamp = profile.checkIn, Calendar.current.isDate(stamp, inSameDayAs: now) else {
      return .normal
    }
    return profile.status
  }
  var analysis: Analysis {
    Analysis(runs: runs, feeling: feeling, available: profile.minutes, now: now)
  }
  init() {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if args.contains("-preview") {
        tempMode = true
        showInsights = args.contains("-insights")
        previewHeart = args.contains("-heart")
        previewFocus = args.contains("-detail")
        previewSettings = args.contains("-models")
        previewCenter = args.contains("-center")
        previewExchange = args.contains("-exchange")
        if let i = args.firstIndex(of: "-tab"), args.indices.contains(i + 1) {
          tab = Int(args[i + 1]) ?? 0
        }
        return
      }
    #endif
    loadModel()
    if FileManager.default.fileExists(atPath: url.path) {
      do {
        personal = try JSONDecoder().decode(Profile.self, from: Data(contentsOf: url))
        demo = false
      } catch {
        locked = true
        self.error = "暂时无法读取本机记录。已暂停写入，请解锁设备后重启。"
      }
    }
  }
  @discardableResult func save(_ p: Profile) -> Bool {
    guard !locked else { return false }
    do {
      if !tempMode {
        var dir = folder
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try JSONEncoder().encode(p).write(to: url, options: [.atomic, .completeFileProtection])
      }
      personal = p
      return true
    } catch {
      self.error = "保存失败，原有数据未改动。请检查剩余空间并重试。"
      return false
    }
  }
  func change(_ update: (inout Profile) -> Void) {
    if demo {
      update(&sample)
    } else {
      var p = personal
      update(&p)
      save(p)
    }
  }
  func toggleDemo() {
    if demo && !save(personal) { return }
    recovery = nil
    heartFacts = nil
    demo.toggle()
    message = nil
  }
  func check(_ f: Feeling) {
    change {
      $0.status = f
      $0.checkIn = .now
    }
  }
  func clear() {
    guard !busy && !locked else { return }
    do {
      if !tempMode {
        for f in Feed.allCases where f != .health { try Vault.remove(f) }
        try Vault.remove(nil)
      }
    } catch {
      message = error.localizedDescription
      return
    }
    lastSyncSummary = nil
    recovery = nil
    heartFacts = nil
    coachModel = ModelConfig()
    cancelBackground()
    if save(Profile()) { message = "本机记录已清空，原始文件和 Apple 健康未改动。" }
  }
  func ingest(_ fetch: @escaping @Sendable () async throws -> ([Run], Int)) async {
    guard !busy && !locked else { return }
    busy = true
    message = nil
    defer { busy = false }
    do {
      let (newRuns, failures) = try await fetch()
      guard !newRuns.isEmpty else {
        message = "没有读到跑步记录。请检查授权或换一个文件。"
        return
      }
      var p = personal
      let report = Library.merge(newRuns, into: &p.runs)
      guard !p.runs.isEmpty else {
        message = "没有有效记录。请检查时间、距离和时长。"
        return
      }
      if save(p) {
        demo = false
        message = report.info + (failures > 0 ? "另有 \(failures) 项读取失败。" : "")
      }
    } catch { message = error.localizedDescription }
  }
}

enum Sources {
  static func files(_ urls: [URL]) async throws -> ([Run], Int) {
    var runs = [Run]()
    var failures = 0
    var total = 0
    guard urls.count <= 250 else { throw FileIssue.limit }
    for url in urls {
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      do {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: RunFile.maxSize + 1) else {
          throw FileIssue.format
        }
        total += data.count
        let parsed = try RunFile.parse(data, ext: url.pathExtension)
        for var item in parsed {
          item.simplify()
          runs.append(item)
        }
      } catch {
        if urls.count == 1 { throw error }
        failures += 1
      }
      if total > 128 * 1024 * 1024 || runs.count > 15000 { throw FileIssue.limit }
    }
    return (runs, failures)
  }
  static func health(state: Connection, authorize: Bool, existing: [Run]) async throws -> ChangeSet
  {
    guard HKHealthStore.isHealthDataAvailable() else { throw HKError(.errorHealthDataUnavailable) }
    let store = HKHealthStore()
    let distance = HKQuantityType(.distanceWalkingRunning)
    let read: Set<HKObjectType> = [
      HKWorkoutType.workoutType(), HKSeriesType.workoutRoute(), distance, HealthReader.pulse,
    ]
    if authorize { try await store.requestAuthorization(toShare: [], read: read) }
    let anchor = try state.anchor.flatMap {
      try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0)
    }
    let running = HKQuery.predicateForWorkouts(with: .running)
    let query = HKAnchoredObjectQueryDescriptor(predicates: [.workout(running)], anchor: anchor)
    let result = try await query.result(for: store)
    var workouts = result.addedSamples
    // Route samples can arrive after their workout. Revisit recent missing routes independently.
    if anchor != nil {
      let filter = HKQuery.predicateForSamples(
        withStart: day(-7), end: nil, options: .strictStartDate)
      let recent = HKSampleQueryDescriptor(
        predicates: [
          .workout(NSCompoundPredicate(andPredicateWithSubpredicates: [running, filter]))
        ], sortDescriptors: [SortDescriptor(\.startDate)])
      let ids = Set(workouts.map(\.uuid))
      let complete = Set(existing.filter { $0.hasPath }.flatMap(\.identities))
      for w in try await recent.result(for: store)
      where !ids.contains(w.uuid) && !complete.contains("Apple 健康:" + w.uuid.uuidString) {
        workouts.append(w)
      }
    }
    var next = state
    next.anchor = try NSKeyedArchiver.archivedData(
      withRootObject: result.newAnchor, requiringSecureCoding: true)
    var runs = [Run]()
    var failures = 0
    for workout in workouts {
      try Task.checkCancellation()
      guard
        let meters = workout.statistics(for: distance)?.sumQuantity()?.doubleValue(for: .meter()),
        meters > 0
      else {
        failures += 1
        continue
      }
      var run = Run(
        title: "跑步训练", start: workout.startDate, km: meters / 1000, seconds: Int(workout.duration),
        source: "Apple 健康", externalID: workout.uuid.uuidString)
      if let value = workout.statistics(for: HealthReader.pulse)?.averageQuantity()?.doubleValue(
        for: HealthReader.bpm), (25...250).contains(value)
      {
        run.pulse = Int(value.rounded())
      }
      do { run.segments = try await HealthReader.route(workout, store: store) } catch {
        failures += 1
      }
      run.simplify()
      runs.append(run)
    }
    if failures > 0 { next.anchor = state.anchor }
    return ChangeSet(runs: runs, state: next, skipped: failures)
  }
}

extension Store {
  func loadModel() {
    guard !tempMode, let raw = try? Vault.access(nil),
      let config = try? JSONDecoder().decode(ModelConfig.self, from: Data(raw.utf8))
    else { return }
    coachModel = config
  }
  func setModel(_ config: ModelConfig) throws {
    let c = config.remote ? try config.checked() : config
    if !tempMode {
      if c == ModelConfig() {
        try Vault.remove(nil)
      } else {
        try Vault.write(String(decoding: try JSONEncoder().encode(c), as: UTF8.self), for: nil)
      }
    }
    coachModel = c
  }
}

enum DeviceCoach {
  static var issue: String? {
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available:
      return model.supportsLocale(Locale(identifier: "zh-Hans")) ? nil : "端侧模型暂不支持简体中文。"
    case .unavailable(.modelNotReady): return "Apple 端侧模型尚未准备好。"
    case .unavailable(.deviceNotEligible): return "当前设备不支持 Apple 端侧模型。"
    case .unavailable: return "Apple 智能未开启或当前不可用。"
    @unknown default: return "端侧模型暂时不可用。"
    }
  }
  static func explain(_ prompt: String) async throws -> String {
    let session = LanguageModelSession(
      model: SystemLanguageModel.default, instructions: Brief.instructions)
    return try await session.respond(
      to: prompt, options: GenerationOptions(temperature: 0.25, maximumResponseTokens: 500)
    ).content
  }
}
