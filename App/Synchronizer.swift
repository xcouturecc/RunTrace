import BackgroundTasks
import Foundation
import Security
import UIKit

enum Vault {
  private static func item(_ source: Feed?) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "RunTrace") + ".sync",
      kSecAttrAccount as String: source?.id ?? "coach-model",
    ]
  }
  static func access(_ source: Feed?) throws -> String {
    var query = item(source)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var value: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
      let bytes = value as? Data, let str = String(data: bytes, encoding: .utf8)
    else { throw SyncIssue.keychain }
    return str
  }
  static func write(_ value: String, for source: Feed?) throws {
    let query = item(source)
    let fields: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    let result = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
    if result == errSecItemNotFound {
      guard SecItemAdd(query.merging(fields) { _, v in v } as CFDictionary, nil) == errSecSuccess
      else { throw SyncIssue.keychain }
    } else if result != errSecSuccess {
      throw SyncIssue.keychain
    }
  }
  static func remove(_ source: Feed?) throws {
    let status = SecItemDelete(item(source) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw SyncIssue.keychain }
  }
}

enum SyncJob {
  static let name = "studio.runtrace.mobile.refresh"
  static let send: SendRequest = { request, limit in
    try await DirectNetwork.send(request, limit: limit)
  }
  static func pull(
    _ source: Feed, value: String, state: Connection, existing: [Run], authorize: Bool,
    background: Bool
  ) async throws -> ChangeSet {

    switch source {
    case .health:
      return try await Sources.health(state: state, authorize: authorize, existing: existing)
    case .garminCN, .garminGlobal:
      let client = GarminFeed(feed: source, key: value, send: send)
      return try await client.fetch(state: state, existing: existing, budget: background ? 2 : 12)
    case .corosCN, .corosUS:
      return try await CorosFeed(feed: source, send: send).fetch(
        value: value, state: state, existing: existing, budget: background ? 2 : 12)
    case .intervals:
      return try await IntervalsFeed(key: value, send: send).fetch(state: state)
    case .page: return try await PageFeed.fetch(value, state: state, send: send)
    }
  }
}

extension Store {
  var linked: [Feed] { Feed.allCases.filter { connection($0) != nil } }
  func connection(_ f: Feed) -> Connection? { personal.connections?[f.id] }
  var latestRefresh: Date? { linked.compactMap { connection($0)?.checked }.max() }
  var hasSyncIssue: Bool {
    linked.contains { connection($0)?.issue != nil }
      || personal.rules?.contains(where: { $0.failed }) == true
  }
  var automaticFeeds: [Feed] { linked.filter { connection($0)?.automatic == true } }
  func cancelBackground() {
    if !tempMode { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: SyncJob.name) }
  }
  func scheduleBackground() {
    guard !tempMode, !locked else { return }
    if automaticFeeds.isEmpty {
      cancelBackground()
      return
    }
    let req = BGAppRefreshTaskRequest(identifier: SyncJob.name)
    req.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
    // iOS can decline background refresh. Opening the app and manual sync still work.
    try? BGTaskScheduler.shared.submit(req)
  }
  func resume() async {
    now = .now
    if let info = heartFacts, !Calendar.current.isDate(info.date, inSameDayAs: now) {
      heartFacts = nil
    }
    if let data = recovery, !Calendar.current.isDate(data.date, inSameDayAs: now) { recovery = nil }
    guard !tempMode, UIApplication.shared.isProtectedDataAvailable else { return }
    loadModel()
    if locked {
      do {
        let path = URL.applicationSupportDirectory.appending(path: "RunTrace/profile.json")
        personal = try JSONDecoder().decode(Profile.self, from: Data(contentsOf: path))
        locked = false
        error = nil
        demo = false
      } catch { return }
    }
    guard !demo && !automaticFeeds.isEmpty && !busy else { return }
    if let attempt = lastAttempt, now.timeIntervalSince(attempt) < 90 { return }
    await refresh(automatic: true)
  }
  func backgroundRefresh() async {
    guard !tempMode else { return }
    if locked || !UIApplication.shared.isProtectedDataAvailable {
      let req = BGAppRefreshTaskRequest(identifier: SyncJob.name)
      req.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
      try? BGTaskScheduler.shared.submit(req)
      return
    }
    scheduleBackground()
    await refresh(automatic: true, background: true)
  }
  func automatic(_ feed: Feed, _ enabled: Bool) {
    guard !busy else { return }
    var p = personal
    p.connections?[feed.id]?.automatic = enabled
    if save(p) { scheduleBackground() }
  }
  func unlink(_ feed: Feed) {
    guard !busy && !locked else { return }
    do {
      if feed != .health && !tempMode { try Vault.remove(feed) }
      var p = personal
      p.connections?.removeValue(forKey: feed.id)
      p.rules?.removeAll { $0.route.from == feed || $0.route.to == feed }
      if save(p) {
        heartFacts = nil
        if recovery?.source == feed { recovery = nil }
        message = "已断开\(feed.name)，保留已同步记录。"
        lastSyncSummary = nil
        scheduleBackground()
      }
    } catch { message = SyncIssue.keychain.localizedDescription }
  }
  @discardableResult
  func refresh(
    _ feed: Feed? = nil, connecting: String? = nil, range: Int? = nil, account: String? = nil,
    automatic: Bool = false,
    background: Bool = false
  ) async -> Bool {
    guard !locked && !busy else { return false }
    let feeds = feed.map { [$0] } ?? (automatic ? automaticFeeds : linked)
    guard !feeds.isEmpty else { return false }
    busy = true
    message = nil
    lastAttempt = .now
    defer {
      syncing = nil
      busy = false
    }
    var successes = 0
    var added = 0
    var updated = 0
    var failures = [String]()
    var refreshed = Set<Feed>()
    for source in feeds {
      if Task.isCancelled { return false }
      syncing = source
      var state = connection(source) ?? Connection()
      if let range {
        state.rangeDays = range
        state.checked = nil
        state.anchor = nil
        state.etag = nil
        state.modified = nil
      }
      if connecting != nil && source == .page { state = Connection() }
      if !automatic { state.routeFailures = [:] }
      let began = Date()
      do {
        guard !tempMode else { throw SyncIssue.unavailable }
        var value = ""
        if source != .health {
          if let connecting {
            if source.coros {
              value = try await CorosFeed(feed: source, send: SyncJob.send).login(
                account: account ?? "", password: connecting)
            } else {
              value = connecting.trimmingCharacters(in: .whitespacesAndNewlines)
            }
          } else {
            value = try Vault.access(source)
          }
        }
        var result = try await SyncJob.pull(
          source, value: value, state: state, existing: personal.runs,
          authorize: connecting != nil, background: background)
        try Task.checkCancellation()
        if source == .health && result.runs.isEmpty && result.skipped > 0 && connecting != nil {
          message = "暂未读到跑步。请确认已允许读取锻炼与距离，或完成一次跑步后再连接。"
          return false
        }
        var p = personal
        if connecting != nil {
          p.rules?.removeAll { $0.route.from == source || $0.route.to == source }
        }
        let report = Library.merge(result.runs, into: &p.runs)
        if report.failed > 0 && report.failed == result.runs.count { throw SyncIssue.badData }
        result.state.checked = began
        result.state.added = report.added
        result.state.updated = report.updated
        result.state.skipped = report.failed + result.skipped
        result.state.issue = nil
        if p.connections == nil { p.connections = [:] }
        p.connections?[source.id] = result.state
        if source != .health && connecting != nil {
          let previous = try? Vault.access(source)
          try Vault.write(value, for: source)
          if !save(p) {
            if let previous {
              try? Vault.write(previous, for: source)
            } else {
              try? Vault.remove(source)
            }
            return false
          }
        } else if !save(p) {
          return false
        }
        if connecting != nil { heartFacts = nil }
        if connecting != nil && recovery?.source == source { recovery = nil }
        if !background { demo = false }
        added += report.added
        updated += report.updated
        successes += 1
        refreshed.insert(source)
      } catch {
        if Task.isCancelled { return false }
        let reason: String
        if let known = error as? SyncIssue {
          reason = known.localizedDescription
        } else if error is URLError {
          reason = "连接失败，请检查网络和服务地址。"
        } else {
          reason = source == .health ? "无法读取健康数据，请检查授权。" : "同步中断，稍后重试。"
        }
        failures.append(source.name + " · " + reason)
        if connection(source) != nil && connecting == nil {
          var p = personal
          p.connections?[source.id]?.issue = reason
          save(p)
        }
      }
    }
    let summary = added + updated > 0 ? "新增 \(added) 次 · 更新 \(updated) 次" : "没有新记录"
    let reports =
      connecting == nil && !demo ? await forwardNew(refreshed, background: background) : []
    let messages = (successes > 0 ? [summary] : []) + failures + reports
    lastSyncSummary = messages.joined(separator: "\n")
    message = lastSyncSummary
    if connecting != nil && successes > 0 { scheduleBackground() }
    return failures.isEmpty && successes == feeds.count
  }
}
