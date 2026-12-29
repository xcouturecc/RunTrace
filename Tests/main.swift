import Foundation

var count = 0
func check(_ ok: Bool, _ test: String) {
  precondition(ok, test)
  count += 1
  print("✓ \(test)")
}
func example(_ name: String) throws -> [Run] {
  let url = URL(fileURLWithPath: "Examples/" + name)
  return try RunFile.parse(Data(contentsOf: url), ext: url.pathExtension)
}
let gpx = try example("river.gpx")
check(
  gpx.count == 1 && gpx[0].seconds == 900 && gpx[0].segments[0].count == 5
    && (2...3).contains(gpx[0].km), "GPX route and elapsed time")
let tcx = try example("indoor.tcx")
check(
  tcx[0].km == 5 && tcx[0].pulse == 132 && tcx[0].pace == "6′00″" && !tcx[0].hasPath,
  "TCX indoor lap and HR")
let page = try example("activities.json")
check(
  page[0].seconds == 1680 && page[0].km == 4.2 && page[0].title.contains("公园"),
  "running_page activity")
check(
  RunFile.polyline("_p~iF~ps|U_ulLnnqC_mqNvxq" + String(UnicodeScalar(96)!) + "@").last
    == Point(lat: 43.252, lon: -126.453), "encoded polyline")
check(RunFile.polyline("~~").isEmpty, "malformed polyline")

func littleEndian(_ n: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) } }
func fixtureFIT(sport: UInt8) -> Data {
  var contents: [UInt8] = [64, 0, 0, 20, 0, 2, 0, 4, 0x85, 1, 4, 0x85]
  for n in 0...1 {
    contents += [0] + littleEndian(13_000_000 + n * 1000) + littleEndian(1_200_000_000 + n * 12000)
  }
  contents += [65, 0, 0, 18, 0, 5, 2, 4, 0x86, 5, 1, 0, 8, 4, 0x86, 9, 4, 0x86, 16, 1, 2]
  contents += [1] + littleEndian(1_000_000_000) + [sport]
  contents += littleEndian(1_545_000) + littleEndian(505_000) + [158]
  var file: [UInt8] = [12, 16, 0, 0] + littleEndian(contents.count) + Array(".FIT".utf8) + contents
  let sum = FIT.crc(file)
  file += [UInt8(sum & 255), UInt8(sum >> 8)]
  return Data(file)
}
let fit = try RunFile.parse(fixtureFIT(sport: 1), ext: "fit")
check(
  fit[0].km == 5.05 && fit[0].seconds == 1545 && fit[0].pulse == 158 && fit[0].hasPath,
  "FIT running session and records")
var broken = fixtureFIT(sport: 1)
broken[27] ^= 1
for (ext, data) in [
  ("fit", broken), ("fit", fixtureFIT(sport: 2)), ("fit", Data([14])), ("json", Data("[]".utf8)),
  ("gpx", Data("<trk>".utf8)), ("tcx", Data("<bad>".utf8)), ("zip", Data()),
] {
  let runs = try? RunFile.parse(data, ext: ext)
  check(runs == nil, "Reject invalid or unsupported \(ext)")
}
var library = [Run]()
let initial = Library.merge(gpx + page + fit + tcx, into: &library)
check(initial.added == 4 && library.count == 4, "multi-source import")
let duplicate = Library.merge(gpx + fit + tcx + page, into: &library)
check(duplicate.repeated == 4 && library.count == 4, "repeat import")
var extra = page[0]
extra.source = "GPX"
extra.start.addTimeInterval(9)
extra.segments = gpx[0].segments
let merged = Library.merge([extra], into: &library)
check(
  merged.updated == 1 && library.count == 4
    && library.contains { $0.source == "running_page" && $0.hasPath },
  "enrich duplicate across providers")
let data = try JSONEncoder().encode(library)
let roundTrip = try JSONDecoder().decode([Run].self, from: data)
check(roundTrip.map(\.id) == library.map(\.id), "persistent identifiers")
let sample = Sample.runs()
let analysis = Analysis(runs: sample, feeling: .normal, available: 25)
check(
  abs(analysis.recent.km - 23.8) < 0.001 && analysis.previous.count == 3,
  "adjacent nonoverlapping 7-day windows")
check(
  analysis.headline.contains("25") && analysis.estimatedDistance != nil,
  "duration adaptation and neighbor estimate")
check(
  Analysis(runs: [], feeling: .normal, available: 25).estimatedDistance == nil,
  "insufficient history")
let stop = Analysis(runs: sample, feeling: .sore, available: 45)
check(!stop.canExplain && stop.headline == "先暂停跑步", "discomfort takes priority")
check(
  Analysis(runs: sample, feeling: .tired, available: 45).headline == "休息一天",
  "fatigue overrides duration")
var today = sample
today[0].start = day()
check(
  Analysis(runs: today, feeling: .normal, available: 45).headline == "今天已完成",
  "avoid second training today")
print("Passed \(count) checks.")
