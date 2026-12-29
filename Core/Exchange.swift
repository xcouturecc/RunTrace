import Foundation

struct Transfer: Codable, Identifiable, Equatable, Sendable {
  var from: Feed
  var to: Feed
  var id: String { from.id + ">" + to.id }
  var name: String { from.name + " → " + to.name }
  static let targets: [Feed] = [.health, .intervals]
  static let all = Feed.allCases.flatMap { f in
    targets.filter { $0 != f }.map { Transfer(from: f, to: $0) }
  }

  // Never relay a copy: only the primary source may originate a transfer.
  func pending(_ runs: [Run], since: Date) -> [Run] {
    guard Self.all.contains(self) else { return [] }
    return runs.filter { run in
      run.valid && run.start >= since && run.source == from.name
        && !run.identities.contains(where: { $0.hasPrefix(to.name + ":") })
    }
  }
  static func same(_ a: Run, _ b: Run) -> Bool {
    abs(a.start.timeIntervalSince(b.start)) <= 45 && abs(a.km - b.km) <= max(0.05, b.km * 0.025)
      && abs(a.seconds - b.seconds) <= max(90, b.seconds / 10)
  }
  static func marker(_ run: Run) -> String {
    "runtrace-" + run.id.uuidString.lowercased()
  }
}

struct IntervalsFeed: Sendable {
  let key: String
  let send: SendRequest

  private func request(_ path: String) throws -> URLRequest {
    guard (1...4096).contains(key.utf8.count), key.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw SyncIssue.credentials }
    guard let url = URL(string: "https://intervals.icu/api/v1/athlete/0" + path) else {
      throw SyncIssue.badURL
    }
    var req = URLRequest(url: url)
    req.setValue(
      "Basic " + Data(("API_KEY:" + key).utf8).base64EncodedString(),
      forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    return req
  }

  struct Athlete: Decodable { let id: String }
  struct Activity: Decodable {
    var id: String?
    var type: String?
    var name: String?
    var start_date: String?
    var start_date_local: String?
    var distance: Double?
    var moving_time: Double?
    var elapsed_time: Double?
    var average_heartrate: Double?
    var external_id: String?
    var source: String?
    func record() -> Run? {
      guard let id, !id.isEmpty, let distance else { return nil }
      let duration = (moving_time ?? 0) > 0 ? moving_time : elapsed_time
      let iso = ISO8601DateFormatter()
      var date = start_date.flatMap { iso.date(from: $0) }
      if date == nil {
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        date = start_date.flatMap { iso.date(from: $0) }
      }
      if date == nil, let local = start_date_local {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        date = fmt.date(from: String(local.prefix(19)))
      }
      guard let date, let duration, (1...2_592_000).contains(duration) else { return nil }
      let title = String((name ?? "").prefix(80))
      let hr = average_heartrate.flatMap { (25...250).contains($0) ? Int($0.rounded()) : nil }
      let run = Run(
        title: title.isEmpty ? "跑步训练" : title, start: date, km: distance / 1000,
        seconds: Int(duration.rounded()), source: Feed.intervals.name, pulse: hr, externalID: id)
      return run.valid ? run : nil
    }
  }
  func owner(_ prior: String?) async throws -> String {
    let res = try await send(request(""), 2_000_000)
    try res.check()
    guard let athlete = try? JSONDecoder().decode(Athlete.self, from: res.data), !athlete.id.isEmpty
    else { throw SyncIssue.badData }
    if let prior, prior != athlete.id { throw SyncIssue.differentOwner }
    return athlete.id
  }
  func list(since: Date, through: Date) async throws -> [Activity] {
    let start = Fmt.date(since, "yyyy-MM-dd")
    let end = Fmt.date(day(1, from: through), "yyyy-MM-dd")
    let req = try request("/activities?oldest=\(start)&newest=\(end)")
    let res = try await send(req, RunFile.maxSize)
    try res.check()
    guard let rows = try? JSONDecoder().decode([Activity].self, from: res.data) else {
      throw SyncIssue.badData
    }
    return rows.filter { ["Run", "VirtualRun", "TrailRun"].contains($0.type ?? "") }
  }
  func fetch(state: Connection, now: Date = .now) async throws -> ChangeSet {
    var next = state
    next.accountID = try await owner(state.accountID)
    let begin =
      state.checked.map { day(-7, from: $0) }
      ?? (state.rangeDays == 0
        ? Date(timeIntervalSince1970: 0) : day(1 - state.rangeDays, from: now))
    let rows = try await list(since: begin, through: now)
    // Do not re-export restricted Strava-sourced records from this aggregator.
    let usable = rows.filter { $0.source?.uppercased() != "STRAVA" }
    let runs = usable.compactMap { $0.record() }
    if !usable.isEmpty && runs.isEmpty { throw SyncIssue.badData }
    return ChangeSet(runs: runs, state: next, skipped: rows.count - runs.count)
  }

  func write(_ run: Run) async throws -> String {
    guard run.valid else { throw SyncIssue.badData }
    var req = try request("/activities/manual/bulk")
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let activity: [String: Any] = [
      "type": "Run", "name": "RunTrace · 跑步", "external_id": Transfer.marker(run),
      "start_date_local": Fmt.date(run.start, "yyyy-MM-dd'T'HH:mm:ss"),
      "start_date": ISO8601DateFormatter().string(from: run.start),
      "elapsed_time": run.seconds, "moving_time": run.seconds, "distance": run.km * 1000,
    ]
    req.httpBody = try JSONSerialization.data(withJSONObject: [activity])
    let res = try await send(req, 1_000_000)
    try res.check()
    guard let rows = try? JSONDecoder().decode([Activity].self, from: res.data),
      rows.count == 1, let id = rows.first?.id, !id.isEmpty
    else { throw SyncIssue.badData }
    return id
  }
}
