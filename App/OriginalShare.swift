import SwiftUI

extension Store {
  func originals(_ run: Run) -> [Feed] {
    guard !demo, !locked, !tempMode else { return [] }
    return linked.filter { source in
      (source.garmin || source.coros)
        && run.identities.contains(where: { $0.hasPrefix(source.name + ":") })
    }
  }

  func uploadOriginal(id: UUID, from source: Feed, access: String, athlete: Int64) async -> String {
    guard !busy, let run = personal.runs.first(where: { $0.id == id }),
      originals(run).contains(source),
      let key = run.identities.first(where: { $0.hasPrefix(source.name + ":") })
    else { return "来源连接已变更，请重新打开记录。" }
    busy = true
    defer { busy = false }
    let client = StravaUpload(access: access, send: SyncJob.send)
    func remember(_ receipt: UploadReceipt) throws {
      var p = personal
      guard let index = p.runs.firstIndex(where: { $0.id == id }) else { throw SyncIssue.badData }
      p.runs[index].stravaUpload = receipt
      if !save(p) { throw SyncIssue.unavailable }
    }
    do {
      guard try await client.athlete() == athlete else { throw SyncIssue.differentOwner }
      var receipt: UploadReceipt
      if let prior = run.stravaUpload, !prior.failed {
        guard prior.athlete == athlete else { throw SyncIssue.differentOwner }
        receipt = prior
      } else {
        let value = try Vault.access(source)
        let external = String(key.dropFirst(source.name.count + 1))
        let bytes: Data
        if source.garmin {
          bytes = try await GarminFeed(feed: source, key: value, send: SyncJob.send).original(
            external)
        } else {
          bytes = try await CorosFeed(feed: source, send: SyncJob.send).original(
            external, value: value)
        }
        receipt = try await client.upload(bytes, for: run, athlete: athlete)
        try remember(receipt)
      }
      for _ in 0..<6 {
        if receipt.failed || receipt.activity != nil { break }
        try await Task.sleep(for: .seconds(2))
        receipt = try await client.status(receipt)
        if receipt.activity != nil || receipt.failed { try remember(receipt) }
      }
      if receipt.failed { return "Strava 处理失败，请核对活动是否重复、文件是否完整。" }
      return receipt.activity == nil ? "Strava 已接收，仍在处理。稍后可查询进度。" : "已发送至 Strava。"
    } catch SyncIssue.invalidArchive {
      return "无法确认原始 FIT 与这次跑步一致，已停止发送。"
    } catch {
      return ((error as? SyncIssue)?.localizedDescription ?? "传输未确认。") + " 重试前请先在 Strava 核对记录。"
    }
  }
}

struct OriginalShare: View {
  @Environment(Store.self) var store
  @Environment(\.dismiss) var dismiss
  let run: Run
  @State private var source: Feed
  @State private var token = ""
  @State private var account: Int64?
  @State private var looking = false
  @State private var note: String?
  @State private var confirm = false
  init(run: Run, source: Feed) {
    self.run = run
    _source = State(initialValue: source)
  }
  var previous: UploadReceipt? {
    store.personal.runs.first(where: { $0.id == run.id })?.stravaUpload
  }
  var waiting: Bool { previous?.failed == false && previous?.activity == nil }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(Fmt.date(run.start, "yyyy年M月d日 HH:mm") + " · " + Fmt.km(run.km) + " km")
          Picker("原始 FIT", selection: $source) {
            ForEach(store.originals(run)) { item in Text(item.name).tag(item) }
          }.disabled(waiting || previous?.activity != nil)
        }
        if let activity = previous?.activity {
          Section {
            Link(
              "在 Strava 查看活动",
              destination: URL(string: "https://www.strava.com/activities/\(activity)")!)
          }
        } else {
          Section {
            SecureField("个人 Access Token", text: $token).textInputAutocapitalization(.never)
              .autocorrectionDisabled().privacySensitive()
              .onChange(of: token) {
                account = nil
                note = nil
              }
            Link(
              "查看 Strava 授权说明",
              destination: URL(string: "https://developers.strava.com/docs/authentication/")!)
          } header: {
            Text("Strava · 个人开发者")
          } footer: {
            Text("使用自己授权的短期访问令牌，需 read 和 activity:write 权限。令牌仅用于本次操作，关闭后不保存。")
          }
          Section {
            if let account {
              LabeledContent("Strava 账号", value: String(account))
              Button(waiting ? "查询上传结果" : "发送原始 FIT") {
                if waiting { send(account) } else { confirm = true }
              }
            } else {
              Button("核对 Strava 账号") { identify() }.disabled(token.isEmpty)
            }
          } footer: {
            Text("完整文件可能包含 GPS、心率、设备和其他传感器数据。可见范围取决于你的 Strava 设置，请先检查。")
          }
        }
        if store.busy || looking { ProgressView("正在处理…") }
        if let note { Text(note) }
      }.disabled(store.busy || looking)
        .navigationTitle("发送至 Strava").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() }.disabled(store.busy || looking) }
        .interactiveDismissDisabled(store.busy || looking)
        .confirmationDialog(
          "将\(source.name)的原始文件发送给 Strava 账号 \(String(account ?? 0))？可能包含精确轨迹和健康数据。",
          isPresented: $confirm, titleVisibility: .visible
        ) {
          Button("确认发送") { if let account { send(account) } }
        }
    }
  }
  func identify() {
    looking = true
    note = nil
    Task {
      defer { looking = false }
      do { account = try await StravaUpload(access: token, send: SyncJob.send).athlete() } catch {
        note = "无法确认 Strava 账号，请检查网络和令牌的有效期与权限。"
      }
    }
  }
  func send(_ athlete: Int64) {
    Task {
      note = await store.uploadOriginal(id: run.id, from: source, access: token, athlete: athlete)
    }
  }
}
