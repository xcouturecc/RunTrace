import CryptoKit
import Foundation

private typealias Fields = [String: Any]
private func scalar(_ value: Any?) -> String? {
  if let number = value as? NSNumber { return number.stringValue }
  return value as? String
}
private func numericID(_ value: Any?) -> String? {
  guard let raw = scalar(value), (1...32).contains(raw.count),
    raw.utf8.allSatisfy({ (48...57).contains($0) })
  else { return nil }
  return raw
}

struct CorosFeed: Sendable {
  let feed: Feed
  let send: SendRequest

  struct Session: Codable, Sendable {
    let token: String
    let owner: String?
    var valid: Bool {
      (1...8192).contains(token.utf8.count)
        && token.utf8.allSatisfy { (33...126).contains($0) && $0 != 59 }
    }
  }
  private func request(_ path: String, session: Session? = nil) throws -> URLRequest {
    let host = feed == .corosCN ? "teamcnapi.coros.com" : "teamapi.coros.com"
    guard feed.coros, let url = URL(string: "https://" + host + path) else {
      throw SyncIssue.badURL
    }
    var req = URLRequest(url: url)
    req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
    req.setValue("https://t.coros.com", forHTTPHeaderField: "Origin")
    req.setValue("https://t.coros.com/", forHTTPHeaderField: "Referer")
    if let session {
      guard session.valid else { throw SyncIssue.credentials }
      req.setValue(session.token, forHTTPHeaderField: "accessToken")
      if feed == .corosCN {
        req.setValue(
          "CPL-coros-region=2; CPL-coros-token=" + session.token, forHTTPHeaderField: "Cookie")
      }
      if let owner = numericID(session.owner) {
        req.setValue("{\"userId\":\"\(owner)\"}", forHTTPHeaderField: "YFHeader")
      }
    }
    return req
  }

  private func payload(_ request: URLRequest, login: Bool = false) async throws -> Fields {
    let res = try await send(request, 2_000_000)
    try res.check()
    guard let obj = try? JSONSerialization.jsonObject(with: res.data) as? Fields else {
      throw SyncIssue.badData
    }
    if let status = scalar(obj["result"]), Int(status) != 0 {
      throw login || status.hasPrefix("10") ? SyncIssue.credentials : SyncIssue.refused
    }
    guard let data = obj["data"] as? Fields else {
      throw login ? SyncIssue.credentials : SyncIssue.badData
    }
    return data
  }

  func login(account: String, password: String) async throws -> String {
    guard !account.isEmpty, !password.isEmpty else { throw SyncIssue.credentials }
    var req = try request("/account/login")
    req.httpMethod = "POST"
    req.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
    // Training Hub requires this legacy password representation over HTTPS.
    let digest = Insecure.MD5.hash(data: Data(password.utf8)).map { String(format: "%02x", $0) }
      .joined()
    req.httpBody = try JSONSerialization.data(withJSONObject: [
      "account": account, "accountType": 2, "pwd": digest,
    ])
    let data = try await payload(req, login: true)
    guard let token = data["accessToken"] as? String else { throw SyncIssue.credentials }
    let session = Session(token: token, owner: numericID(data["userId"]))
    guard session.valid else { throw SyncIssue.credentials }
    return String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
  }

  func healthMetrics(value: String, date: Date = .now) async throws -> Recovery {
    guard let session = try? JSONDecoder().decode(Session.self, from: Data(value.utf8)),
      session.valid
    else { throw SyncIssue.credentials }
    let start = Recovery.key(day(-28, from: date))
    let end = Recovery.key(date)
    let data = try await payload(
      request("/analyse/dayDetail/query?startDay=\(start)&endDay=\(end)", session: session))
    var recovery = Recovery(feed, date: date)
    try recovery.ingest(JSONSerialization.data(withJSONObject: data), kinds: [.hrv, .resting])
    return recovery
  }

  func original(_ id: String, value: String) async throws -> Data {
    guard let session = try? JSONDecoder().decode(Session.self, from: Data(value.utf8)),
      session.valid
    else { throw SyncIssue.credentials }
    return try await original(id, session: session)
  }
  private func original(_ id: String, session: Session) async throws -> Data {
    let parts = id.components(separatedBy: "-")
    guard parts.count == 2, let kind = Int(parts[0]), (100...103).contains(kind),
      let label = numericID(parts[1])
    else { throw SyncIssue.badData }
    var req = try request(
      "/activity/detail/download?labelId=\(label)&sportType=\(kind)&fileType=4", session: session)
    req.httpMethod = "POST"
    req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    let file = try await payload(req)
    guard let path = file["fileUrl"] as? String, let url = URL(string: path),
      url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil
    else { throw SyncIssue.missingFile }
    // Signed storage URLs must never receive COROS login headers or cookies.
    let res = try await send(URLRequest(url: url), RunFile.maxSize)
    guard res.code == 200 else { throw SyncIssue.missingFile }
    return res.data
  }

  func fetch(value: String, state: Connection, existing: [Run], now: Date = .now, budget: Int = 12)
    async throws -> ChangeSet
  {
    guard let session = try? JSONDecoder().decode(Session.self, from: Data(value.utf8)),
      session.valid
    else { throw SyncIssue.credentials }
    if let prior = state.accountID, prior != session.owner { throw SyncIssue.differentOwner }
    var next = state
    next.accountID = session.owner
    let cutoff =
      state.checked.map { day(-7, from: $0) }
      ?? (state.rangeDays == 0 ? Date.distantPast : day(1 - state.rangeDays, from: now))
    var output = [Run]()
    var missing = [String]()
    var seen = Set<String>()
    var page = 1
    var skipped = 0
    while true {
      try Task.checkCancellation()
      guard page <= 1250 else { throw SyncIssue.size }
      let data = try await payload(
        request(
          "/activity/query?modeList=100,101,102,103&pageNumber=\(page)&size=20", session: session))
      if scalar(data["count"]) == "0" { break }
      guard let rows = data["dataList"] as? [Fields] else { throw SyncIssue.badData }
      if rows.isEmpty { break }
      let before = seen.count
      var withinWindow = false
      for row in rows {
        guard let rawKind = scalar(row["sportType"]), let kind = Int(rawKind),
          (100...103).contains(kind)
        else { continue }
        guard let label = numericID(row["labelId"]),
          let time = (row["startTime"] as? NSNumber)?.doubleValue
        else {
          skipped += 1
          continue
        }
        let id = "\(kind)-\(label)"
        guard seen.insert(id).inserted else { continue }
        let start = Date(timeIntervalSince1970: time > 1e12 ? time / 1000 : time)
        guard start >= cutoff else { continue }
        withinWindow = true
        let seconds = (row["workoutTime"] as? NSNumber)?.intValue ?? 0
        let duration = seconds > 0 ? seconds : ((row["totalTime"] as? NSNumber)?.intValue ?? 0)
        let hr = (row["avgHr"] as? NSNumber)?.intValue
        let name = String((row["name"] as? String ?? "").prefix(80))
        let meters = (row["distance"] as? NSNumber)?.doubleValue ?? 0
        let run = Run(
          title: name.isEmpty ? "高驰跑步" : name, start: start, km: meters / 1000, seconds: duration,
          source: feed.name, pulse: hr.flatMap { (25...250).contains($0) ? $0 : nil },
          externalID: id)
        guard run.valid else {
          skipped += 1
          continue
        }
        output.append(run)
        if kind != 101 { missing.append(id) }
      }
      if let pages = scalar(data["totalPage"]).flatMap(Int.init) {
        if page >= pages { break }
      } else if rows.count < 20 {
        break
      }
      guard before < seen.count else { throw SyncIssue.badData }
      if !withinWindow { break }
      page += 1
    }
    if output.isEmpty && skipped > 0 { throw SyncIssue.badData }
    return try await TrackQueue.complete(
      feed: feed, state: next, records: output, existing: existing, missing: missing,
      budget: budget, skipped: skipped
    ) { id in
      try await original(id, session: session)
    }
  }
}
