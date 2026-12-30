import Foundation

enum ReviewWindow: String, CaseIterable, Identifiable, Sendable {
  case week = "近 7 天"
  case month = "近 28 天"
  case run = "单次跑步"
  var id: String { rawValue }
}

struct PulseComparison: Sendable {
  let current: Int
  let typical: Int?
  let count: Int
  init?(run: Run, runs: [Run]) {
    guard let rate = run.pulse, run.km > 0 else { return nil }
    let pace = Double(run.seconds) / run.km
    let earliest = day(-56, from: run.start)
    let readings = runs.compactMap { other -> Double? in
      guard let hr = other.pulse, other.start < run.start, other.start >= earliest,
        other.id != run.id, other.km > 0, abs(other.km / run.km - 1) <= 0.2,
        (other.averagePulseSource ?? other.source) == (run.averagePulseSource ?? run.source),
        abs(Double(other.seconds) / other.km - pace) <= pace * 0.05
      else { return nil }
      return Double(hr)
    }
    current = rate
    count = readings.count
    typical = count >= 3 ? middle(readings).map { Int($0.rounded()) } : nil
  }
  var summary: String {
    guard let typical else { return "此前 8 周有 \(count) 次同来源、相似距离和配速的心率记录，满 3 次再比较。" }
    let difference = current - typical
    let comparison =
      difference == 0 ? "持平" : (difference > 0 ? "高 " : "低 ") + "\(abs(difference)) 次/分"
    return "此前 8 周 \(count) 次相似跑步的平均心率中位数为 \(typical) 次/分，本次\(comparison)。"
  }
}

struct Brief: Equatable, Sendable {
  static let instructions =
    "你是中文跑步日志分析助手。只根据提供的统计摘要，用简体中文分两到三段、约180字解释跑量、节奏和恢复趋势。给出具体数字，说明信息缺口。不要补造数据或推断病因，不给出诊断、药物或强度处方，不做绝对恢复评分。有本地建议时不要改变计划，体感疲惫或不适时不得鼓励继续训练。不要使用 Markdown。"
  let text: String

  init?(
    runs: [Run], now: Date, window: ReviewWindow, run: Run? = nil, report: Analysis,
    feeling: Feeling, recovery: Recovery? = nil, includePulse: Bool = false,
    dayHeart: (date: Date, text: String)? = nil
  ) {
    guard report.canExplain, feeling != .sore else { return nil }
    func totals(_ rows: [Run]) -> String {
      let t = Totals(rows)
      guard t.count > 0 else { return "没有记录" }
      return
        "\(t.count) 次，\(Fmt.km(t.km)) km，合计 \(Fmt.duration(t.seconds))，平均配速 \(Fmt.pace(t.seconds,t.km))/km"
    }
    var lines = [String]()
    if window == .run {
      guard let r = run ?? runs.first else { return nil }
      let comparable = runs.filter {
        $0.start < r.start && $0.start >= day(-56, from: r.start) && abs($0.km - r.km) <= r.km * 0.2
      }
      lines = [
        "复盘这一跑，与此前 8 周距离相近的跑步比较，说明局限。", "本次：" + totals([r]), "此前距离相近（±20%）：" + totals(comparable),
      ]
    } else {
      let count = window == .week ? 7 : 28
      let start = day(1 - count, from: now)
      let before = day(1 - 2 * count, from: now)
      let current = runs.filter { $0.start >= start && $0.start <= now }
      let previous = runs.filter { $0.start >= before && $0.start < start }
      let metrics =
        (includePulse ? recovery : nil).flatMap {
          Calendar.current.isDate($0.date, inSameDayAs: now) ? $0.facts : nil
        }
        ?? ""
      let heart =
        dayHeart.flatMap {
          includePulse && Calendar.current.isDate($0.date, inSameDayAs: now) ? $0.text : nil
        } ?? ""
      guard !current.isEmpty || !previous.isEmpty || !metrics.isEmpty || !heart.isEmpty else {
        return nil
      }
      lines = [
        "分析近期跑量、平均配速变化和今日状态。", "近 \(count) 天：" + totals(current),
        "此前 \(count) 天：" + totals(previous),
      ]
      if count == 28 {
        let weeks = (0..<4).map { index -> String in
          let a = day(7 * index, from: start)
          let b = day(7 * (index + 1), from: start)
          return Fmt.km(Totals(current.filter { $0.start >= a && $0.start < b }).km)
        }
        lines.append("每周公里数（早到晚）：" + weeks.joined(separator: "、"))
      }
      lines.append(report.context)
      if includePulse {
        lines += ["体感：" + feeling.rawValue, "本地建议：" + report.headline + "。" + report.detail]
      } else {
        lines[0] = "只分析跑量与平均配速的变化。没有健康数据，不推断身体状态。"
      }
      if !heart.isEmpty { lines.append(heart) }
      if !metrics.isEmpty { lines.append("今日状态，按同一来源和指标单独比较：\n" + metrics) }
    }
    if includePulse {
      if window == .run, let r = run ?? runs.first {
        if let comparison = PulseComparison(run: r, runs: runs) {
          lines.append("本次平均运动心率 \(comparison.current) 次/分。" + comparison.summary)
        }
        if let sample = r.pulseSeries, sample.count >= 2 {
          lines.append("本次采样峰值 \(sample.maxBPM) 次/分")
          if let drift = sample.drift { lines.append(drift.description) }
          if let result = sample.postRun {
            lines.append(
              "跑后 1 分钟心率" + result.change(result.drop1) + "，2 分钟" + result.change(result.drop2)
                + "，单位次/分。")
          }
        }
      } else {
        let start = day(window == .week ? -6 : -27, from: now)
        let recorded = runs.filter { $0.start >= start && $0.start <= now && $0.pulse != nil }
        let groups = Dictionary(grouping: recorded) { $0.averagePulseSource ?? $0.source }
        for (i, source) in groups.keys.sorted().enumerated() {
          let rates = (groups[source] ?? []).compactMap(\.pulse).map { Double($0) }
          if let m = middle(rates) {
            lines.append("来源 \(i+1) 的 \(rates.count) 次跑步，单次平均运动心率的中位数 \(Int(m.rounded())) 次/分。")
          }
        }
        if let r = recorded.first, let comparison = PulseComparison(run: r, runs: runs),
          comparison.typical != nil
        {
          lines.append("最近有记录的一次平均心率 \(comparison.current) 次/分。" + comparison.summary)
        }
      }
    }
    self.text = lines.joined(separator: "\n")
  }
}

enum ModelError: LocalizedError, Equatable {
  case url, name, key, permission, missing, limit, busy, shape, invalid, network
  var errorDescription: String? {
    switch self {
    case .url: "填写 HTTPS 接口地址，不能包含账号、密码、查询参数或片段。"
    case .name: "请填写服务支持的模型 ID，或先获取模型列表。"
    case .key: "密钥格式有误，请检查空格或换行。"
    case .permission: "鉴权失败，请检查 API Key、额度或模型权限。"
    case .missing: "没有找到接口或模型。请检查地址中的版本路径及模型 ID。"
    case .limit: "请求过于频繁或额度不足，请稍后重试。"
    case .busy: "模型服务暂时不可用，请稍后重试。"
    case .shape: "未收到可用的文本，请检查接口是否兼容 Chat Completions。"
    case .invalid: "服务拒绝了参数，请检查模型名称和接口地址。"
    case .network: "连接失败，请检查网络、HTTPS 证书和地址。"
    }
  }
}

struct ModelConfig: Codable, Equatable, Sendable {
  var remote = false
  var address = ""
  var model = ""
  var key = ""
  static let openAI = "https://api.openai.com/v1"
  static let deepSeek = "https://api.deepseek.com/v1"
  var title: String { remote ? model : "Apple 端侧模型" }
  mutating func changeAddress(_ value: String) {
    if address != value {
      key = ""
      model = ""
      address = value
    }
  }
  func base() throws -> URL {
    var value = address.trimmingCharacters(in: .whitespacesAndNewlines)
    while value.hasSuffix("/") { value.removeLast() }
    let fullPath = value.hasSuffix("/chat/completions")
    if fullPath { value.removeLast("/chat/completions".count) }
    guard value.count <= 1800, !value.contains("\\"), !value.contains(where: { $0.isWhitespace }),
      var parts = URLComponents(string: value), parts.scheme?.lowercased() == "https",
      let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
      parts.query == nil, parts.fragment == nil,
      !parts.path.components(separatedBy: "/").contains("..")
    else { throw ModelError.url }
    if parts.path.isEmpty { parts.path = fullPath ? "/" : "/v1" }
    guard let url = parts.url else { throw ModelError.url }
    return url
  }
  func checked(needsName: Bool = true) throws -> ModelConfig {
    var result = self
    let url = try base()
    result.address =
      url.path == "/"
      ? url.appendingPathComponent("chat/completions").absoluteString : url.absoluteString
    result.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    if needsName
      && (result.model.isEmpty || result.model.count > 250
        || result.model.contains(where: { $0.isNewline }))
    {
      throw ModelError.name
    }
    result.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard result.key.utf8.count <= 4096, result.key.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw ModelError.key }
    return result
  }
}

struct ModelClient: Sendable {
  let config: ModelConfig
  let send: SendRequest
  private func perform(prompt: String?, testing: Bool = false) async throws -> Data {
    let c = try config.checked(needsName: prompt != nil)
    let path = prompt == nil ? "models" : "chat/completions"
    var request = URLRequest(url: try c.base().appendingPathComponent(path), timeoutInterval: 60)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    if !c.key.isEmpty { request.setValue("Bearer " + c.key, forHTTPHeaderField: "Authorization") }
    if let prompt {
      request.httpMethod = "POST"
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      let messages = [
        ["role": "system", "content": testing ? "只回复 OK。" : Brief.instructions],
        ["role": "user", "content": prompt],
      ]
      request.httpBody = try JSONSerialization.data(withJSONObject: [
        "model": c.model, "messages": messages, "stream": false,
      ])
    }
    try Task.checkCancellation()
    let res: WireResponse
    do { res = try await send(request, 2_000_000) } catch {
      try Task.checkCancellation()
      throw ModelError.network
    }
    try Task.checkCancellation()
    switch res.code {
    case 200...299: return res.data
    case 401, 402, 403: throw ModelError.permission
    case 404, 405: throw ModelError.missing
    case 429: throw ModelError.limit
    case 500...599: throw ModelError.busy
    default: throw ModelError.invalid
    }
  }
  func models() async throws -> [String] {
    struct Items: Decodable {
      struct Model: Decodable { let id: String }
      let data: [Model]
    }
    let data = try await perform(prompt: nil)
    guard let list = try? JSONDecoder().decode(Items.self, from: data) else {
      throw ModelError.shape
    }
    let ids = Set(
      list.data.map(\.id).filter {
        !$0.isEmpty && $0.count <= 250 && !$0.contains(where: { $0.isNewline })
      })
    guard !ids.isEmpty else { throw ModelError.shape }
    return Array(ids.sorted().prefix(1000))
  }
  func explain(_ prompt: String) async throws -> String {
    try await reply(prompt: prompt, testing: false)
  }
  private func reply(prompt: String, testing: Bool) async throws -> String {
    let data = try await perform(prompt: prompt, testing: testing)
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let choices = obj["choices"] as? [[String: Any]],
      let message = choices.first?["message"] as? [String: Any]
    else { throw ModelError.shape }
    let parts = message["content"] as? [[String: Any]]
    let body =
      (message["content"] as? String) ?? parts?.compactMap { $0["text"] as? String }.joined(
        separator: "\n") ?? ""
    let cleaned = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else { throw ModelError.shape }
    return String(cleaned.prefix(6000))
  }
  func test() async throws { _ = try await reply(prompt: "这是连接测试，只回复 OK。", testing: true) }
}
