import Foundation

/// FIT activity reader for running sessions. Ignore unknown and developer fields by their declared size.
enum FIT {
  struct Definition {
    let kind: Int
    let big: Bool
    var fields: [(number: Int, size: Int)] = []
  }
  static func crc(_ bytes: [UInt8]) -> UInt16 {
    var state: UInt16 = 0
    for b in bytes {
      state ^= UInt16(b)
      for _ in 0..<8 { state = state & 1 != 0 ? (state >> 1) ^ 0xA001 : state >> 1 }
    }
    return state
  }
  static func read(_ data: Data) throws -> [Run] {
    let b = [UInt8](data)
    guard b.count > 14, b[0] >= 12, b[8..<12].elementsEqual(".FIT".utf8) else {
      throw FileIssue.format
    }
    let size = (0..<4).reduce(0) { $0 | Int(b[4 + $1]) << ($1 * 8) }
    var i = Int(b[0])
    let end = i + size
    guard end + 2 == b.count, crc(b) == 0 else { throw FileIssue.format }
    func take(_ n: Int, _ big: Bool = false) throws -> Int {
      guard n >= 0, i + n <= end else { throw FileIssue.format }
      defer { i += n }
      if n > 4 { return 0 }
      var value = 0
      for j in 0..<n { value |= Int(b[i + j]) << ((big ? n - 1 - j : j) * 8) }
      return value
    }
    var definitions = [Int: Definition]()
    var result = [Run]()
    var records = [Point]()
    var segments = [[Point]]()
    var heart = [Int]()
    var motion = [PaceBeat]()
    func split() {
      if records.count > 1 { segments.append(records) }
      records = []
    }
    while i < end {
      let header = try take(1)
      let short = header & 128 != 0
      let local = short ? (header >> 5) & 3 : header & 15
      if !short && header & 64 != 0 {
        _ = try take(1)
        let big = try take(1) == 1
        var def = Definition(kind: try take(2, big), big: big)
        for _ in 0..<(try take(1)) {
          def.fields.append((try take(1), try take(1)))
          _ = try take(1)
        }
        if header & 32 != 0 {
          for _ in 0..<(try take(1)) {
            _ = try take(1)
            def.fields.append((-1, try take(1)))
            _ = try take(1)
          }
        }
        definitions[local] = def
        continue
      }
      guard let def = definitions[local] else { throw FileIssue.format }
      var fields = [Int: Int]()
      for f in def.fields {
        if short && f.number == 253 { continue }
        let value = try take(f.size, def.big)
        if f.number >= 0 && f.size <= 4 && (def.kind == 18 || def.kind == 20) {
          fields[f.number] = value
        }
      }
      if def.kind == 20 {
        if let rate = fields[3], (25...250).contains(rate) {
          heart.append(rate)
          if let tick = fields[253], tick < 0xffff_ffff, let cm = fields[5], cm < 0xffff_ffff {
            motion.append(
              PaceBeat(
                time: Date(timeIntervalSince1970: Double(tick) + 631_065_600),
                meters: Double(cm) / 100, bpm: rate))
          }
        }
        if let a = fields[0], let o = fields[1], a != 0x7fff_ffff, o != 0x7fff_ffff {
          let factor = 180.0 / 2_147_483_648
          let p = Point(
            lat: Double(Int32(truncatingIfNeeded: a)) * factor,
            lon: Double(Int32(truncatingIfNeeded: o)) * factor)
          if p.valid { records.append(p) } else { split() }
        } else if fields[0] != nil || fields[1] != nil {
          split()
        }
      }
      if def.kind == 18 {
        split()
        defer {
          segments = []
          heart = []
          motion = []
        }
        guard fields[5] == 1, let stamp = fields[2], let cm = fields[9],
          let ms = fields[8] ?? fields[7]
        else { continue }
        let start = Date(timeIntervalSince1970: Double(stamp) + 631_065_600)
        var finish: Date?
        if let elapsed = fields[7], elapsed > 0, elapsed < 0xffff_ffff {
          finish = start.addingTimeInterval(Double(elapsed) / 1000)
        } else if let until = fields[253], until > stamp, until < 0xffff_ffff {
          finish = Date(timeIntervalSince1970: Double(until) + 631_065_600)
        }
        let readings = PulseSeries(heart, motion: motion, end: finish)
        result.append(
          Run(
            title: "跑步训练", start: start, km: Double(cm) / 100000, seconds: ms / 1000, source: "FIT",
            segments: segments,
            pulse: fields[16].flatMap { (25...250).contains($0) ? $0 : nil } ?? readings?.average,
            pulseSeries: readings))
      }
    }
    return result
  }
}
