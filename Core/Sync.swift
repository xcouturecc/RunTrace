import Compression
import Foundation

enum Feed: String, Codable, Identifiable, CaseIterable, Sendable {
  case garminCN, corosCN, health, garminGlobal, corosUS, intervals, page
  var id: String { rawValue }
  var name: String {
    switch self {
    case .garminCN: "佳明中国"
    case .garminGlobal: "Garmin 国际"
    case .corosCN: "高驰中国"
    case .corosUS: "COROS 美国"
    case .intervals: "Intervals.icu"
    case .health: "Apple 健康"
    case .page: "running_page"
    }
  }
  var coros: Bool { self == .corosCN || self == .corosUS }
  var garmin: Bool { self == .garminCN || self == .garminGlobal }
  var host: String {
    self == .garminCN ? "personal.connectapi.garmin.cn" : "personal.connectapi.garmin.com"
  }
}

struct Connection: Codable, Sendable {
  var automatic = true
  var checked: Date?
  var added = 0
  var updated = 0
  var issue: String?
  var anchor: Data?
  var etag: String?
  var modified: String?
  var pending: [String] = []
  var routeFailures: [String: Int] = [:]
  var skipped = 0
  var accountID: String?
  var rangeDays = 30
}

struct ChangeSet: Sendable {
  var runs: [Run]
  var state: Connection
  var skipped = 0
}

enum SyncIssue: Error, LocalizedError, Equatable {
  case credentials, keychain, refused, unavailable, throttled, badData, badURL, missingFile,
    invalidArchive, size, differentOwner
  var errorDescription: String? {
    switch self {
    case .credentials: "凭据无效或登录已过期，请核对账号及地区后重新连接。"
    case .keychain: "钥匙串不可用，请解锁设备或重新连接。"
    case .refused: "服务拒绝了请求，请确认账号权限和地区。"
    case .unavailable: "服务暂时不可用，稍后重试。"
    case .throttled: "请求次数过多，稍后重试。"
    case .badData: "没有读到可识别的活动数据，原有记录未改动。"
    case .badURL: "请输入不含账号、密钥或查询参数的 HTTPS 数据地址。"
    case .missingFile: "找不到数据文件，请检查路径和访问权限。"
    case .invalidArchive: "无法读取这次跑步的原始轨迹。"
    case .size: "数据量超出单次同步上限，请缩小范围。"
    case .differentOwner: "账号与上次同步不一致。请先断开，再连接新账号。"
    }
  }
}

struct WireResponse: Sendable {
  let code: Int
  let data: Data
  var etag: String?
  var modified: String?
  func check() throws {
    switch code {
    case 200...299: break
    case 401: throw SyncIssue.credentials
    case 403: throw SyncIssue.refused
    case 404: throw SyncIssue.missingFile
    case 429: throw SyncIssue.throttled
    default: throw SyncIssue.unavailable
    }
  }
}

typealias SendRequest = @Sendable (URLRequest, Int) async throws -> WireResponse

// API keys never follow redirects, even to another Garmin region.
final class DirectNetwork: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
  static let shared = DirectNetwork()
  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 22
    config.timeoutIntervalForResource = 70
    return URLSession(configuration: config, delegate: shared, delegateQueue: nil)
  }()
  static func send(_ request: URLRequest, limit: Int) async throws -> WireResponse {
    let (stream, response) = try await session.bytes(for: request)
    guard let http = response as? HTTPURLResponse else { throw SyncIssue.badData }
    defer { stream.task.cancel() }
    guard response.expectedContentLength <= Int64(limit) else { throw SyncIssue.size }
    var data = Data()
    if (200...299).contains(http.statusCode) {
      for try await byte in stream {
        if data.count >= limit { throw SyncIssue.size }
        data.append(byte)
      }
    }
    return WireResponse(
      code: http.statusCode, data: data, etag: http.value(forHTTPHeaderField: "ETag"),
      modified: http.value(forHTTPHeaderField: "Last-Modified"))
  }
}

enum PageFeed {
  static func address(_ value: String) throws -> URL {
    guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
      url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
      url.user == nil, url.password == nil, url.query == nil, url.fragment == nil
    else { throw SyncIssue.badURL }
    if host.lowercased() == "github.com" {
      let parts = url.path.split(separator: "/").map(String.init)
      guard parts.count == 2 || (parts.count >= 5 && parts[2] == "blob") else {
        throw SyncIssue.badURL
      }
      let path =
        parts.count == 2
        ? "HEAD/src/static/activities.json" : parts.dropFirst(3).joined(separator: "/")
      guard
        let raw = URL(string: "https://raw.githubusercontent.com/\(parts[0])/\(parts[1])/\(path)")
      else { throw SyncIssue.badURL }
      return raw
    }
    return url
  }

  static func fetch(_ value: String, state: Connection, send: SendRequest) async throws -> ChangeSet
  {
    var req = URLRequest(url: try address(value))
    if let tag = state.etag { req.setValue(tag, forHTTPHeaderField: "If-None-Match") }
    if let date = state.modified { req.setValue(date, forHTTPHeaderField: "If-Modified-Since") }
    let res = try await send(req, RunFile.maxSize)
    if res.code == 304 && (state.etag != nil || state.modified != nil) {
      return ChangeSet(runs: [], state: state)
    }
    try res.check()
    guard let records = try? RunFile.page(res.data) else { throw SyncIssue.badData }
    if records.isEmpty,
      let rows = try? JSONSerialization.jsonObject(with: res.data) as? [[String: Any]],
      !rows.isEmpty
    {
      throw SyncIssue.badData
    }
    guard records.count <= 25000 else { throw SyncIssue.size }
    var next = state
    next.etag = res.etag
    next.modified = res.modified
    return ChangeSet(runs: records, state: next)
  }
}

struct GarminFeed: Sendable {
  let feed: Feed
  let key: String
  let send: SendRequest
  private func endpoint(_ path: String) throws -> URL {
    guard feed.garmin, let url = URL(string: "https://\(feed.host)" + path) else {
      throw SyncIssue.badURL
    }
    return url
  }

  func authorize() async throws -> String {
    guard !key.isEmpty, key.count <= 4096, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
      throw SyncIssue.credentials
    }
    var request = URLRequest(
      url: try endpoint("/personalapitoken-service/personal-api/personal-api-key/token"))
    request.httpMethod = "POST"
    request.setValue("ApiKey " + key, forHTTPHeaderField: "Authorization")
    let res = try await send(request, 32768)
    try res.check()
    guard
      let token = String(data: res.data, encoding: .utf8)?.trimmingCharacters(
        in: .whitespacesAndNewlines),
      token.split(separator: ".").count == 3,
      token.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw SyncIssue.credentials }
    return token
  }

  func get(_ path: String, token: String) async throws -> Data {
    guard path.hasPrefix("/") else { throw SyncIssue.badURL }
    var req = URLRequest(url: try endpoint(path))
    req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    let res = try await send(req, RunFile.maxSize)
    try res.check()
    return res.data
  }

  func original(_ id: String) async throws -> Data {
    guard let number = Int64(id), number > 0 else { throw SyncIssue.badData }
    let token = try await authorize()
    return try await get("/download-service/files/activity/\(number)", token: token)
  }
  struct Summary: Decodable {
    var activityId: Int64
    var activityName: String?
    var startTimeGMT: String?
    var distance: Double?
    var duration: Double?
    var movingDuration: Double?
    var averageHR: Double?
    var hasPolyline: Bool?
    var ownerId: Int64?
    var startLatitude: Double?
    var startLongitude: Double?
    struct Kind: Decodable { var typeKey: String? }
    var activityType: Kind?
    func record(_ feed: Feed, formatter: DateFormatter) -> Run? {
      guard activityId > 0, let time = startTimeGMT,
        let start = formatter.date(from: time) ?? ISO8601DateFormatter().date(from: time),
        let distance, let elapsed = duration ?? movingDuration, (1...2_592_000).contains(elapsed)
      else { return nil }
      let bpm = averageHR.flatMap { (25...250).contains($0) ? Int($0.rounded()) : nil }
      let title = String((activityName ?? "").prefix(80))
      let r = Run(
        title: title.isEmpty ? "跑步训练" : title, start: start, km: distance / 1000,
        seconds: Int(elapsed.rounded()),
        source: feed.name, pulse: bpm, externalID: String(activityId))
      return r.valid ? r : nil
    }
  }

  func fetch(state: Connection, existing: [Run], now: Date = .now, budget: Int = 12) async throws
    -> ChangeSet
  {
    let token = try await authorize()
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "en_US_POSIX")
    fmt.timeZone = TimeZone(secondsFromGMT: 0)
    fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
    var next = state
    let cutoff =
      state.checked.map { day(-7, from: $0) }
      ?? (state.rangeDays == 0 ? nil : day(1 - state.rangeDays, from: now))
    var suffix = ""
    if let cutoff { suffix = "&startDate=" + Fmt.date(cutoff, "yyyy-MM-dd") }
    var output = [Run]()
    var processed = Set<String>()
    var missing = [String]()
    var offset = 0
    var skipped = 0
    let knownRoutes = Set(existing.filter { $0.hasPath }.flatMap(\.identities))
    while true {
      try Task.checkCancellation()
      guard offset < 25000 else { throw SyncIssue.size }
      let path =
        "/activitylist-service/activities/search/activities?start=\(offset)&limit=100&activityType=running"
        + suffix
      let bytes = try await get(path, token: token)
      guard let rows = try? JSONDecoder().decode([Summary].self, from: bytes) else {
        throw SyncIssue.badData
      }
      var unseen = 0
      for row in rows {
        if let owner = row.ownerId {
          guard state.accountID == nil || state.accountID == String(owner) else {
            throw SyncIssue.differentOwner
          }
          next.accountID = String(owner)
        }
        let id = String(row.activityId)
        guard processed.insert(id).inserted else { continue }
        unseen += 1
        guard let run = row.record(feed, formatter: fmt) else {
          skipped += 1
          continue
        }
        output.append(run)
        let gps = row.hasPolyline ?? (row.startLatitude != nil && row.startLongitude != nil)
        if gps && !knownRoutes.contains(feed.name + ":" + id) { missing.append(id) }
      }
      if rows.count < 100 { break }
      guard unseen > 0 else { throw SyncIssue.badData }
      offset += rows.count
    }
    if output.isEmpty && skipped > 0 { throw SyncIssue.badData }
    return try await TrackQueue.complete(
      feed: feed, state: next, records: output, existing: existing, missing: missing,
      budget: budget, skipped: skipped
    ) { id in
      guard let numeric = Int64(id), numeric > 0 else { throw SyncIssue.badData }
      return try await get("/download-service/files/activity/\(numeric)", token: token)
    }
  }
}

enum TrackQueue {
  static func complete(
    feed: Feed, state: Connection, records: [Run], existing: [Run], missing: [String], budget: Int,
    skipped: Int, download: (String) async throws -> Data
  ) async throws -> ChangeSet {
    var output = records
    var next = state
    let knownRoutes = Set(existing.filter { $0.hasPath }.flatMap(\.identities))
    // Pending IDs survive the rolling date window, including delayed GPS uploads.
    var queue = [String]()
    var unique = Set<String>()
    for id in missing + state.pending where unique.insert(id).inserted {
      if !knownRoutes.contains(feed.name + ":" + id) { queue.append(id) }
    }
    var indexes = [String: Int]()
    for (i, run) in output.enumerated() { if let id = run.externalID { indexes[id] = i } }
    var deferred = [String]()
    var attempted = 0
    for id in queue {
      try Task.checkCancellation()
      guard attempted < budget, (state.routeFailures[id] ?? 0) < 3
      else {
        deferred.append(id)
        continue
      }
      attempted += 1
      do {
        let identity = feed.name + ":" + id
        guard
          var activity = indexes[id].map({ output[$0] })
            ?? existing.first(where: { $0.identities.contains(identity) })
        else { continue }
        let bytes = try await download(id)
        let raw = try FITArchive.unpack(bytes)
        guard let track = try FIT.read(raw).first(where: { Transfer.same($0, activity) }) else {
          throw SyncIssue.invalidArchive
        }
        if track.hasPath {
          activity.segments = track.segments
          activity.routeSource = feed.name
        }
        if let samples = track.pulseSeries, samples.count > (activity.pulseSeries?.count ?? 0) {
          activity.pulseSeries = samples
          activity.pulseSource = feed.name
        }
        if activity.pulse == nil, let rate = track.pulse {
          activity.pulse = rate
          activity.averagePulseSource = feed.name
        }
        activity.simplify()
        if let i = indexes[id] {
          output[i] = activity
        } else {
          output.append(activity)
        }
        // Heart rate can be present before the GPS track is uploaded.
        guard track.hasPath else { throw SyncIssue.missingFile }
        next.routeFailures.removeValue(forKey: id)
      } catch SyncIssue.throttled {
        deferred.append(id)
        attempted = budget
      } catch SyncIssue.credentials { throw SyncIssue.credentials } catch {
        try Task.checkCancellation()
        deferred.append(id)
        next.routeFailures[id, default: 0] += 1
      }
    }
    next.pending = deferred
    return ChangeSet(runs: output, state: next, skipped: skipped)
  }
}

// Garmin returns an original FIT file in a ZIP container. Only extract bytes in memory.
// The central directory is used because the local header may have a trailing data descriptor.
enum FITArchive {
  static func unpack(_ data: Data) throws -> Data {
    guard data.count <= RunFile.maxSize else { throw SyncIssue.size }
    let bytes = [UInt8](data)
    if bytes.count > 12 && bytes[8..<12].elementsEqual(".FIT".utf8) { return data }
    func number(_ at: Int, _ length: Int = 2) throws -> Int {
      guard at >= 0 && at + length <= bytes.count else { throw SyncIssue.invalidArchive }
      var result = 0
      for j in 0..<length { result |= Int(bytes[at + j]) << (8 * j) }
      return result
    }
    guard bytes.count >= 22 else { throw SyncIssue.invalidArchive }
    var end = bytes.count - 22
    let lower = max(0, end - 65535)
    while end >= lower {
      if try number(end, 4) == 0x0605_4b50 { break }
      end -= 1
    }
    guard end >= lower else { throw SyncIssue.invalidArchive }
    var at = try number(end + 16, 4)
    let count = try number(end + 10)
    guard count <= 256 else { throw SyncIssue.invalidArchive }
    for _ in 0..<count {
      guard try number(at, 4) == 0x0201_4b50 else { throw SyncIssue.invalidArchive }
      let length = try number(at + 28)
      let start = at + 46
      guard start + length <= end else { throw SyncIssue.invalidArchive }
      let name = String(decoding: bytes[start..<(start + length)], as: UTF8.self)
      if name.lowercased().hasSuffix(".fit") && !name.contains("__MACOSX") {
        let local = try number(at + 42, 4)
        let zipped = try number(at + 20, 4)
        let size = try number(at + 24, 4)
        let method = try number(at + 10)
        guard try number(local, 4) == 0x0403_4b50, try number(at + 8) & 1 == 0, size > 0,
          size <= RunFile.maxSize, zipped > 0
        else { throw SyncIssue.invalidArchive }
        let offset = try local + 30 + number(local + 26) + number(local + 28)
        guard offset + zipped <= at else { throw SyncIssue.invalidArchive }
        let chunk = Array(bytes[offset..<(offset + zipped)])
        if method == 0 && size == zipped { return Data(chunk) }
        guard method == 8 else { throw SyncIssue.invalidArchive }
        var result = [UInt8](repeating: 0, count: size + 1)
        let n = compression_decode_buffer(&result, size + 1, chunk, zipped, nil, COMPRESSION_ZLIB)
        guard n == size else { throw SyncIssue.invalidArchive }
        return Data(result.prefix(n))
      }
      at = try start + length + number(at + 30) + number(at + 32)
    }
    throw SyncIssue.invalidArchive
  }
}
