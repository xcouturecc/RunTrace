import SwiftUI

private struct ModelPreview: Identifiable {
  let id = UUID()
  let brief: Brief
  let model: ModelConfig
}

struct InsightsView: View {
  @Environment(Store.self) var store
  @Environment(\.dismiss) var dismiss
  let run: Run?
  @State private var settings = false
  @State private var window = ReviewWindow.week
  @State private var shareMetrics = false
  @State private var consent: ModelPreview?
  @State private var analyzing = false
  @State private var response = ""
  @State private var issue: String?
  @State private var task: Task<Void, Never>?
  init(run: Run? = nil) { self.run = run }

  private var model: ModelConfig { store.coachModel }
  private var target: ReviewWindow { run == nil ? window : .run }
  private var recovery: Recovery? { store.demo ? .example(store.now) : store.recovery }
  private var brief: Brief? {
    let include = !model.remote || shareMetrics
    return Brief(
      runs: store.runs, now: store.now, window: target, run: run, report: store.analysis,
      feeling: store.feeling, recovery: include ? recovery : nil, includePulse: include,
      dayHeart: store.demo ? nil : store.heartFacts)
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if run == nil { RecoveryCard() }
          VStack(alignment: .leading, spacing: 13) {
            HStack {
              Label(run == nil ? "AI 分析" : "AI 单次复盘", systemImage: "sparkles").font(.headline)
              Spacer()
              Button {
                settings = true
              } label: {
                Label("模型设置", systemImage: "slider.horizontal.3").font(.footnote.bold())
              }
              .accessibilityIdentifier("modelSetup").disabled(analyzing)
            }
            if run == nil {
              Picker("分析范围", selection: $window) {
                Text("近 7 天").tag(ReviewWindow.week)
                Text("近 28 天").tag(ReviewWindow.month)
                Text("最近一跑").tag(ReviewWindow.run)
              }.pickerStyle(.segmented).disabled(analyzing)
            }
            Label(model.title, systemImage: model.remote ? "network" : "iphone").font(
              .subheadline.bold()
            ).lineLimit(2)
            if let reason = DeviceCoach.issue, !model.remote {
              Text(reason + " 可配置兼容 Chat Completions 的模型，或查看本地分析依据。").font(.footnote)
                .foregroundStyle(Color.sub)
            }
            if model.remote {
              Toggle(target == .run ? "附带心率、漂移与跑后恢复摘要" : "附带体感、今日指标及全天与运动心率摘要", isOn: $shareMetrics)
                .font(
                  .subheadline
                ).disabled(analyzing).accessibilityIdentifier("shareVitals")
              Text("仅在你逐次确认后发送。不会附带路线、标题、具体日期或逐条心率。自定义服务可能收费。").font(.caption).foregroundStyle(
                Color.sub)
            }
            if store.feeling == .sore {
              Text("记录了疼痛或不适，暂停 AI 建议。请先关注身体感受。").font(.subheadline)
            } else if let brief {
              if analyzing {
                HStack {
                  ProgressView()
                  Text("正在分析…")
                  Spacer()
                  Button("取消") { reset() }
                }
              } else if !model.remote && DeviceCoach.issue != nil {
                Button {
                  settings = true
                } label: {
                  Text("配置自定义模型").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
              } else {
                Button {
                  if model.remote {
                    consent = ModelPreview(brief: brief, model: model)
                  } else {
                    generate(brief)
                  }
                } label: {
                  Text(model.remote ? "预览并分析" : "在本机分析").frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
                  .accessibilityIdentifier("analyzeSummary")
              }
              if let issue { Text(issue).font(.footnote).foregroundStyle(Color.sub) }
              if !response.isEmpty {
                Divider()
                Text(response).font(.subheadline).lineSpacing(4).textSelection(.enabled)
                Text("模型生成，仅供参考。").font(.caption).foregroundStyle(Color.sub)
              }
              DisclosureGroup("查看分析依据") {
                Text(brief.text).font(.footnote).lineSpacing(3).frame(
                  maxWidth: .infinity, alignment: .leading
                ).padding(.top, 6)
              }
              .font(.subheadline).foregroundStyle(Color.sub)
            } else {
              Text("所选范围暂无记录。导入一次跑步即可复盘，也可以先读取今日状态。").font(.subheadline).foregroundStyle(Color.sub)
            }
          }.panel(17)
          Text("所有比较以已读取的数据为准，设备差异和缺失记录都会影响结果。AI 可能出错，不用于诊断或判断能否安全训练。").font(.caption)
            .foregroundStyle(Color.sub)
        }.padding(17).frame(maxWidth: 600)
      }.background(Color.paper)
        .navigationTitle(run == nil ? "状态与分析" : "跑步复盘").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        .sheet(isPresented: $settings) { ModelSettings() }
        .sheet(item: $consent) { preview in
          let snapshot = preview.brief
          let changed = preview.model != model || snapshot != brief
          NavigationStack {
            Form {
              Section("发送至") {
                Text(preview.model.address).font(.footnote).textSelection(.enabled)
                Text(preview.model.model)
              }
              Section(store.demo ? "示例摘要" : "本次要发送的摘要") {
                Text(snapshot.text).font(.subheadline).lineSpacing(4)
                  .accessibilityIdentifier("outgoingSummary")
              }
              Section {
                Text("下方操作会将以上信息和固定分析指令发送至所选第三方服务，数据处理遵循服务方政策。").font(.footnote)
                Button("确认发送并分析") {
                  guard !changed else {
                    consent = nil
                    return
                  }
                  consent = nil
                  generate(snapshot)
                }.disabled(changed)
              }
            }.navigationTitle("确认发送内容").navigationBarTitleDisplayMode(.inline)
              .toolbar { Button("取消") { consent = nil } }
          }
        }
        .onAppear { if store.previewSettings { settings = true } }
        .onChange(of: model) {
          shareMetrics = false
          reset()
        }
        .onChange(of: brief) { reset() }
        .onChange(of: store.demo) {
          shareMetrics = false
          reset()
        }
        .onDisappear { reset() }
    }
  }
  func reset() {
    task?.cancel()
    analyzing = false
    issue = nil
    response = ""
    consent = nil
  }
  func generate(_ snapshot: Brief) {
    reset()
    let selected = model
    analyzing = true
    task = Task {
      defer { if !Task.isCancelled { analyzing = false } }
      do {
        let text: String
        if selected.remote {
          guard !store.tempMode else { throw ModelError.network }
          text = try await ModelClient(config: selected, send: SyncJob.send).explain(snapshot.text)
        } else {
          text = try await DeviceCoach.explain(snapshot.text)
        }
        try Task.checkCancellation()
        if snapshot == brief && model == selected { response = text }
      } catch {
        if !Task.isCancelled {
          issue = (error as? ModelError)?.localizedDescription ?? "模型暂时无法完成分析，可更换模型或稍后再试。"
        }
      }
    }
  }
}
