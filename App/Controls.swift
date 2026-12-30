import SwiftUI
import UniformTypeIdentifiers

struct Settings: View {
  @Environment(Store.self) var store
  @Environment(\.dismiss) var dismiss
  @State private var order = [Module]()
  var body: some View {
    NavigationStack {
      List {
        Section {
          Stepper(
            "每 7 天 \(store.profile.goal) km",
            value: Binding(get: { store.profile.goal }, set: { n in store.change { $0.goal = n } }),
            in: 1...300)
          Toggle(
            "详情页显示轨迹",
            isOn: Binding(
              get: { store.profile.routes },
              set: { enabled in
                withAnimation(.snappy) { store.change { $0.routes = enabled } }
              }))
        } header: {
          Text(store.demo ? "示例设置" : "个人设置")
        }
        Section {
          ForEach(order) { item in Label(item.rawValue, systemImage: item.icon) }
            .onMove { from, to in
              order.move(fromOffsets: from, toOffset: to)
              store.change { $0.order = order }
            }
        } header: {
          Text("拖动右侧手柄调整首页顺序")
        }
        Button("恢复默认顺序") {
          withAnimation {
            order = Module.allCases
            store.change { $0.order = order }
          }
        }
      }.environment(\.editMode, .constant(.active)).navigationTitle("自定义首页")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
        .onAppear { order = store.profile.order }
    }.presentationDetents([.medium, .large])
  }
}

struct Coach: View {
  @Environment(Store.self) var store
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var metrics = false
  @State private var heart = false
  @State private var copiedAt: Date?
  private var copied: Bool { copiedAt != nil }
  var body: some View {
    let report = store.analysis
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 15) {
          HStack {
            Text("跑步教练").font(.largeTitle.bold())
            Spacer()
            if store.demo {
              Text("示例数据").font(.caption.bold()).foregroundStyle(Color.leaf).padding(8).background(
                Color.pale, in: .capsule)
            }
          }.padding(.top, 8)
          Button {
            metrics = true
          } label: {
            HStack(spacing: 10) {
              Image(systemName: "waveform.path.ecg").font(.title2)
              VStack(alignment: .leading, spacing: 3) {
                Text("今日状态 · AI 分析").font(.headline)
                Text("睡眠、HRV、静息心率与跑量").font(.caption)
              }
              Spacer()
              Image(systemName: "chevron.right").font(.footnote.bold())
            }.padding(.horizontal, 16).padding(.vertical, 12).foregroundStyle(Color.leaf)
              .background(Color.pale, in: .rect(cornerRadius: 20))
          }.buttonStyle(SpringButton()).accessibilityIdentifier("insights")
          Button {
            heart = true
          } label: {
            HStack(spacing: 10) {
              Image(systemName: "heart.fill").font(.title3).foregroundStyle(
                Color.tone(0xBC3E50, 0xFF8999))
              Text("全天心率 · 睡眠 · 心率带").font(.subheadline.bold())
              Spacer()
              Image(systemName: "chevron.right").font(.footnote.bold())
            }.padding(.horizontal, 16).padding(.vertical, 14).foregroundStyle(Color.ink)
              .background(Color.tone(0xFBE9EB, 0x3B2129), in: .rect(cornerRadius: 18))
          }.buttonStyle(SpringButton()).accessibilityIdentifier("heartCenter")
          VStack(alignment: .leading, spacing: 13) {
            HStack {
              Text("今天感觉怎么样？").font(.headline)
              Spacer()
              if store.profile.checkIn.map({ !Calendar.current.isDate($0, inSameDayAs: store.now) })
                ?? true
              {
                Text("默认正常").font(.caption).foregroundStyle(Color.sub)
              }
            }
            Picker("今日体感", selection: Binding(get: { store.feeling }, set: { f in store.check(f) }))
            {
              ForEach(Feeling.allCases, id: \.self) { f in Text(f.rawValue).tag(f) }
            }.pickerStyle(.segmented)
            if store.feeling == .normal && report.headline.hasPrefix("轻松跑") {
              Stepper(
                "可用时间  \(store.profile.minutes) 分钟",
                value: Binding(
                  get: { store.profile.minutes }, set: { n in store.change { $0.minutes = n } }),
                in: 15...45, step: 5
              )
              .font(.subheadline.bold())
            }
          }.panel(16)
          VStack(alignment: .leading, spacing: 13) {
            HStack {
              Label("今日建议", systemImage: "sparkles").font(.subheadline.bold()).foregroundStyle(
                Color(rgb: 0x9CE9C9))
              Spacer()
              Text("本地规则").font(.caption).foregroundStyle(.white.opacity(0.78))
            }
            Text(report.headline).font(.title.bold()).contentTransition(.numericText())
            Text(report.detail).font(.subheadline).lineSpacing(3).foregroundStyle(
              .white.opacity(0.9))
            Divider().overlay(.white.opacity(0.25))
            ForEach(report.steps.indices, id: \.self) { i in
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(format: "%02d", i + 1)).font(
                  .system(.caption, design: .monospaced).bold()
                ).foregroundStyle(Color.sun)
                Text(report.steps[i]).font(.subheadline)
              }
            }
            Button {
              UIPasteboard.general.setItems(
                [[UTType.utf8PlainText.identifier: (store.demo ? "示例 · " : "") + report.summary]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
              copiedAt = .now
            } label: {
              Label(copied ? "已复制" : "复制训练安排", systemImage: copied ? "checkmark" : "doc.on.doc")
                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 35)
                .contentTransition(.symbolEffect(.replace))
            }.buttonStyle(.glassProminent).tint(Color(rgb: 0xD9F6E9)).foregroundStyle(Color.fir)
              .accessibilityIdentifier("copyPlan")
              .accessibilityLabel(Text(copied ? "已复制" : "复制训练安排"))
              .sensoryFeedback(.success, trigger: copiedAt) { _, new in new != nil }
              .task(id: copiedAt) {
                guard let stamp = copiedAt else { return }
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                if copiedAt == stamp { copiedAt = nil }
              }
          }.padding(20).foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            .background {
              ZStack {
                LinearGradient(
                  colors: [Color(rgb: 0x105B4F), Color(rgb: 0x062D28)], startPoint: .topLeading,
                  endPoint: .bottomTrailing)
                ContourLines().opacity(0.46)
              }.clipShape(.rect(cornerRadius: 26))
            }
          VStack(alignment: .leading, spacing: 10) {
            Text("训练依据").font(.headline)
            Text(report.evidence + report.context + "。").font(.subheadline).lineSpacing(3)
            if let estimate = report.estimatedDistance, report.headline.hasPrefix("轻松跑") {
              Text(
                "根据近 8 周时长相近的记录，按以往节奏跑 \(report.minutes) 分钟约 \(Fmt.km(estimate)) km。今天包含步行，无需追求这个距离。"
              )
              .font(.footnote).foregroundStyle(Color.sub)
            }
          }.panel()
          Text("仅供日常运动参考。如有不适，请暂停训练。").font(.caption).foregroundStyle(Color.sub).padding(
            .bottom, 12)
        }.frame(maxWidth: 600).padding(.horizontal, 18)
          .animation(reduced ? nil : .spring(duration: 0.44, bounce: 0.12), value: report.headline)
          .animation(reduced ? nil : .snappy, value: copied)
      }.background(Color.paper).toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $metrics) { InsightsView() }
        .sheet(isPresented: $heart) { HeartCenter() }
        .onAppear {
          if store.showInsights { metrics = true } else if store.previewHeart { heart = true }
        }
        .onChange(of: report.summary + report.evidence + String(store.demo)) { copiedAt = nil }
        .onDisappear { copiedAt = nil }
    }
  }
}
