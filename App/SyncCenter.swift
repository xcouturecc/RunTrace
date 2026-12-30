import SwiftUI
import UniformTypeIdentifiers

extension Feed {
  var symbol: String {
    switch self {
    case .garminCN, .garminGlobal: "applewatch"
    case .corosCN, .corosUS: "mountain.2.fill"
    case .intervals: "waveform.path.ecg"
    case .health: "heart.fill"
    case .page: "point.topleft.down.to.point.bottomright.curvepath.fill"
    }
  }
  var subtitle: String {
    switch self {
    case .garminCN: "国内账号 · 跑步与 GPS 轨迹"
    case .garminGlobal: "国际账号 · 跑步与 GPS 轨迹"
    case .corosCN: "中国区 · 跑步与 FIT 轨迹"
    case .corosUS: "美国区 · 跑步与 FIT 轨迹"
    case .intervals: "跑步摘要 · 可读写"
    case .health: "锻炼与路线 · 可写入摘要"
    case .page: "订阅 GitHub 仓库或活动文件"
    }
  }
  var tint: Color {
    switch self {
    case .garminCN: Color(rgb: 0x1677BC)
    case .garminGlobal: Color.leaf
    case .corosCN, .corosUS: Color.tone(0xD44426, 0xFF906E)
    case .intervals: Color.tone(0x246EC7, 0x82BDFF)
    case .health: Color(rgb: 0xE74561)
    case .page: Color(rgb: 0x9270D8)
    }
  }
}

struct FeedMark: View {
  let source: Feed
  var body: some View {
    Image(systemName: source.symbol).font(.system(size: 21, weight: .semibold))
      .foregroundStyle(source.tint).frame(width: 44, height: 44)
      .background(source.tint.opacity(0.11), in: .rect(cornerRadius: 14))
      .accessibilityHidden(true)
  }
}

struct ImportPanel: View {
  @Environment(Store.self) var store
  @Environment(\.dismiss) var dismiss
  @State private var filePicker = false
  @State private var confirm = false
  @State private var selected: Feed?
  @State private var exchange = false
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Picker("同步方式", selection: $exchange) {
            Text("连接来源").tag(false)
            Text("跨平台同步").tag(true)
          }.pickerStyle(.segmented)
          if exchange {
            TransferPanel { selected = $0 }
          } else {
            HStack(spacing: 14) {
              ZStack {
                Circle().fill(Color.pale)
                if store.busy {
                  ProgressView().tint(Color.leaf)
                } else {
                  Image(
                    systemName: store.hasSyncIssue
                      ? "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90"
                      : "arrow.triangle.2.circlepath"
                  )
                  .font(.title2.bold()).foregroundStyle(Color.leaf)
                }
              }.frame(width: 50, height: 50)
              VStack(alignment: .leading, spacing: 4) {
                Text(statusTitle).font(.headline)
                Text(statusDetail).font(.caption).foregroundStyle(Color.sub).fixedSize(
                  horizontal: false, vertical: true)
              }
              Spacer(minLength: 0)
              if !store.linked.isEmpty && !store.busy {
                Button("同步") { Task { await store.refresh() } }.buttonStyle(.glassProminent)
                  .foregroundStyle(Color.onLeaf)
              }
            }.panel(16)
            if let msg = store.message { Text(msg).font(.footnote).foregroundStyle(Color.sub) }
            VStack(spacing: 0) {
              ForEach(Feed.allCases) { source in
                let state = store.connection(source)
                Button {
                  selected = source
                } label: {
                  HStack(spacing: 12) {
                    FeedMark(source: source)
                    VStack(alignment: .leading, spacing: 4) {
                      Text(source.name).font(.subheadline.bold()).foregroundStyle(Color.ink)
                      Text(description(source, state)).font(.caption).foregroundStyle(Color.sub)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if state == nil {
                      Text("连接").font(.caption.bold()).foregroundStyle(Color.leaf)
                        .padding(.horizontal, 12).padding(.vertical, 7).background(
                          Color.pale, in: .capsule)
                    } else {
                      Image(
                        systemName: state?.issue == nil
                          ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
                      )
                      .foregroundStyle(state?.issue == nil ? Color.leaf : .orange)
                      Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(
                        Color.sub)
                    }
                  }.padding(.vertical, 10).contentShape(.rect)
                }.buttonStyle(SpringButton()).accessibilityIdentifier("connect-" + source.id)
                if source != .page { Divider().padding(.leading, 55) }
              }
            }.padding(.horizontal, 16).panel(0)
            VStack(spacing: 0) {
              Button {
                filePicker = true
              } label: {
                HStack {
                  Label("导入文件", systemImage: "folder.fill")
                  Spacer()
                  Text("FIT · GPX · TCX · JSON").font(.caption).foregroundStyle(Color.sub)
                }.padding(.vertical, 16)
              }
              Divider()
              Button {
                store.toggleDemo()
              } label: {
                HStack {
                  Label(
                    store.demo ? "切换到我的记录" : "查看示例数据",
                    systemImage: store.demo ? "person.crop.circle" : "play.circle")
                  Spacer()
                  Image(systemName: "chevron.right").font(.caption)
                }.padding(.vertical, 16)
              }.accessibilityLabel(store.demo ? "切换到我的记录" : "查看示例数据")
            }.font(.subheadline.weight(.medium)).padding(.horizontal, 17).panel(0)
            Text("默认只读。断开后移除本机凭据和相关转同步规则，保留已同步的跑步。")
              .font(.footnote).foregroundStyle(Color.sub)
            if !store.personal.runs.isEmpty || !store.linked.isEmpty {
              Button("清空个人记录并断开所有连接", role: .destructive) { confirm = true }.font(.footnote)
            }
          }
        }.padding(17).frame(maxWidth: 600)
      }.background(Color.paper)
        .disabled(store.busy || store.locked)
        .onAppear { if store.previewExchange { exchange = true } }
        .navigationTitle("同步中心").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() }.disabled(store.busy) }
        .interactiveDismissDisabled(store.busy)
        .sheet(item: $selected) { FeedSetup(source: $0) }
        .confirmationDialog("清空后无法恢复，原平台数据不受影响。", isPresented: $confirm, titleVisibility: .visible)
      {
        Button("清空并断开", role: .destructive) { store.clear() }
      }
        .fileImporter(
          isPresented: $filePicker, allowedContentTypes: [.data], allowsMultipleSelection: true
        ) { result in
          switch result {
          case .success(let urls): Task { await store.ingest { try await Sources.files(urls) } }
          case .failure(let err): store.message = err.localizedDescription
          }
        }
    }
  }
  var statusTitle: String {
    if let route = store.forwarding { return route.name }
    if let f = store.syncing { return "正在同步" + f.name }
    if store.busy { return "正在导入文件" }
    if store.linked.isEmpty { return "连接你的跑步记录" }
    return "已连接 \(store.linked.count) 个来源"
  }
  var statusDetail: String {
    if let t = store.latestRefresh {
      return "最近同步 " + Fmt.date(t) + " · 共 \(store.personal.runs.count) 次跑步"
    }
    return "打开 App 时检查更新，跨平台写入需单独开启。"
  }
  func description(_ f: Feed, _ c: Connection?) -> String {
    guard let c else { return f.subtitle }
    if let issue = c.issue { return issue }
    if !c.pending.isEmpty { return "还有 \(c.pending.count) 条轨迹待补齐" }
    return (c.automatic ? "自动" : "手动") + " · " + (c.checked.map { Fmt.date($0) } ?? "等待同步")
  }
}

struct FeedSetup: View {
  @Environment(Store.self) var store
  @Environment(\.dismiss) var dismiss
  let source: Feed
  @State private var value = ""
  @State private var account = ""
  @State private var range = 30
  @State private var editing = false
  @State private var confirm = false
  @State private var note: String?
  var state: Connection? { store.connection(source) }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack(spacing: 14) {
            FeedMark(source: source)
            VStack(alignment: .leading, spacing: 5) {
              Text(source.name).font(.headline)
              Text(source.subtitle).font(.caption).foregroundStyle(Color.sub)
            }
          }.padding(.vertical, 6)
        }
        if let state, !editing {
          Section {
            if let checked = state.checked { LabeledContent("上次成功", value: Fmt.date(checked)) }
            LabeledContent("上次变更", value: "新增 \(state.added) 次 · 更新 \(state.updated) 次")
            if state.skipped > 0 { Text("有 \(state.skipped) 项未能完整读取。") }
            if let issue = state.issue { Text(issue).foregroundStyle(.orange) }
            if !state.pending.isEmpty {
              Text("待补齐 \(state.pending.count) 条轨迹。每次前台同步最多下载 12 条，失败的轨迹可手动重试。")
            }
            Toggle(
              "自动同步", isOn: Binding(get: { state.automatic }, set: { store.automatic(source, $0) }))
            Button(state.issue == nil ? "立即同步" : "重试") { sync() }
            Button("重新检查全部历史") { sync(history: true) }
          } header: {
            Text("同步状态")
          } footer: {
            Text("打开 App 时检查更新。iOS 允许后台刷新且设备已解锁时，也会尝试同步。")
          }
          Section {
            if source != .health {
              Button(source.coros ? "重新登录高驰" : (source == .page ? "更换订阅地址" : "更换个人密钥")) {
                editing = true
                note = nil
              }
            }
            Button("断开连接", role: .destructive) { confirm = true }
          }
        } else {
          if source.garmin {
            Section {
              Link(
                "打开 Garmin Connect 创建个人密钥",
                destination: URL(
                  string: source == .garminCN
                    ? "https://connect.garmin.cn/app/settings/personalApiToken"
                    : "https://connect.garmin.com/app/settings/personalApiToken")!)
              SecureField("粘贴个人 API 密钥", text: $value)
                .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
              Picker("同步范围", selection: $range) {
                Text("最近 30 天").tag(30)
                Text("最近 90 天").tag(90)
                Text("全部历史").tag(0)
              }
            } header: {
              Text("个人 API")
            } footer: {
              Text("使用自己的密钥。只向所选地区的佳明接口发送，验证成功后存入本机钥匙串。不要填写账号密码。")
            }
          } else if source.coros || source == .intervals {
            Section {
              if source.coros {
                TextField("高驰训练中心账号", text: $account)
                  .textContentType(.username).textInputAutocapitalization(.never)
                  .autocorrectionDisabled().privacySensitive()
                SecureField("高驰密码", text: $value).textContentType(.password).privacySensitive()
              } else {
                Link(
                  "打开 Intervals.icu 设置", destination: URL(string: "https://intervals.icu/settings")!
                )
                SecureField("个人 API Key", text: $value).textInputAutocapitalization(.never)
                  .autocorrectionDisabled().privacySensitive()
              }
              Picker("同步范围", selection: $range) {
                Text("最近 30 天").tag(30)
                Text("最近 90 天").tag(90)
                Text("全部历史").tag(0)
              }
            } header: {
              Text(source.coros ? "训练中心 · 非官方接入" : "个人 API")
            } footer: {
              Text(
                source.coros
                  ? "仅向所选地区的高驰训练中心登录。本机钥匙串只保存会话，过期后需重新登录。若需额外验证，可先导出 FIT 文件再导入。"
                  : "从设置的开发者选项复制个人密钥。本机钥匙串保存密钥，默认只读取跑步摘要。")
            }
          } else if source == .page {
            Section {
              TextField("https://github.com/用户名/仓库名", text: $value, axis: .vertical)
                .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                .privacySensitive()
            } header: {
              Text("订阅地址")
            } footer: {
              Text("填写自己已公开的 GitHub 仓库，或可直读的 HTTPS activities.json 地址。请勿为同步而公开私人轨迹。")
            }
          } else {
            Section { Text("请允许读取锻炼、步行和跑步距离、运动心率和体能训练路线。默认只读。没有跑步或未授权读取时可能显示为空，跨平台写入需另行授权。") }
          }
          Section {
            Button("连接并同步") { sync(connect: true) }
              .disabled(
                (source != .health && value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                  || (source.coros
                    && account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
              )
          }
        }
        if let note { Section { Text(note).foregroundStyle(Color.sub) } }
      }.disabled(store.busy)
        .safeAreaInset(edge: .bottom) {
          if store.busy {
            HStack {
              ProgressView()
              Text("正在同步跑步记录…")
            }.padding().glassEffect().padding()
          }
        }
        .navigationTitle(source.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() }.disabled(store.busy) }
        .interactiveDismissDisabled(store.busy)
        .confirmationDialog("断开后保留已同步的记录。", isPresented: $confirm, titleVisibility: .visible) {
          Button("断开连接", role: .destructive) {
            store.unlink(source)
            dismiss()
          }
        }
    }
  }
  func sync(connect: Bool = false, history: Bool = false) {
    note = nil
    Task {
      let ok = await store.refresh(
        source, connecting: connect ? value : nil, range: history ? 0 : (connect ? range : nil),
        account: account.trimmingCharacters(in: .whitespacesAndNewlines))
      if source.coros { value = "" }
      note = store.message
      if ok {
        value = ""
        editing = false
      }
    }
  }
}
