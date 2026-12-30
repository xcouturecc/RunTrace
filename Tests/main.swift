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
func fixtureFIT(
  sport: UInt8, stamp: Int = 1_000_000_000, seconds: Int = 1545,
  meters: Int = 5050, hasGPS: Bool = true
) -> Data {
  var contents: [UInt8] = [64, 0, 0, 20, 0, 3, 0, 4, 0x85, 1, 4, 0x85, 3, 1, 2]
  for n in 0...1 {
    contents +=
      [0] + littleEndian(hasGPS ? 13_000_000 + n * 1000 : 0x7fff_ffff)
      + littleEndian(1_200_000_000 + n * 12000)
    contents.append(UInt8(150 + n * 16))
  }
  contents += [65, 0, 0, 18, 0, 5, 2, 4, 0x86, 5, 1, 0, 8, 4, 0x86, 9, 4, 0x86, 16, 1, 2]
  contents += [1] + littleEndian(stamp) + [sport]
  contents += littleEndian(seconds * 1000) + littleEndian(meters * 100) + [158]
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

let activityJSON = Data(
  """
  [{"activityId":901,"ownerId":22,"activityName":"River","activityType":{"typeKey":"running"},"startTimeGMT":"2025-02-08 01:00:00","distance":5050.0,"duration":1545.2,"averageHR":142.2,"hasPolyline":true}]
  """.utf8)
let garminStamp = Int(gpx[0].start.timeIntervalSince1970) - 631_065_600
let apiFixture = fixtureFIT(sport: 1, stamp: garminStamp)
let receive: SendRequest = { req, limit in
  guard let url = req.url, url.host == "personal.connectapi.garmin.cn" else {
    throw SyncIssue.badURL
  }
  if req.httpMethod == "POST" {
    precondition(req.value(forHTTPHeaderField: "Authorization") == "ApiKey testValue")
    return WireResponse(code: 200, data: Data("one.two.three".utf8))
  }
  precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer one.two.three")
  if url.path.contains("activitylist-service") {
    precondition(url.absoluteString.contains("activityType=running"))
    return WireResponse(code: 200, data: activityJSON)
  }
  precondition(url.path.hasSuffix("/activity/901"))
  return WireResponse(code: 200, data: apiFixture)
}
let client = GarminFeed(feed: .garminCN, key: "testValue", send: receive)
let partial = try await client.fetch(state: Connection(), existing: [], budget: 0)
check(
  partial.state.pending == ["901"] && !partial.runs[0].hasPath,
  "limited route budget leaves a retryable ID")
let mismatch = try await TrackQueue.complete(
  feed: .garminCN, state: partial.state, records: partial.runs, existing: [], missing: [],
  budget: 1, skipped: 0
) { _ in fixtureFIT(sport: 1) }
check(
  !mismatch.runs[0].hasPath && mismatch.runs[0].pulseSeries == nil
    && mismatch.state.pending == ["901"], "reject GPS and pulse from an unrelated FIT")
let pulseFirst = try await TrackQueue.complete(
  feed: .garminCN, state: partial.state, records: partial.runs, existing: [], missing: [],
  budget: 1, skipped: 0
) { _ in fixtureFIT(sport: 1, stamp: garminStamp, hasGPS: false) }
check(
  !pulseFirst.runs[0].hasPath && pulseFirst.runs[0].pulseSeries?.maxBPM == 166
    && pulseFirst.state.pending == ["901"], "retain heart rate while waiting for delayed GPS")
let firstBatch = try await client.fetch(state: partial.state, existing: partial.runs)
check(
  firstBatch.state.pending.isEmpty && firstBatch.runs[0].hasPath, "pending FIT route downloaded")
check(
  firstBatch.runs[0].start == gpx[0].start && firstBatch.runs[0].pulse == 142,
  "Garmin time is UTC and summary HR has priority")
var refreshed = [Run]()
_ = Library.merge(firstBatch.runs, into: &refreshed)
let repeated = try await client.fetch(state: firstBatch.state, existing: refreshed, budget: 0)
check(repeated.state.pending.isEmpty && repeated.runs[0].segments.isEmpty, "skip known routes")
var edit = firstBatch.runs[0]
edit.title = "Renamed"
let corrected = Library.merge([edit], into: &refreshed)
check(
  corrected.updated == 1 && refreshed.count == 1 && refreshed[0].title == edit.title,
  "same source corrections")
var withApple = firstBatch.runs[0]
withApple.source = "Apple 健康"
withApple.externalID = "workout-id"
withApple.segments = []
var combined = [withApple]
_ = Library.merge(firstBatch.runs, into: &combined)
check(
  combined.count == 1 && combined[0].identities.contains("佳明中国:901") && combined[0].hasPath,
  "cross-source IDs survive merge")
var prior = Connection()
prior.checked = Date(timeIntervalSince1970: 1_750_000_000)
let otherRegion = GarminFeed(
  feed: .garminGlobal, key: "testValue",
  send: { req, _ in
    precondition(req.url?.host == "personal.connectapi.garmin.com")
    if req.httpMethod == "POST" { return WireResponse(code: 200, data: Data("one.two.three".utf8)) }
    precondition(req.url!.absoluteString.contains("&startDate="))
    return WireResponse(code: 200, data: Data("[]".utf8))
  })
let latest = try await otherRegion.fetch(state: prior, existing: [])
check(latest.runs.isEmpty, "global region and rolling date filter")
do {
  let bad = GarminFeed(
    feed: .garminCN, key: "unusable", send: { _, _ in WireResponse(code: 401, data: Data()) })
  _ = try await bad.authorize()
  check(false, "credential rejection")
} catch SyncIssue.credentials { check(true, "credential rejection") }
let rawURL = try PageFeed.address("https://github.com/runner/my-page")
check(
  rawURL.absoluteString
    == "https://raw.githubusercontent.com/runner/my-page/HEAD/src/static/activities.json",
  "repo shorthand")
let invalid = try? PageFeed.address("https://bad.example/data?token=secret")
check(invalid == nil, "do not accept keys in feed query strings")
let pageBytes = try Data(contentsOf: URL(fileURLWithPath: "Examples/activities.json"))
let initialFeed = try await PageFeed.fetch(
  rawURL.absoluteString, state: Connection(),
  send: { _, _ in
    WireResponse(code: 200, data: pageBytes, etag: "fixture-v1")
  })
let unchanged = try await PageFeed.fetch(
  rawURL.absoluteString, state: initialFeed.state,
  send: { req, _ in
    precondition(req.value(forHTTPHeaderField: "If-None-Match") == "fixture-v1")
    return WireResponse(code: 304, data: Data())
  })
check(
  initialFeed.runs.count == 1 && unchanged.runs.isEmpty
    && unchanged.state.etag == initialFeed.state.etag, "HTTP 304 reuses cached version")
let invalidZip = try? FITArchive.unpack(Data(repeating: 0, count: 45))
check(invalidZip == nil, "reject malformed ZIP")
let fixtureDirectory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(
  UUID().uuidString)
try FileManager.default.createDirectory(at: fixtureDirectory, withIntermediateDirectories: true)
try apiFixture.write(to: fixtureDirectory.appendingPathComponent("test.fit"))
let zipper = Process()
zipper.currentDirectoryURL = fixtureDirectory
zipper.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
zipper.arguments = ["-q", "-9", "test.zip", "test.fit"]
try zipper.run()
zipper.waitUntilExit()
let zipped = try Data(contentsOf: fixtureDirectory.appendingPathComponent("test.zip"))
let unwrapped = try FITArchive.unpack(zipped)
check(unwrapped == apiFixture, "extract original FIT from ZIP")

let corosFIT = fixtureFIT(sport: 1, stamp: 1_700_000_000 - 631_065_600, seconds: 2910, meters: 8100)
let coros = CorosFeed(
  feed: .corosCN,
  send: { req, _ in
    let url = req.url!
    if url.host == "files.example.org" {
      precondition(
        req.value(forHTTPHeaderField: "accessToken") == nil
          && req.value(forHTTPHeaderField: "Cookie") == nil)
      return WireResponse(code: 200, data: corosFIT)
    }
    precondition(url.host == "teamcnapi.coros.com")
    switch url.path {
    case "/account/login":
      precondition(
        req.httpMethod == "POST"
          && !String(decoding: req.httpBody!, as: UTF8.self).contains("fixturePassword"))
      return WireResponse(
        code: 200,
        data: Data(#"{"result":"0000","data":{"accessToken":"fixture","userId":"12"}}"#.utf8))
    case "/activity/query":
      precondition(req.value(forHTTPHeaderField: "accessToken") == "fixture")
      if url.absoluteString.contains("pageNumber=2") {
        return WireResponse(
          code: 200,
          data: Data(
            #"{"data":{"totalPage":2,"dataList":[{"labelId":902,"sportType":101,"startTime":1700086400,"distance":4100,"totalTime":1400}]}}"#
              .utf8))
      }
      return WireResponse(
        code: 200,
        data: Data(
          #"{"data":{"totalPage":2,"dataList":[{"labelId":"477872651163959602","sportType":100,"name":"公园跑","startTime":1700000000,"distance":8100,"workoutTime":2910,"avgHr":142}]}}"#
            .utf8))
    default:
      precondition(
        req.httpMethod == "POST"
          && url.absoluteString.contains("labelId=477872651163959602&sportType=100&fileType=4"))
      return WireResponse(
        code: 200,
        data: Data(#"{"data":{"fileUrl":"https://files.example.org/file.fit?expires=42"}}"#.utf8))
    }
  })
let session = try await coros.login(account: "runner", password: "fixturePassword")
var full = Connection()
full.rangeDays = 0
let china = try await coros.fetch(value: session, state: full, existing: [])
check(
  china.runs.count == 2 && china.runs[0].km == 8.1 && china.runs[0].hasPath
    && china.runs[0].pulse == 142,
  "COROS China, legacy sign-in, multiple pages, large IDs, isolated signed FIT download")
check(
  !china.runs[1].hasPath && china.state.pending.isEmpty && china.state.accountID == "12",
  "indoor running and session owner")
let us = CorosFeed(
  feed: .corosUS,
  send: { req, _ in
    precondition(
      req.url?.host == "teamapi.coros.com" && req.value(forHTTPHeaderField: "Cookie") == nil)
    return WireResponse(code: 200, data: Data(#"{"result":"0000","data":{"count":0}}"#.utf8))
  })
let empty = try await us.fetch(value: session, state: full, existing: [])
check(empty.runs.isEmpty, "US count=0 may omit dataList")
let retry = try await coros.fetch(value: session, state: full, existing: [], budget: 0)
check(retry.state.pending.count == 1, "queue only outdoor COROS paths")
full.accountID = "111"
do {
  _ = try await us.fetch(value: session, state: full, existing: [])
  check(false, "changed COROS account refused")
} catch SyncIssue.differentOwner { check(true, "changed COROS account refused") }
let icu = IntervalsFeed(
  key: "fake",
  send: { req, _ in
    precondition(
      req.url?.host == "intervals.icu"
        && req.value(forHTTPHeaderField: "Authorization") == "Basic "
          + Data("API_KEY:fake".utf8).base64EncodedString()
    )
    if req.httpMethod == "POST" {
      let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [[String: Any]]
      precondition(
        req.url?.path.hasSuffix("activities/manual/bulk") == true
          && body[0]["distance"] as? Double == 8100 && body[0]["external_id"] != nil
          && body[0]["average_heartrate"] == nil
          && !String(decoding: req.httpBody!, as: UTF8.self).contains("公园跑"))
      return WireResponse(code: 201, data: Data(#"[{"id":"i99"}]"#.utf8))
    }
    if req.url!.path.hasSuffix("/0") {
      return WireResponse(code: 200, data: Data(#"{"id":"i24"}"#.utf8))
    }
    return WireResponse(
      code: 200,
      data: Data(
        #"[{"id":"i3","type":"Run","distance":5020,"start_date":"2024-03-01T00:00:00Z","moving_time":1800},{"id":"i4","type":"Ride"},{"id":"i5","type":"Run","source":"STRAVA"}]"#
          .utf8))
  })
let incoming = try await icu.fetch(state: Connection())
check(
  incoming.runs.count == 1 && incoming.runs[0].seconds == 1800 && incoming.state.accountID == "i24",
  "Intervals run summary, omit other sports and restricted sources")
let remoteID = try await icu.write(china.runs[0])
check(remoteID == "i99", "Intervals manual upsert includes stable ID and only summary data")
let outgoing = Transfer(from: .corosCN, to: .intervals)
check(
  Transfer.all.count == 12 && Set(Transfer.all.map(\.id)).count == 12
    && Transfer.all.allSatisfy { $0.from != $0.to }, "12 independent one-way transfers")
check(
  outgoing.pending(china.runs, since: .now).isEmpty
    && outgoing.pending(china.runs, since: .distantPast).count == 2, "new runs only by default")
var delivered = china.runs[0]
delivered.linkedIDs = ["Intervals.icu:" + remoteID]
check(outgoing.pending([delivered], since: .distantPast).isEmpty, "skip acknowledged writes")
check(
  Transfer(from: .intervals, to: .health).pending([delivered], since: .distantPast).isEmpty,
  "no forwarding of received copies")
let both = Transfer.all.filter { Set([$0.from, $0.to]) == Set([Feed.health, Feed.intervals]) }
check(
  both.count == 2
    && Transfer(from: .health, to: .corosCN).pending([withApple], since: .distantPast).isEmpty,
  "only authorized directions")

let uploader = StravaUpload(
  access: "tempfixture",
  send: { req, _ in
    precondition(
      req.url?.host == "www.strava.com"
        && req.value(forHTTPHeaderField: "Authorization") == "Bearer tempfixture")
    if req.url?.path == "/api/v3/athlete" {
      return WireResponse(code: 200, data: Data(#"{"id":42}"#.utf8))
    }
    if req.httpMethod == "POST" {
      precondition(
        req.url?.path == "/api/v3/uploads" && req.httpBody?.range(of: apiFixture) != nil
          && req.value(forHTTPHeaderField: "Content-Type")?.contains("multipart/form-data") == true)
      return WireResponse(
        code: 201, data: Data(#"{"id":567890123456,"activity_id":null,"error":null}"#.utf8))
    }
    precondition(req.url?.path == "/api/v3/uploads/567890123456")
    return WireResponse(
      code: 200, data: Data(#"{"id":567890123456,"activity_id":12345678,"error":null}"#.utf8))
  })
let athleteID = try await uploader.athlete()
let copyRun = try FIT.read(apiFixture)[0]
let accepted = try await uploader.upload(zipped, for: copyRun, athlete: athleteID)
check(
  athleteID == 42 && accepted.activity == nil && !accepted.failed,
  "Strava checks owner and submits original FIT. Accepted is not complete")
let finished = try await uploader.status(accepted)
check(finished.activity == 12_345_678 && finished.job == accepted.job, "Strava 64-bit job status")
do {
  _ = try await uploader.upload(apiFixture, for: china.runs[0], athlete: athleteID)
  check(false, "unrelated FIT is never sent")
} catch SyncIssue.invalidArchive { check(true, "unrelated FIT is never sent") }

let edge = Date(timeIntervalSince1970: 1_700_000_000)
let hours = Recovery.sleepHours(
  [
    DateInterval(start: edge, duration: 18000),
    DateInterval(start: edge.addingTimeInterval(14400), duration: 10800),
  ], from: edge, until: edge.addingTimeInterval(28800))
check(hours == 7, "overlapping stages cannot inflate sleep")
let time = day().addingTimeInterval(400)
var history = Recovery(.health, date: time)
for i in 1...6 { history.add(.hrv, Double(i * 10), dayKey: Recovery.key(day(-i, from: time))) }
check(
  history.trend(.hrv).baseline == 35 && history.trend(.hrv).today == nil,
  "missing HRV not treated as zero")
history.add(.hrv, 89, dayKey: Recovery.key(time))
history.add(.hrv, 91, dayKey: Recovery.key(time))
check(
  history.trend(.hrv).today == 90 && history.trend(.hrv).baseline == 35,
  "today excluded from personal reference")
let samples = PulseSeries([0, 25, 251, 149, 160, 255])
check(
  samples?.count == 3 && samples?.minBPM == 25 && samples?.maxBPM == 160,
  "reject invalid heart samples")
let trend = PulseSeries(Array(repeating: 120, count: 661) + [188])
check(
  trend?.plot.contains(188) == true && trend!.plot.count <= 360,
  "heart curve retains peaks in a bounded plot")
let metricsDay = Fmt.date(time, "yyyy-MM-dd")
let vitalsClient = GarminFeed(
  feed: .garminCN, key: "fake",
  send: { req, _ in
    let path = req.url!.path
    if req.httpMethod == "POST" {
      return WireResponse(code: 200, data: Data("test.test.test".utf8))
    }
    let body: String
    if path.contains("sleep-service") {
      body = "[{\"calendarDate\":\"\(metricsDay)\",\"sleepTimeSeconds\":25200}]"
    } else if path.contains("hrv-service") {
      body = "{\"hrvSummaries\":[{\"calendarDate\":\"\(metricsDay)\",\"lastNightAvg\":58}]}"
    } else {
      body = "{\"data\":[{\"calendarDate\":\"\(metricsDay)\",\"restingHeartRate\":53}]}"
    }
    return WireResponse(code: 200, data: Data(body.utf8))
  })
let result = try await vitalsClient.healthMetrics(date: time)
check(
  result.trend(.sleep).today == 7 && result.trend(.hrv).today == 58
    && result.trend(.resting).today == 53, "Garmin sleep HRV resting pulse")
let missingSleep = GarminFeed(
  feed: .garminGlobal, key: "fake",
  send: { req, _ in
    if req.httpMethod == "POST" {
      return WireResponse(code: 200, data: Data("test.test.test".utf8))
    }
    if req.url!.path.contains("sleep-service") {
      return WireResponse(code: 403, data: Data())
    }
    let body =
      "[{\"calendarDate\":\"\(metricsDay)\",\"restingHeartRate\":\"48\",\"lastNightAvg\":-1}]"
    return WireResponse(code: 200, data: Data(body.utf8))
  })
let partialHealth = try await missingSleep.healthMetrics(date: time)
check(
  partialHealth.trend(.sleep).today == nil && partialHealth.trend(.hrv).today == nil
    && partialHealth.trend(.resting).today == 48 && !partialHealth.notes.isEmpty,
  "missing sleep permission or invalid HRV does not hide a valid resting heart rate")
let evo = CorosFeed(
  feed: .corosCN,
  send: { req, _ in
    precondition(req.url!.path == "/analyse/dayDetail/query")
    let data =
      "{\"data\":{\"dayList\":[{\"happenDay\":\(Recovery.key(time)),\"rhr\":51,\"avgSleepHrv\":56,\"tib\":8}]}}"
    return WireResponse(code: 200, data: Data(data.utf8))
  })
let daily = try await evo.healthMetrics(value: session, date: time)
check(
  daily.trend(.hrv).today == 56 && daily.trend(.resting).today == 51
    && daily.trend(.sleep).today == nil, "COROS time in bed is not sleep")
var augmented = daily
var nightly = Recovery(.health, date: time)
nightly.add(.sleep, 6.5, dayKey: Recovery.key(time))
nightly.add(.hrv, 90, dayKey: Recovery.key(time))
augmented.samplesFromHealth(nightly)
check(
  augmented.trend(.hrv).today == 56 && augmented.trend(.sleep).today == 6.5,
  "supplement COROS sleep without mixing SDNN into the nightly HRV trend")
let noRuns = Analysis(runs: [], feeling: .normal, available: 25, now: time)
check(
  Brief(
    runs: [], now: time, window: .week, report: noRuns, feeling: .normal, recovery: daily,
    includePulse: false) == nil
    && Brief(
      runs: [], now: time, window: .week, report: noRuns, feeling: .normal, recovery: daily,
      includePulse: true)?.text.contains("夜间 HRV") == true,
  "health-only analysis requires opt-in when there is no running history")
var custom = ModelConfig(
  remote: true, address: "https://models.example.org/v1/chat/completions", model: "mock",
  key: "test-key")
let ai = ModelClient(
  config: custom,
  send: { req, _ in
    precondition(
      req.url!.host == "models.example.org"
        && req.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
    if req.httpMethod == "GET" {
      precondition(req.url!.path == "/v1/models")
      return WireResponse(code: 200, data: Data(#"{"data":[{"id":"mock"},{"id":"mock"}]}"#.utf8))
    }
    precondition(req.url!.path == "/v1/chat/completions")
    let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
    precondition(obj["model"] as? String == "mock" && obj["stream"] as? Bool == false)
    return WireResponse(
      code: 200, data: Data(#"{"choices":[{"message":{"content":"分析结果"}}]}"#.utf8))
  })
let listed = try await ai.models()
try await ai.test()
let oneRun = try await ai.explain("测试")
check(listed == ["mock"] && oneRun == "分析结果", "custom model discovery, test and completion")
custom.changeAddress("https://second.example.org")
check(custom.key.isEmpty && custom.model.isEmpty, "endpoint edits discard old credential")
for invalidBase in [
  "http://host.example.org", "https://a:b@host.example.org", "https://host.example.org/path?q=key",
  "https://host.example.org/#access",
] {
  let url = try? ModelConfig(address: invalidBase).base()
  check(url == nil, "reject unsafe model address")
}
let rootEndpoint = try ModelConfig(
  remote: true, address: "https://example.org/chat/completions",
  model: "test"
).checked()
let preserved = try rootEndpoint.checked().base().appendingPathComponent("chat/completions")
check(
  preserved.absoluteString == "https://example.org/chat/completions",
  "preserve an explicit chat endpoint with no version prefix")
let single = Analysis(runs: [gpx[0]], feeling: .normal, available: 20)
check(
  Brief(runs: [gpx[0]], now: time, window: .run, report: single, feeling: .normal) != nil,
  "review is available after a single recorded run")
let sampleRuns = Sample.runs(now: time)
let mockReport = Analysis(runs: sampleRuns, feeling: .normal, available: 25, now: time)
let plain = Brief(runs: sampleRuns, now: time, window: .week, report: mockReport, feeling: .normal)!
check(
  !plain.text.contains("心率") && !plain.text.contains("滨海") && !plain.text.contains("103.8"),
  "default brief excludes heart data, titles and coordinates")
let detailed = Brief(
  runs: sampleRuns, now: time, window: .month, report: mockReport, feeling: .normal,
  recovery: history, includePulse: true)!
check(
  detailed.text.contains("SDNN") && detailed.text.contains("运动心率")
    && detailed.text.contains("28 天"), "opt-in recovery and pulse facts")
check(
  Brief(runs: sampleRuns, now: time, window: .run, report: mockReport, feeling: .sore) == nil,
  "discomfort pauses all model advice")
let denied = ModelClient(
  config: ai.config, send: { _, _ in WireResponse(code: 401, data: Data("private".utf8)) })
do {
  _ = try await denied.explain("test")
  check(false, "auth rejected")
} catch ModelError.permission { check(true, "no raw API error reflected") }

check(
  fit[0].pulseSeries?.maxBPM == 166 && fit[0].pulseSeries?.average == 158,
  "FIT samples and peak heart rate")
check(
  firstBatch.runs[0].pulseSeries?.maxBPM == 166 && firstBatch.runs[0].pulse == 142,
  "Garmin keeps device average with detailed sensor curve")
check(tcx[0].pulseSeries?.count == 1, "retain sparse TCX heart samples without inventing a curve")
let primary = Run(
  title: "Original", start: day(-1), km: 5, seconds: 1500, source: "FIT", pulse: 145)
var lastRuns = [Run]()
for i in 1...4 {
  var item = Run(
    title: "Past", start: day(-i - 1), km: 5, seconds: 1500, source: "FIT", pulse: 139 + i)
  if i == 4 {
    item.source = "other"
    item.pulse = 220
  }
  lastRuns.append(item)
}
var fast = Run(title: "Fast", start: day(-7), km: 5, seconds: 1120, source: "FIT", pulse: 192)
lastRuns.append(fast)
let comparePulse = PulseComparison(run: primary, runs: lastRuns)
check(
  comparePulse?.typical == 141 && comparePulse?.count == 3,
  "compare heart rates only for similar pace distance and source")
let privateBrief = Brief(
  runs: sampleRuns, now: time, window: .month, report: mockReport, feeling: .tired,
  recovery: history, includePulse: false)!
check(
  !privateBrief.text.contains("疲惫") && !privateBrief.text.contains("SDNN")
    && !privateBrief.text.contains("心率"), "default custom prompt never includes personal recovery")
check(
  combined[0].routeSource == Feed.garminCN.name && combined[0].pulseSeries != nil,
  "merged activity retains contributing track source and pulse samples")
check(
  HeartPacket.decode(Data([0, 149])) == .rate(149)
    && HeartPacket.decode(Data([1, 173, 0])) == .rate(173), "Bluetooth SIG 8-bit and 16-bit HR")
check(
  HeartPacket.decode(Data([0x1e, 145, 3, 0, 0x10, 0x04])) == .rate(145)
    && HeartPacket.decode(Data([4, 120])) == .noContact,
  "skip RR and energy, respect sensor contact")
check(
  HeartPacket.decode(Data([1, 88])) == .invalid
    && HeartPacket.decode(Data([16, 100, 1])) == .invalid
    && HeartPacket.decode(Data([1, 60, 1])) == .invalid
    && HeartPacket.decode(Data([8, 112])) == .invalid, "truncated and implausible Bluetooth packets"
)
let zoneLimits = ZoneLimits(edges: [115, 135, 155, 175])
let rawRates = PulseSeries([110, 115, 134, 135, 155, 175, 190])!
check(
  zoneLimits.shares(rawRates) == [1, 2, 1, 1, 2] && !ZoneLimits(edges: [110, 130, 130, 170]).valid,
  "training zone boundaries and invalid thresholds")
check(zoneLimits.shares(trend!)?.reduce(0, +) == 662, "zone counts come from original samples")
let recoveryPoints = [
  Beat(time: edge.addingTimeInterval(-2), bpm: 166),
  Beat(time: edge.addingTimeInterval(57), bpm: 131),
  Beat(time: edge.addingTimeInterval(60), bpm: 128),
  Beat(time: edge.addingTimeInterval(122), bpm: 114),
]
let after = PostRun(at: edge, samples: recoveryPoints)
check(
  after?.drop1 == 38 && after?.drop2 == 52, "heart rate 1 and 2 minutes after the actual finish")
check(
  PostRun(
    at: edge, samples: [recoveryPoints[0], Beat(time: edge.addingTimeInterval(89), bpm: 138)])
    == nil,
  "no invented post-run values between distant samples")
let motionPoints = (0...240).map { n -> PaceBeat in
  PaceBeat(
    time: edge.addingTimeInterval(Double(n) * 5), meters: Double(n) * 15, bpm: n < 120 ? 140 : 150)
}
let drift = HeartDrift(motionPoints)
check(
  abs((drift?.percent ?? 0) - 6.64) < 0.1 && HeartDrift(Array(motionPoints.prefix(90))) == nil,
  "pace-adjusted cardiac drift only on long enough efforts")
let sparseMotion = motionPoints.filter { $0.meters < 400 || $0.meters > 1700 }
check(HeartDrift(sparseMotion) == nil, "insufficient moving coverage hides drift")
let activityDate = day(-3)
let yesterday = day(-1, from: activityDate)
let nightStart = activityDate.addingTimeInterval(-3600)
let wake = activityDate.addingTimeInterval(7 * 3600)
let previousBeat = Beat(time: nightStart.addingTimeInterval(120), bpm: 52)
let nightBeat = Beat(time: activityDate.addingTimeInterval(120), bpm: 48)
let missingBeat = Beat(time: activityDate.addingTimeInterval(900), bpm: 70)
let dailyDay = HeartDay(
  date: activityDate, source: "private device",
  samples: [
    previousBeat, nightBeat, missingBeat, Beat(time: activityDate.addingTimeInterval(121), bpm: 54),
    Beat(time: day(1, from: activityDate), bpm: 200),
  ],
  asleep: [
    DateInterval(start: nightStart, end: activityDate.addingTimeInterval(600)),
    DateInterval(
      start: activityDate.addingTimeInterval(30), end: activityDate.addingTimeInterval(500)),
    DateInterval(start: activityDate.addingTimeInterval(2400), end: wake),
  ], note: "private")
check(
  dailyDay.night?.points.count == 3 && dailyDay.night?.high == 54
    && dailyDay.daily.points.count == 3,
  "sleep crosses midnight, overlapping stages count once, awake samples stay out")
check(
  dailyDay.daily.bins.count == 2 && dailyDay.daily.bins[0].high == 54
    && dailyDay.daily.bins[1].start.timeIntervalSince(activityDate) == 900,
  "5 minute chart preserves gaps and peak")
let sleepStartMS = Int64(nightStart.timeIntervalSince1970 * 1000)
let sleepEndMS = Int64(wake.timeIntervalSince1970 * 1000)
let stampMS = Int64(nightBeat.time.timeIntervalSince1970 * 1000)
let previousDateString = Fmt.date(yesterday, "yyyy-MM-dd")
let heartAPI = GarminFeed(
  feed: .garminGlobal, key: "demo",
  send: { req, _ in
    if req.httpMethod == "POST" { return WireResponse(code: 200, data: Data("x.y.z".utf8)) }
    let url = req.url!
    precondition(url.host == "personal.connectapi.garmin.com")
    let body: String
    if url.path.contains("dailySleep") {
      body =
        "{\"dailySleepDTO\":{\"sleepStartTimestampGMT\":\(sleepStartMS),\"sleepEndTimestampGMT\":\(sleepEndMS)}}"
    } else {
      precondition(url.path == "/wellness-service/wellness/dailyHeartRate")
      let stamp = url.absoluteString.contains(previousDateString) ? sleepStartMS + 5000 : stampMS
      body = "{\"heartRateValues\":[[\(stamp),60],[\(stamp),null],[\(stamp),0],[\(stamp),255]]}"
    }
    return WireResponse(code: 200, data: Data(body.utf8))
  })
let clockDay = try await heartAPI.heartDay(activityDate)
check(
  clockDay.daily.points.count == 1 && clockDay.night?.points.count == 2,
  "Garmin daily endpoint reads the previous night and excludes invalid readings")
let noShare = Brief(
  runs: sampleRuns, now: time, window: .week, report: mockReport, feeling: .normal,
  dayHeart: (time, dailyDay.facts))
let withShare = Brief(
  runs: sampleRuns, now: time, window: .week, report: mockReport, feeling: .normal,
  includePulse: true,
  dayHeart: (time, dailyDay.facts))
let staleDay = Brief(
  runs: sampleRuns, now: time, window: .week, report: mockReport, feeling: .normal,
  includePulse: true,
  dayHeart: (activityDate, dailyDay.facts))
check(
  noShare?.text.contains("睡眠时段") == false && withShare?.text.contains("睡眠时段") == true
    && withShare?.text.contains("private") == false && staleDay?.text.contains("睡眠时段") == false,
  "current heart summaries require opt-in and omit timestamps, device and historical days")
let legacy = try JSONDecoder().decode(
  PulseSeries.self,
  from: Data(#"{"count":2,"average":140,"minBPM":138,"maxBPM":142,"plot":[138,142]}"#.utf8))
check(
  legacy.histogram == nil && zoneLimits.shares(legacy) == nil,
  "read existing records without inventing zone counts")
print("Passed \(count) checks.")
