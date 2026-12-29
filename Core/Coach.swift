import Foundation

enum Feeling: String, Codable, CaseIterable {
  case normal = "正常"
  case tired = "疲惫"
  case sore = "疼痛或不适"
}

struct Analysis {
  let recent: Totals
  let previous: Totals
  let headline: String
  let detail: String
  let steps: [String]
  let minutes: Int
  let context: String
  let evidence: String
  let canExplain: Bool
  let estimatedDistance: Double?
  var summary: String { ([headline, detail] + steps).joined(separator: "\n") }
  var delta: String {
    let diff = recent.km - previous.km
    if previous.count == 0 { return "前 7 天无记录" }
    if abs(diff) < 0.05 { return "与前 7 天持平" }
    return "较前 7 天" + (diff > 0 ? "多 " : "少 ") + Fmt.km(abs(diff)) + " km"
  }
  init(runs: [Run], feeling: Feeling, available: Int, now: Date = .now) {
    let current = runs.filter { $0.start <= now && $0.start >= day(-6, from: now) }
    let recent = Totals(current)
    let previous = Totals(
      runs.filter { $0.start >= day(-13, from: now) && $0.start < day(-6, from: now) })
    self.recent = recent
    self.previous = previous
    let history = runs.filter { $0.start >= day(-55, from: now) && $0.start <= now }.sorted {
      $0.start > $1.start
    }
    let last = history.first
    let days = last.map {
      Calendar.current.dateComponents([.day], from: day(from: $0.start), to: day(from: now)).day
        ?? 0
    }
    let distances = history.map(\.km).sorted()
    let long =
      last.map { history.count >= 5 && $0.km > distances[distances.count / 2] * 1.4 } ?? false
    let increased = previous.count >= 2 && recent.km > previous.km * 1.25
    let recentText = "近 7 天跑了 \(recent.count) 次，共 \(Fmt.km(recent.km)) km。"
    let previousText = previous.count > 0 ? "前 7 天为 \(Fmt.km(previous.km)) km。" : "前 7 天没有记录。"
    evidence = recentText + previousText
    context = days.map { $0 == 0 ? "今天已跑步" : "距上次跑步 \($0) 天" } ?? "近 8 周无记录"
    canExplain = feeling != .sore && history.count >= 2
    estimatedDistance = nilIfInsufficient(history, minutes: available)
    minutes = min(45, max(15, available))
    if feeling == .sore {
      headline = "先暂停跑步"
      detail = "你记录了疼痛或不适。今天不安排跑步，先关注身体感受。"
      steps = ["暂停引起不适的运动。", "如果疼痛持续、加重或影响正常活动，请及时就医。"]
    } else if feeling == .tired || days == 0 || days == 1 || increased {
      headline = days == 0 ? "今天已完成" : "休息一天"
      detail =
        feeling == .tired
        ? "今天感觉疲惫，先把跑步计划放一放。" : increased ? "近 7 天跑量比前 7 天增加超过四分之一，今天留给恢复。" : "刚完成了一次跑步，今天不追加跑量。"
      steps = ["休息，按日常节奏活动。", "明天再记录一次体感，重新评估下一次训练。"]
    } else if history.isEmpty || (days ?? 99) >= 14 || history.count < 3 {
      headline = "先熟悉节奏"
      detail = "近期跑步样本较少。可以从舒适的步行开始，按体感决定是否继续。"
      steps = ["先轻松走 5 分钟。", "感觉舒适时再走 5 分钟，随时可以停下。"]
    } else {
      headline = "轻松跑 \(minutes) 分钟"
      detail =
        long ? "上次距离明显长于平时，今天放慢节奏，全程保持能交谈的强度。" : "上次跑了 \(Fmt.km(last!.km)) km。今天重在轻松，全程保持能说完整句子的节奏。"
      steps = ["快走 5 分钟，让身体慢慢热起来。", "轻松跑 \(minutes-10) 分钟，呼吸吃力就改走。", "慢走 5 分钟，逐渐放松。"]
    }
  }
}

// Local, distance-weighted k-nearest-neighbour regression. Only estimates historical
// distance for a comparable duration. It does not prescribe a pace or assess medical fitness.
private func nilIfInsufficient(_ runs: [Run], minutes: Int) -> Double? {
  let target = Double(minutes * 60)
  let candidates = runs.filter {
    $0.seconds >= 300 && abs(Double($0.seconds) - target) <= target * 0.65
  }
  .sorted { abs(Double($0.seconds) - target) < abs(Double($1.seconds) - target) }.prefix(5)
  guard candidates.count >= 3 else { return nil }
  var sum = 0.0
  var weights = 0.0
  for item in candidates {
    let duration = Double(item.seconds)
    let w = 1 / (60 + abs(duration - target))
    sum += w * item.km * target / duration
    weights += w
  }
  return sum / weights
}
