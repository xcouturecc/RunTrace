import Foundation

struct Beat: Sendable {
  let time: Date
  let bpm: Int
  static func reading(_ time: Date, _ value: Double) -> Beat? {
    guard (25...250).contains(value), time.timeIntervalSince1970.isFinite else { return nil }
    return Beat(time: time, bpm: Int(value.rounded()))
  }
}

struct HeartWindow: Sendable {
  struct Bin: Sendable {
    let start: Date
    let low: Int
    let high: Int
    let sampleCount: Int
  }
  let start: Date
  let end: Date
  let bins: [Bin]
  let points: [Beat]
  let median: Int?
  let low: Int?
  let high: Int?
  init(_ readings: [Beat], from start: Date, to end: Date) {
    self.start = start
    self.end = end
    let values = readings.filter {
      $0.time >= start && $0.time < end && (25...250).contains($0.bpm)
    }
    .sorted { $0.time < $1.time }
    points = values
    let rates = values.map(\.bpm)
    low = rates.min()
    high = rates.max()
    median = middle(rates.map(Double.init)).map { Int($0.rounded()) }
    let groups = Dictionary(grouping: values) { Int($0.time.timeIntervalSince(start) / 300) }
    bins = groups.keys.sorted().compactMap { key -> Bin? in
      let group = (groups[key] ?? []).map(\.bpm)
      guard let min = group.min(), let max = group.max() else { return nil }
      return Bin(
        start: start.addingTimeInterval(Double(key) * 300), low: min, high: max,
        sampleCount: group.count)
    }
  }
}

struct HeartDay: Sendable {
  let date: Date
  let source: String
  let daily: HeartWindow
  let night: HeartWindow?
  let note: String
  init(
    date: Date, source: String, samples: [Beat], asleep: [DateInterval], note: String,
    now: Date = .now
  ) {
    let start = day(from: date)
    let end = day(1, from: start)
    self.date = start
    self.source = source
    self.note = note
    let valid = samples.filter { $0.time <= now }
    daily = HeartWindow(valid, from: start, to: end)
    // Assign sleep to its wake day. Clip intervals to the same noon-to-noon day as Recovery.
    let cal = Calendar.current
    let lower = cal.date(bySettingHour: 12, minute: 0, second: 0, of: day(-1, from: start))!
    let upper = min(now, cal.date(bySettingHour: 12, minute: 0, second: 0, of: start)!)
    var spans = [DateInterval]()
    for item in asleep.sorted(by: { $0.start < $1.start }) {
      let a = max(item.start, lower)
      let b = min(item.end, upper)
      guard b > a else { continue }
      if let last = spans.last, last.end >= a {
        spans[spans.count - 1] = DateInterval(start: last.start, end: max(last.end, b))
      } else {
        spans.append(DateInterval(start: a, end: b))
      }
    }
    if let a = spans.first?.start, let b = spans.last?.end {
      var index = 0
      let during = valid.sorted { $0.time < $1.time }.filter { sample in
        while index < spans.count && spans[index].end <= sample.time { index += 1 }
        return index < spans.count && spans[index].start <= sample.time
      }
      night = HeartWindow(during, from: a, to: b)
    } else {
      night = nil
    }
  }
  var facts: String {
    var lines = [String]()
    func describe(_ name: String, _ w: HeartWindow) {
      if let median = w.median, let low = w.low, let high = w.high {
        lines.append("\(name)心率 \(w.points.count) 个样本，中位数 \(median)，范围 \(low)–\(high) 次/分。")
      }
    }
    describe("今日已采集", daily)
    if let night { describe("睡眠时段", night) }
    return lines.joined(separator: "\n")
  }

  static func example(_ date: Date) -> HeartDay {
    let start = day(from: date)
    var values = [Beat]()
    for i in -120..<720 where !(203...214).contains(i) {
      let x = Double(i)
      var base = i < 194 ? 54.0 : 75.0 + 9 * sin(x * 0.071)
      if (231...249).contains(i) { base = 134 + 9 * sin(x * 0.3) }
      let v = Int(base + 4 * sin(x * 0.85) + 5 * cos(x * 0.31))
      values.append(Beat(time: start.addingTimeInterval(120 * x), bpm: v))
    }
    let sleep = DateInterval(
      start: start.addingTimeInterval(-3600), end: start.addingTimeInterval(23200))
    return HeartDay(
      date: date, source: "示例数据", samples: values, asleep: [sleep], note: "睡眠阶段为合成示例。",
      now: day(1, from: date))
  }
}

extension GarminFeed {
  static func sampleDate(_ number: Any?) -> Date? {
    let v = (number as? NSNumber)?.doubleValue ?? (number as? String).flatMap(Double.init)
    guard let v, v.isFinite else { return nil }
    let sec = v > 1e11 ? v / 1000 : v
    guard (1...4_200_000_000).contains(sec) else { return nil }
    return Date(timeIntervalSince1970: sec)
  }
  static func parseBeats(_ data: Data) throws -> [Beat] {
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let map = json?["data"] as? [String: Any] ?? json
    guard let rows = map?["heartRateValues"] as? [[Any]] else { throw SyncIssue.badData }
    return rows.compactMap { fields in
      guard fields.count >= 2, let stamp = sampleDate(fields[0]),
        let rate = fields[1] as? NSNumber
      else { return nil }
      return Beat.reading(stamp, rate.doubleValue)
    }
  }
  func heartDay(_ date: Date) async throws -> HeartDay {
    let token = try await authorize()
    let key = Fmt.date(date, "yyyy-MM-dd")
    func rates(_ name: String) async throws -> [Beat] {
      let data = try await get(
        "/wellness-service/wellness/dailyHeartRate?date=" + name, token: token)
      return try Self.parseBeats(data)
    }
    var beats = try await rates(key)
    var spans = [DateInterval]()
    var note = "未取得佳明睡眠起止时间。"
    do {
      try Task.checkCancellation()
      let data = try await get("/sleep-service/sleep/dailySleep?date=" + key, token: token)
      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      let row = json?["dailySleepDTO"] as? [String: Any] ?? json
      if let start = Self.sampleDate(row?["sleepStartTimestampGMT"]),
        let end = Self.sampleDate(row?["sleepEndTimestampGMT"]), end > start,
        end.timeIntervalSince(start) <= 86400
      {
        spans = [DateInterval(start: start, end: end)]
        note = "按佳明记录的入睡至醒来时段筛选，可能含夜间清醒。"
        if start < day(from: date) {
          let previous = try await rates(Fmt.date(day(-1, from: date), "yyyy-MM-dd"))
          beats += previous.filter { $0.time < day(from: date) }
        }
      }
    } catch {
      try Task.checkCancellation()
      if !spans.isEmpty { note += " 前一天的心率未取到，夜间曲线可能不完整。" }
    }
    return HeartDay(date: date, source: feed.name, samples: beats, asleep: spans, note: note)
  }
}

struct PostRun: Codable, Sendable {
  let finish: Int
  let minute: Int?
  let twoMinutes: Int?
  var drop1: Int? { minute.map { finish - $0 } }
  var drop2: Int? { twoMinutes.map { finish - $0 } }
  init?(at end: Date, samples: [Beat]) {
    func nearest(_ offset: Double) -> Int? {
      let target = end.addingTimeInterval(offset)
      let candidates = samples.filter {
        abs($0.time.timeIntervalSince(target)) <= 10 && (offset != 0 || $0.time <= end)
      }
      return candidates.min {
        abs($0.time.timeIntervalSince(target)) < abs($1.time.timeIntervalSince(target))
      }?.bpm
    }
    guard let finish = nearest(0) else { return nil }
    self.finish = finish
    minute = nearest(60)
    twoMinutes = nearest(120)
    if minute == nil && twoMinutes == nil { return nil }
  }
  func change(_ drop: Int?) -> String {
    guard let drop else { return "缺少采样" }
    if drop == 0 { return "持平" }
    return (drop > 0 ? "下降 " : "上升 ") + "\(abs(drop))"
  }
}

enum HeartPacket: Equatable {
  case rate(Int)
  case noContact, invalid
  static func decode(_ data: Data) -> HeartPacket {
    let bytes = Array(data)
    guard let flags = bytes.first else { return .invalid }
    let wide = flags & 1 != 0
    var end = wide ? 3 : 2
    if flags & 8 != 0 { end += 2 }
    guard bytes.count >= end else { return .invalid }
    if flags & 16 != 0 {
      guard bytes.count - end >= 2, (bytes.count - end) % 2 == 0 else { return .invalid }
    }
    if flags & 6 == 4 { return .noContact }
    let n = Int(bytes[1]) + (wide ? Int(bytes[2]) << 8 : 0)
    return (25...250).contains(n) ? .rate(n) : .invalid
  }
}

// Keep raw samples in memory. The optional saved history contains only aggregate values.
struct StrapSummary: Codable, Identifiable {
  var id = UUID()
  let start: Date
  let seconds: Int
  let signal: PulseSeries
  let recovery: PostRun?
}

struct ZoneLimits: Codable, Equatable {
  var edges: [Int]
  var valid: Bool {
    edges.count == 4 && edges.allSatisfy { (26...250).contains($0) }
      && zip(edges, edges.dropFirst()).allSatisfy { $0.0 < $0.1 }
  }
  func shares(_ signal: PulseSeries) -> [Int]? {
    guard valid, let bins = signal.histogram else { return nil }
    var counts = [Int](repeating: 0, count: 5)
    for (bpm, n) in bins {
      counts[edges.firstIndex(where: { bpm < $0 }) ?? 4] += n
    }
    return counts
  }
}

struct PaceBeat: Sendable {
  let time: Date
  let meters: Double
  let bpm: Int
}

struct HeartDrift: Codable, Sendable {
  let early: Double
  let late: Double
  let ratio: Double
  var percent: Double { 100 * (1 - ratio * early / late) }
  var description: String {
    "前半程平均心率 \(Int(early.rounded()))，后半程 \(Int(late.rounded())) 次/分。按速度与心率的比值计算，心率漂移 "
      + String(format: "%+.1f%%", percent) + "。"
  }
  init?(_ points: [PaceBeat]) {
    guard let a = points.first, let b = points.last else { return nil }
    let length = b.time.timeIntervalSince(a.time)
    guard length >= 1200, length <= 86400 else { return nil }
    let half = length / 2
    var pulse = [0.0, 0.0]
    var meters = [0.0, 0.0]
    var seconds = [0.0, 0.0]
    for (p, q) in zip(points, points.dropFirst()) {
      let dt = q.time.timeIntervalSince(p.time)
      let delta = q.meters - p.meters
      guard dt > 0, delta >= 0, delta.isFinite else { return nil }
      guard dt <= 30, delta / dt >= 0.7, delta / dt < 12 else { continue }
      let overlap = max(0, min(dt, half - p.time.timeIntervalSince(a.time)))
      for k in 0...1 {
        let t = k == 0 ? overlap : dt - overlap
        seconds[k] += t
        meters[k] += delta * t / dt
        pulse[k] += Double(p.bpm + q.bpm) / 2 * t
      }
    }
    guard seconds.allSatisfy({ $0 >= half * 0.85 }) else { return nil }
    let speedRatio = (meters[1] / seconds[1]) / (meters[0] / seconds[0])
    guard (0.90...1.10).contains(speedRatio) else { return nil }
    ratio = speedRatio
    early = pulse[0] / seconds[0]
    late = pulse[1] / seconds[1]
  }
}
