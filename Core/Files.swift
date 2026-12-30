import Foundation

#if canImport(FoundationXML)
  import FoundationXML
#endif

enum FileIssue: String, LocalizedError {
  case format = "文件格式无法识别，或缺少跑步距离、起始时间或时长。"
  case tooLarge = "单个文件上限为 32 MB，请分批导入。"
  case limit = "本批数据过多，请分成更小的批次。"
  var errorDescription: String? { rawValue }
}

enum RunFile {
  static let maxSize = 32 * 1024 * 1024
  static func parse(_ data: Data, ext: String) throws -> [Run] {
    guard data.count <= maxSize else { throw FileIssue.tooLarge }
    let runs: [Run]
    switch ext.lowercased() {
    case "gpx", "tcx", "xml": runs = try TrackXML().read(data)
    case "json": runs = try page(data)
    case "fit": runs = try FIT.read(data)
    default: throw FileIssue.format
    }
    guard !runs.isEmpty else { throw FileIssue.format }
    return runs
  }
  static func date(_ value: String) -> Date? {
    let iso = ISO8601DateFormatter()
    let text = value.replacingOccurrences(of: " ", with: "T")
    if let d = iso.date(from: text) { return d }
    iso.formatOptions.insert(.withFractionalSeconds)
    if let d = iso.date(from: text) { return d }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.date(from: value)
  }
  static func page(_ data: Data) throws -> [Run] {
    guard let records = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
      throw FileIssue.format
    }
    var runs = [Run]()
    for row in records {
      guard let sport = row["type"] as? String,
        ["run", "trailrun", "virtualrun", "running"].contains(sport.lowercased()),
        let meters = row["distance"] as? Double,
        let raw = row["start_date_local"] as? String ?? row["start_date"] as? String,
        let start = date(raw),
        let duration = row["moving_time"] as? String
      else { continue }
      let parts = duration.split(separator: ":").compactMap { Int($0) }
      guard parts.count == 3, (0...720).contains(parts[0]), (0..<60).contains(parts[1]),
        (0..<60).contains(parts[2])
      else { continue }
      let track = polyline(row["summary_polyline"] as? String ?? "")
      runs.append(
        Run(
          title: String((row["name"] as? String ?? "户外跑步").prefix(80)), start: start,
          km: meters / 1000,
          seconds: parts[0] * 3600 + parts[1] * 60 + parts[2], source: "running_page",
          segments: track.count > 1 ? [track] : [],
          pulse: (row["average_heartrate"] as? NSNumber)?.intValue,
          externalID: (row["run_id"] as? NSNumber)?.stringValue))
    }
    return runs
  }
  static func polyline(_ s: String) -> [Point] {
    var iter = s.utf8.makeIterator()
    var a = 0
    var b = 0
    var points = [Point]()
    func part(_ first: UInt8) -> Int? {
      var byte = first
      var n = 0
      for shift in stride(from: 0, through: 30, by: 5) {
        guard (63...126).contains(byte) else { return nil }
        let v = Int(byte) - 63
        n |= (v & 31) << shift
        if v < 32 { return n & 1 == 0 ? n >> 1 : ~(n >> 1) }
        guard let next = iter.next() else { return nil }
        byte = next
      }
      return nil
    }
    while let first = iter.next() {
      guard let lat = part(first), let second = iter.next(), let lon = part(second) else {
        return []
      }
      a += lat
      b += lon
      let p = Point(lat: Double(a) / 1e5, lon: Double(b) / 1e5)
      guard p.valid else { return [] }
      points.append(p)
    }
    return points
  }
}

final class TrackXML: NSObject, XMLParserDelegate {
  private let iso: ISO8601DateFormatter = ISO8601DateFormatter()
  private let precise: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions.insert(.withFractionalSeconds)
    return f
  }()
  private var runs = [Run]()
  private var value = "", parent = [String]()
  private var active = false, tcx = false
  private var lat: Double?, lon: Double?, first: Date?, last: Date?
  private var line = [Point](), lines = [[Point]]()
  private var meters = 0.0, measured = 0.0, duration = 0.0
  private var readings = [Int](), title = ""
  private var motion = [PaceBeat]()
  private var stamp: Date?
  private var sampleDistance: Double?
  private var pointRate: Int?
  func read(_ data: Data) throws -> [Run] {
    let p = XMLParser(data: data)
    p.shouldProcessNamespaces = true
    p.shouldResolveExternalEntities = false
    p.externalEntityResolvingPolicy = .never
    p.delegate = self
    guard p.parse() else { throw FileIssue.format }
    return runs
  }
  func parser(
    _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
    qualifiedName: String?, attributes a: [String: String]
  ) {
    if parent.count > 100 {
      parser.abortParsing()
      return
    }
    parent.append(name)
    value = ""
    switch name {
    case "trk", "Activity":
      tcx = name == "Activity"
      active = !tcx || a["Sport"]?.lowercased() == "running"
      first = nil
      last = nil
      lines = []
      line = []
      meters = 0
      duration = 0
      measured = 0
      readings = []
      motion = []
      title = ""
    case "Lap":
      if first == nil, let stamp = a["StartTime"] {
        first = iso.date(from: stamp) ?? precise.date(from: stamp)
      }
    case "trkpt", "Trackpoint":
      sampleDistance = nil
      stamp = nil
      pointRate = nil
      lat = Double(a["lat"] ?? "")
      lon = Double(a["lon"] ?? "")
    default: break
    }
  }
  func parser(_ parser: XMLParser, foundCharacters s: String) {
    if value.count < 1024 { value += s }
  }
  func parser(
    _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
  ) {
    _ = parent.popLast()
    guard active else { return }
    let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    switch name {
    case "type" where parent.last == "trk":
      if ["ride", "cycling", "biking", "swimming", "walking", "hiking"].contains(text.lowercased())
      {
        active = false
      }
    case "name" where parent.last == "trk": title = String(text.prefix(80))
    case "LatitudeDegrees": lat = Double(text)
    case "LongitudeDegrees": lon = Double(text)
    case "time", "Time", "Id":
      if let d = iso.date(from: text) ?? precise.date(from: text) {
        first = first ?? d
        last = d
        if parent.last == "Trackpoint" || parent.last == "trkpt" { stamp = d }
      }
    case "TotalTimeSeconds" where parent.last == "Lap": duration += Double(text) ?? 0
    case "DistanceMeters" where parent.last == "Lap": measured += Double(text) ?? 0
    case "DistanceMeters" where parent.last == "Trackpoint": sampleDistance = Double(text)
    case "hr", "Value":
      if name == "hr" || parent.last == "HeartRateBpm", let n = Int(text), (25...250).contains(n) {
        readings.append(n)
        pointRate = n
      }
    case "Trackpoint", "trkpt":
      defer {
        if let stamp, let pointRate,
          let progress = sampleDistance ?? (lat != nil && lon != nil ? meters : nil)
        {
          motion.append(PaceBeat(time: stamp, meters: progress, bpm: pointRate))
        }
      }
      guard let lat, let lon else { return }
      let p = Point(lat: lat, lon: lon)
      guard p.valid else { return }
      if let prev = line.last { meters += prev.distance(to: p) }
      line.append(p)
    case "Track", "trkseg": finishLine()
    case "trk", "Activity":
      active = false
      finishLine()
      guard let first else { return }
      let elapsed = duration > 0 ? duration : (last ?? first).timeIntervalSince(first)
      guard (1...2_592_000).contains(elapsed) else { return }
      let km = (measured > 0 ? measured : meters) / 1000
      guard (0.01...2000).contains(km) else { return }
      let hr = PulseSeries(readings, motion: motion, end: motion.last?.time)
      runs.append(
        Run(
          title: title.isEmpty ? "跑步训练" : title, start: first, km: km,
          seconds: Int(elapsed.rounded()),
          source: tcx ? "TCX" : "GPX", segments: lines, pulse: hr?.average, pulseSeries: hr))
    default: break
    }
  }
  private func finishLine() {
    if line.count > 1 { lines.append(line) }
    line = []
  }
}
