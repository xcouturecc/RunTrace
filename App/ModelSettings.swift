import SwiftUI

struct ModelSettings: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var draft = ModelConfig()
  @State private var initialized = false
  @State private var options = [String]()
  @State private var status = ""
  @State private var testing = false
  @State private var remove = false
  @State private var task: Task<Void, Never>?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("分析模型", selection: $draft.remote) {
            Text("Apple 端侧").tag(false)
            Text("自定义 API").tag(true)
          }.pickerStyle(.segmented)
        } footer: {
          Text(draft.remote ? "支持兼容 OpenAI Chat Completions 的服务和自建网关。" : "在本机处理，无需填写密钥。")
        }
        if draft.remote {
          Section {
            HStack {
              Button("DeepSeek") { address(ModelConfig.deepSeek) }.buttonStyle(.bordered)
              Button("OpenAI") { address(ModelConfig.openAI) }.buttonStyle(.bordered)
              Button("自定义") { address("") }.buttonStyle(.bordered)
            }.font(.caption.bold())
            TextField(
              "https://服务地址/v1", text: Binding(get: { draft.address }, set: address),
              axis: .vertical
            )
            .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
            .accessibilityIdentifier("modelURL")
            SecureField("API Key（按需填写）", text: $draft.key).privacySensitive()
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled().accessibilityIdentifier("modelKey")
          } header: {
            Text("服务地址与密钥")
          } footer: {
            Text("请只使用你信任的 HTTPS 服务。更换地址会清除输入框中的密钥和模型。保存后配置仅存入本机钥匙串。")
          }
          Section {
            TextField("模型 ID", text: $draft.model).textInputAutocapitalization(.never)
              .autocorrectionDisabled().accessibilityIdentifier("modelID")
            Button("获取模型列表") { perform(list: true) }.disabled(draft.address.isEmpty)
            if !options.isEmpty {
              Picker("选择模型", selection: $draft.model) {
                if !options.contains(draft.model) {
                  Text(draft.model.isEmpty ? "请选择" : draft.model).tag(draft.model)
                }
                ForEach(options, id: \.self) { entry in Text(entry).tag(entry) }
              }.pickerStyle(.navigationLink)
            }
            Button("测试连接") { perform(list: false) }.disabled((try? draft.checked()) == nil)
          } header: {
            Text("模型")
          } footer: {
            Text("服务不提供模型列表时可手填 ID。测试只发送一条固定消息，不含跑步数据，服务方可能计费。")
          }
        } else {
          Section {
            Label(
              DeviceCoach.issue ?? "Apple 端侧模型已就绪",
              systemImage: DeviceCoach.issue == nil ? "checkmark.circle.fill" : "info.circle")
            if DeviceCoach.issue != nil {
              Button("使用自定义 API") { draft.remote = true }
            }
          }
        }
        if testing { ProgressView("正在连接模型服务…") }
        if !status.isEmpty { Section { Text(status).font(.footnote) } }
        if !store.coachModel.address.isEmpty {
          Section { Button("移除自定义模型和密钥", role: .destructive) { remove = true } }
        }
      }.disabled(testing)
        .navigationTitle("模型设置").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("取消") {
              task?.cancel()
              dismiss()
            }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("保存") { save(draft) }.disabled(
              testing || (draft.remote && (try? draft.checked()) == nil))
          }
        }
        .confirmationDialog("将清除本机的模型配置并切回端侧模型。", isPresented: $remove, titleVisibility: .visible) {
          Button("确认移除", role: .destructive) { save(ModelConfig()) }
        }
        .onAppear {
          guard !initialized else { return }
          initialized = true
          draft = store.coachModel
          if store.tempMode && store.previewSettings {
            draft.remote = true
            draft.changeAddress(ModelConfig.deepSeek)
          }
        }
        .onChange(of: draft) { status = "" }
        .onDisappear { task?.cancel() }
    }
  }
  private func address(_ value: String) {
    draft.changeAddress(value)
    options = []
  }
  private func save(_ value: ModelConfig) {
    do {
      try store.setModel(value)
      dismiss()
    } catch { status = error.localizedDescription }
  }
  private func perform(list: Bool) {
    guard !testing else { return }
    testing = true
    status = ""
    task = Task {
      defer { testing = false }
      do {
        guard !store.tempMode else { throw ModelError.network }
        let client = ModelClient(config: draft, send: SyncJob.send)
        if list {
          options = try await client.models()
          status = "找到 \(options.count) 个模型，请选择支持文本对话的模型。"
        } else {
          try await client.test()
          status = "连接成功，模型已返回文本。"
        }
      } catch {
        if !Task.isCancelled {
          status = error.localizedDescription + (list ? " 可直接手动填写模型 ID。" : "")
        }
      }
    }
  }
}
