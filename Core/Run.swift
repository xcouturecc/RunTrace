import Foundation

struct Point: Codable, Equatable, Sendable {
  var lat: Double
  var lon: Double
  var valid: Bool { (-90...90).contains(lat) && (-180...180).contains(lon) }
  func distance(to point: Point) -> Double {
    let rad = Double.pi / 180
    let x = sin((point.lat - lat) * rad / 2)
    let y = sin((point.lon - lon) * rad / 2)
    return 12_742_000 * asin(sqrt(min(1, x * x + cos(lat * rad) * cos(point.lat * rad) * y * y)))
  }
}

struct PulseSeries: Codable, Sendable {
  var count: Int
  var average: Int
  var minBPM: Int
  var maxBPM: Int
  var plot: [Int]
  var histogram: [Int: Int]?
  var drift: HeartDrift?
  var ended: Date?
  var postRun: PostRun?
  init?(_ values: [Int], motion: [PaceBeat] = [], end: Date? = nil) {
    let data = values.filter { (25...250).contains($0) }
    guard let low = data.min(), let high = data.max() else { return nil }
    count = data.count
    histogram = data.reduce(into: [Int: Int]()) { $0[$1, default: 0] += 1 }
    drift = HeartDrift(motion)
    ended = end
    average = Int((Double(data.reduce(0, +)) / Double(data.count)).rounded())
    minBPM = low
    maxBPM = high
    if data.count <= 360 {
      plot = data
      return
    }
    var compressed = [Int]()
    for bucket in 0..<180 {
      let range = (bucket * data.count / 180)..<((bucket + 1) * data.count / 180)
      let slice = data[range]
      if let a = slice.indices.min(by: { data[$0] < data[$1] }),
        let b = slice.indices.max(by: { data[$0] < data[$1] })
      {
        compressed.append(data[min(a, b)])
        compressed.append(data[max(a, b)])
      }
    }
    plot = compressed
  }
}

struct Run: Identifiable, Codable, Sendable {
  var id = UUID()
  var title: String
  var start: Date
  var km: Double
  var seconds: Int
  var source: String
  var segments: [[Point]] = []
  var pulse: Int?
  var externalID: String?
  var linkedIDs: [String]?
  var stravaUpload: UploadReceipt?
  var pulseSeries: PulseSeries?
  var routeSource: String?
  var pulseSource: String?
  var averagePulseSource: String?
  var identities: [String] {
    var ids = linkedIDs ?? []
    if let externalID { ids.append(source + ":" + externalID) }
    return ids
  }
  var pace: String { Fmt.pace(seconds, km) }
  var hasPath: Bool { segments.contains { $0.count > 1 } }
  var valid: Bool {
    km.isFinite && (0.01...2000).contains(km) && (1...2_592_000).contains(seconds)
      && start.timeIntervalSince1970 >= 0 && start <= Date().addingTimeInterval(60)
  }

  mutating func simplify() {
    // Keep gaps separate. A missing stretch must not become a straight line.
    let stride = max(1, segments.reduce(0) { $0 + $1.count } / 1200)
    segments = segments.filter { $0.count > 1 }.map { pts in
      var line = Swift.stride(from: 0, to: pts.count - 1, by: stride).map { pts[$0] }
      line.append(pts[pts.count - 1])
      return line
    }
    if let pulse, !(25...250).contains(pulse) { self.pulse = nil }
    if pulse == nil { pulse = pulseSeries?.average }
    if hasPath && routeSource == nil && (linkedIDs ?? []).isEmpty { routeSource = source }
    if pulseSeries != nil && pulseSource == nil { pulseSource = source }
  }
}

enum Fmt {
  static func km(_ v: Double) -> String { String(format: "%.1f", v) }
  static func duration(_ s: Int) -> String {
    s < 3600
      ? String(format: "%02d:%02d", s / 60, s % 60)
      : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
  }
  static func pace(_ s: Int, _ km: Double) -> String {
    guard km > 0, s > 0 else { return "—" }
    let sec = Int((Double(s) / km).rounded())
    return String(format: "%d′%02d″", sec / 60, sec % 60)
  }
  static func date(_ date: Date, _ style: String = "M月d日  HH:mm") -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = style
    return formatter.string(from: date)
  }
}

func day(_ offset: Int = 0, from now: Date = .now) -> Date {
  let cal = Calendar.current
  return cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now))!
}

struct Totals {
  var km = 0.0
  var seconds = 0
  var count = 0
  init(_ runs: [Run]) {
    for r in runs {
      km += r.km
      seconds += r.seconds
      count += 1
    }
  }
}

struct ImportReport {
  var added = 0, updated = 0, repeated = 0, failed = 0
  var info: String {
    "新增 \(added) 次，补全 \(updated) 次，跳过重复 \(repeated) 次" + (failed > 0 ? "，无法识别 \(failed) 项。" : "。")
  }
}

enum Library {
  static func merge(_ incoming: [Run], into list: inout [Run]) -> ImportReport {
    var report = ImportReport()
    var buckets = [Int: [Int]]()
    var identities = [String: Int]()
    func key(_ item: Run) -> String? { item.externalID.map { item.source + ":" + $0 } }
    for (i, run) in list.enumerated() {
      buckets[Int(run.start.timeIntervalSince1970 / 60), default: []].append(i)
      for id in run.identities { identities[id] = i }
    }
    for var r in incoming {
      guard r.valid else {
        report.failed += 1
        continue
      }
      r.simplify()
      let bucket = Int(r.start.timeIntervalSince1970 / 60)
      let candidates = (bucket - 1...bucket + 1).flatMap { buckets[$0] ?? [] }
      let exact = key(r).flatMap { identities[$0] }
      let match =
        exact
        ?? candidates.first {
          let a = list[$0]
          if a.source == r.source, let x = a.externalID, let y = r.externalID, x != y {
            return false
          }
          return Transfer.same(a, r)
        }
      if let i = match {
        var changed = false
        if let k = key(r), identities[k] == nil {
          list[i].linkedIDs = (list[i].linkedIDs ?? []) + [k]
          identities[k] = i
        }
        // A corrected record from the original source can update its summary.
        if exact != nil && r.source == list[i].source
          && (r.km != list[i].km || r.seconds != list[i].seconds || r.title != list[i].title
            || r.start != list[i].start)
        {
          list[i].km = r.km
          list[i].seconds = r.seconds
          list[i].start = r.start
          list[i].title = r.title
          buckets[bucket, default: []].append(i)
          changed = true
        }
        if !list[i].hasPath && r.hasPath {
          list[i].segments = r.segments
          list[i].routeSource = r.routeSource ?? r.source
          changed = true
        }
        if let samples = r.pulseSeries,
          (list[i].pulseSeries?.count ?? 0) < samples.count
            || (list[i].pulseSeries?.count == samples.count && list[i].pulseSeries?.histogram == nil
              && samples.histogram != nil)
        {
          list[i].pulseSeries = samples
          list[i].pulseSource = r.pulseSource ?? r.source
          changed = true
        }
        if list[i].pulse == nil && r.pulse != nil {
          list[i].pulse = r.pulse
          list[i].averagePulseSource = r.averagePulseSource ?? r.source
          changed = true
        }
        if changed { report.updated += 1 } else { report.repeated += 1 }
      } else {
        buckets[bucket, default: []].append(list.count)
        if let k = key(r) { identities[k] = list.count }
        list.append(r)
        report.added += 1
      }
    }
    list.sort { $0.start > $1.start }
    return report
  }
}

enum Sample {
  static func runs(now: Date = .now) -> [Run] {
    let loops: [[(Double, Double)]] = [
      [
        (1.286, 103.854), (1.288, 103.854), (1.290, 103.854), (1.291, 103.856), (1.289, 103.859),
        (1.288, 103.861), (1.286, 103.861), (1.282, 103.858), (1.281, 103.855), (1.283, 103.853),
        (1.286, 103.854),
      ],
      [
        (1.281, 103.858), (1.284, 103.860), (1.286, 103.863), (1.284, 103.866), (1.282, 103.867),
        (1.28, 103.869), (1.278, 103.871), (1.275, 103.870), (1.273, 103.868), (1.275, 103.865),
        (1.279, 103.864), (1.281, 103.858),
      ],
      [
        (1.289, 103.859), (1.291, 103.862), (1.291, 103.866), (1.294, 103.870), (1.299, 103.872),
        (1.301, 103.874), (1.302, 103.876), (1.304, 103.876), (1.305, 103.874), (1.304, 103.871),
        (1.302, 103.870), (1.298, 103.87), (1.294, 103.869), (1.290, 103.864), (1.289, 103.859),
      ],
    ]
    let titles = ["滨海湾晨跑", "滨海花园慢跑", "河岸长跑"]
    let distances = [5.2, 8.1, 10.5, 6.2, 7.5, 9.0, 5.1, 8.0, 10.2, 4.8, 7.1, 9.5]
    return (0..<45).map { i in
      let d = i / 3 * 7 + [2, 4, 6][i % 3]
      let km = distances[i % distances.count]
      let base = loops[i % 3]
      var points = [Point]()
      for (a, b) in zip(base, base.dropFirst()) {
        for j in 0..<15 {
          let t = Double(j) / 15
          let jitter = sin(Double(i * 2 + j) * 0.32) * 0.000055
          points.append(
            Point(lat: a.0 + (b.0 - a.0) * t + jitter, lon: a.1 + (b.1 - a.1) * t + jitter))
        }
      }
      if let first = points.first { points.append(first) }
      let bpm = 137 + (i * 7) % 21
      var readings = [Int]()
      for sample in 0..<100 {
        let t = Double(sample)
        let offset = 9.0 * sin(t * 0.18) + 3.0 * cos(t * 0.53)
        readings.append(bpm + Int(offset) - max(0, 25 - sample * 2))
      }
      let elapsed = Int(km * Double(348 + i * 7 % 38))
      var motion = [PaceBeat]()
      for (j, hr) in readings.enumerated() {
        let progress = Double(j) / Double(readings.count - 1)
        motion.append(
          PaceBeat(
            time: now.addingTimeInterval(Double(elapsed) * progress), meters: km * 1000 * progress,
            bpm: hr))
      }
      return Run(
        title: titles[i % 3], start: day(-d, from: now).addingTimeInterval(Double(22500 + i * 107)),
        km: km, seconds: elapsed,
        source: ["Apple 健康", "FIT", "GPX"][i % 3],
        segments: [points], pulse: bpm, pulseSeries: PulseSeries(readings, motion: motion))
    }
  }
}
