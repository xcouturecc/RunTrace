import Foundation

enum Vital: String, CaseIterable, Sendable, Identifiable {
  case sleep = "睡眠"
  case hrv = "HRV"
  case resting = "静息心率"
  var id: String { rawValue }
  var unit: String {
    switch self {
    case .sleep: "小时"
    case .hrv: "ms"
    case .resting: "次/分"
    }
  }
  func valid(_ v: Double) -> Bool {
    guard v.isFinite && v > 0 else { return false }
    switch self {
    case .sleep: return v <= 24
    case .hrv: return v < 2000
    case .resting: return v < 300
    }
  }
  func format(_ v: Double) -> String {
    if self == .sleep {
      let minutes = Int((v * 60).rounded())
      return "\(minutes/60)时\(minutes%60)分"
    }
    return String(Int(v.rounded()))
  }
}

func middle(_ samples: [Double]) -> Double? {
  guard !samples.isEmpty else { return nil }
  let a = samples.sorted()
  return (a[a.count / 2] + a[(a.count - 1) / 2]) / 2
}

struct MetricTrend: Sendable {
  let kind: Vital
  let values: [Double?]  // previous 28 calendar days, then today
  var today: Double? { values.last ?? nil }
  var history: [Double] { values.dropLast().compactMap { $0 } }
  var baseline: Double? { history.count >= 5 ? middle(history) : nil }
  var comparison: String {
    guard let value = today else { return "今日暂无数据" }
    guard let usual = baseline else { return "历史 \(history.count)/5 天" }
    let d = value - usual
    let delta = Int((abs(d) * (kind == .sleep ? 60 : 1)).rounded())
    if delta == 0 { return "与平时相近" }
    return (d > 0 ? "多 " : "少 ") + String(delta) + (kind == .sleep ? " 分钟" : " " + kind.unit)
  }
}

struct Recovery: Sendable {
  let source: Feed
  let date: Date
  private(set) var samples = [Vital: [String: [Double]]]()
  var notes = [String]()
  init(_ source: Feed, date: Date = .now) {
    self.source = source
    self.date = date
  }
  static func key(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }
  mutating func add(_ kind: Vital, _ value: Double?, dayKey: String) {
    guard let value, kind.valid(value), dayKey.count == 8 else { return }
    samples[kind, default: [:]][dayKey, default: []].append(value)
  }
  mutating func samplesFromHealth(_ health: Recovery?) {
    if let rows = health?.samples[.sleep], !rows.isEmpty {
      samples[.sleep] = rows
      notes.append("睡眠 · 高驰写入 Apple 健康的记录")
    } else {
      notes.append("Apple 健康内暂无高驰睡眠记录。")
    }
  }
  func trend(_ kind: Vital) -> MetricTrend {
    let values = (-28...0).map { offset in
      middle(samples[kind]?[Self.key(day(offset, from: date))] ?? [])
    }
    return MetricTrend(kind: kind, values: values)
  }
  var hrvLabel: String { source == .health ? "HRV · SDNN" : "夜间 HRV" }
  var hasData: Bool { Vital.allCases.contains { trend($0).values.contains(where: { $0 != nil }) } }
  var facts: String {
    Vital.allCases.compactMap { kind -> String? in
      let row = trend(kind)
      guard let value = row.today else { return nil }
      let label = kind == .hrv ? hrvLabel : kind.rawValue
      let unit = kind == .sleep ? "" : " " + kind.unit
      let reference =
        row.baseline.map { "，此前28天个人中位数" + kind.format($0) + unit + "（\(row.history.count)天）" }
        ?? "，历史样本不足"
      return label + " " + kind.format(value) + unit + reference
    }.joined(separator: "\n")
  }
  func overview(_ report: Analysis, feeling: Feeling) -> String {
    if feeling == .sore { return report.headline + "。" + report.detail }
    let rows = Vital.allCases.map(trend)
    let current = rows.filter { $0.today != nil }
    let comparable = current.filter { $0.baseline != nil }
    let context =
      report.previous.count == 0 ? "近 7 天跑了 \(Fmt.km(report.recent.km)) km" : "跑量" + report.delta
    guard !current.isEmpty else { return "今天还没有可用指标。" + context + "，先按体感和跑量安排。" }
    guard !comparable.isEmpty else {
      return "今天读到 \(current.count) 项指标。每项至少要有 5 天历史才做比较。" + context + "。"
    }
    let differences = comparable.compactMap { row -> String? in
      guard row.comparison != "与平时相近" else { return nil }
      return row.kind.rawValue + "比平时" + row.comparison
    }
    let text = differences.isEmpty ? "可比较的指标与平时相近" : differences.joined(separator: "，")
    return text + "。" + context + "，今天自评" + feeling.rawValue + "。"
  }
  // Clip first and combine intervals from overlapping sleep stages. In-bed and awake
  // samples are excluded by the HealthKit adapter. Midnight does not split a night.
  static func sleepHours(_ intervals: [DateInterval], from: Date, until: Date) -> Double? {
    var total = 0.0
    var cursor = from
    for span in intervals.sorted(by: { $0.start < $1.start }) {
      let start = max(span.start, cursor)
      let end = min(until, span.end)
      if end > start {
        total += end.timeIntervalSince(start)
        cursor = end
      }
    }
    return total > 0 ? total / 3600 : nil
  }
  mutating func ingest(_ data: Data, kinds: [Vital]) throws {
    let obj = try JSONSerialization.jsonObject(with: data)
    typealias Row = [String: Any]
    func records(_ item: Any, level: Int = 0) -> [Row] {
      guard level < 6 else { return [] }
      if let rows = item as? [Row] { return rows }
      guard let map = item as? Row else { return [] }
      if map["calendarDate"] != nil || map["happenDay"] != nil { return [map] }
      for k in [
        "data", "dailySleepSummaries", "dailySleepDTOList", "sleepSummaries", "dailySleepDTO",
        "hrvSummaries", "hrvSummary", "dayList", "dailySummaries",
      ] {
        if let value = map[k] { return records(value, level: level + 1) }
      }
      return []
    }
    let rows = records(obj)
    for row in rows {
      let payload = row["dailySleepDTO"] as? Row ?? row
      let raw = payload["calendarDate"] ?? row["calendarDate"] ?? row["happenDay"]
      let text = (raw as? String) ?? (raw as? NSNumber)?.stringValue ?? ""
      let key = String(text.prefix(10)).replacingOccurrences(of: "-", with: "")
      func number(_ field: String) -> Double? {
        (payload[field] as? NSNumber)?.doubleValue
          ?? (payload[field] as? String).flatMap(Double.init)
      }
      for kind in kinds {
        switch kind {
        case .sleep:
          if source.garmin {
            add(.sleep, number("sleepTimeSeconds").map { $0 / 3600 }, dayKey: key)
          }
        case .hrv: add(.hrv, number(source.coros ? "avgSleepHrv" : "lastNightAvg"), dayKey: key)
        case .resting: add(.resting, number(source.coros ? "rhr" : "restingHeartRate"), dayKey: key)
        }
      }
    }
    if rows.isEmpty { throw SyncIssue.badData }
  }
}

extension GarminFeed {
  func healthMetrics(date: Date = .now) async throws -> Recovery {
    var out = Recovery(feed, date: date)
    let bearer = try await authorize()
    let start = Fmt.date(day(-28, from: date), "yyyy-MM-dd")
    let end = Fmt.date(date, "yyyy-MM-dd")
    let range = "?startDate=\(start)&endDate=\(end)"
    let queries: [(Vital, String)] = [
      (.sleep, "/sleep-service/sleep/dailySleepSummariesByDate" + range),
      (.hrv, "/hrv-service/hrv/daily/\(start)/\(end)"),
      (.resting, "/usersummary-service/v2/dailysummaries" + range),
    ]
    for (kind, path) in queries {
      try Task.checkCancellation()
      do {
        let data = try await get(path, token: bearer)
        try out.ingest(data, kinds: [kind])
      } catch SyncIssue.credentials { throw SyncIssue.credentials } catch SyncIssue.throttled {
        out.notes.append("请求较多，剩余指标稍后刷新。")
        break
      } catch {
        try Task.checkCancellation()
        out.notes.append(kind.rawValue + "未取到，请检查设备记录或同步权限。")
      }
    }
    return out
  }
}
