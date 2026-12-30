import Charts
import SwiftUI

private enum HeartMode: String, CaseIterable {
  case daily = "全天"
  case sleep = "睡眠"
  case sensor = "心率带"
}

struct HeartCenter: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var mode = HeartMode.daily
  @State private var date = day()
  @State private var origin = Feed.health
  @State private var data: HeartDay?
  @State private var work: Task<Void, Never>?
  @State private var loading = false
  @State private var error: String?
  @State private var strap = ChestStrap()
  @State private var zones = false
  @State private var closing = false
  private var selected: HeartDay? { store.demo ? .example(date) : data }
  private var sources: [Feed] { [.health, .corosCN] + store.linked.filter(\.garmin) }
  private func title(_ source: Feed) -> String {
    if source == .health { return "Apple 健康" }
    if source.coros { return "高驰 · Apple 健康" }
    return source.name
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Picker("查看心率", selection: $mode) {
            ForEach(HeartMode.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
          }.pickerStyle(.segmented).disabled(loading || strap.active || strap.summary != nil)
          if mode == .sensor {
            StrapPanel(strap: strap)
          } else {
            dailyView
          }
          Button {
            zones = true
          } label: {
            HStack {
              Label("设置运动心率区间", systemImage: "chart.bar.fill")
              Spacer()
              Image(systemName: "chevron.right").font(.caption)
            }.font(.subheadline.bold()).padding(.vertical, 8)
          }.accessibilityIdentifier("setZones")
          if store.demo {
            Button("切换到我的记录") { store.toggleDemo() }.disabled(store.busy || store.tempMode)
          }
        }.padding(17).frame(maxWidth: 600)
      }.background(Color.paper)
        .navigationTitle("心率").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("完成") {
              if strap.active || strap.summary != nil { closing = true } else { dismiss() }
            }
          }
        }
        .interactiveDismissDisabled(strap.active || strap.summary != nil)
        .confirmationDialog("离开会断开心率带并丢弃尚未保存的采样。", isPresented: $closing, titleVisibility: .visible)
      {
        Button("断开并离开", role: .destructive) {
          strap.stop()
          dismiss()
        }
        Button("继续查看", role: .cancel) {}
      }
        .sheet(isPresented: $zones) { ZoneSettings() }
        .onChange(of: date) { reset() }
        .onChange(of: origin) { reset() }
        .onChange(of: store.demo) { reset() }
        .onDisappear {
          work?.cancel()
          if strap.active { strap.stop() }
        }
    }
  }
  @ViewBuilder private var dailyView: some View {
    HStack {
      if store.demo {
        Label("示例数据", systemImage: "heart.fill").font(.subheadline.bold()).foregroundStyle(
          Color.leaf)
      } else {
        Menu {
          Picker("心率来源", selection: $origin) {
            ForEach(sources) { source in Text(title(source)).tag(source) }
          }
        } label: {
          HStack(spacing: 5) {
            Text(title(origin))
            Image(systemName: "chevron.down").font(.caption)
          }.font(.subheadline.bold())
        }
      }
      Spacer()
      DatePicker("日期", selection: $date, in: ...Date.now, displayedComponents: .date).labelsHidden()
    }.disabled(loading)
    if let data = selected {
      let night = mode == .sleep
      let window = night ? data.night : data.daily
      if let window, !window.bins.isEmpty {
        HeartRangeCard(window: window, night: night, source: data.source)
          .id("\(mode.rawValue)-\(data.source)-\(date)-\(window.points.count)")
      } else {
        ContentUnavailableView(
          night ? "暂无睡眠时段心率" : "暂无全天心率", systemImage: "heart.slash",
          description: Text(night ? "需要同一时段的睡眠和心率记录，请检查授权和手表同步。" : "请检查日期、手表同步和心率读取权限。"))
      }
      if night { Text(data.note).font(.footnote).foregroundStyle(Color.sub) }
      if !night && !store.demo { matchedRecovery(data) }
    } else {
      VStack(alignment: .leading, spacing: 10) {
        Label("按日期读取心率", systemImage: "waveform.path.ecg").font(.headline)
        Text("全天按当地日历日显示。睡眠按醒来日期查看，跨午夜时包括前一晚。").font(.subheadline)
        Text(
          origin.garmin
            ? "读取佳明的每日心率和睡眠时间。"
            : (origin.coros
              ? "先在高驰 App 中将心率和睡眠同步至 Apple 健康。仅使用高驰写入的记录。"
              : "允许读取 Apple 健康的心率与睡眠。每项优先选用 Apple 来源，缺少时选取一个已有来源。佳明可在同步中心连接后直接选择。")
        )
        .font(.footnote).foregroundStyle(Color.sub)
      }.panel(18)
    }
    if let error { Text(error).font(.footnote).foregroundStyle(Color.sub) }
    if !store.demo {
      Button {
        read()
      } label: {
        HStack {
          if loading { ProgressView().controlSize(.small) }
          Text(loading ? "读取中…" : data == nil ? "授权并读取" : "刷新心率")
        }.frame(maxWidth: .infinity, minHeight: 36)
      }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
        .disabled(loading || store.busy || store.locked || store.tempMode)
    }
    Text("每条竖线是 5 分钟内的心率范围，空白表示缺少采样。手表采样频率会变化。仅在当前页面保留逐点数据。")
      .font(.caption).foregroundStyle(Color.sub)
  }
  @ViewBuilder private func matchedRecovery(_ current: HeartDay) -> some View {
    let matches = store.runs.filter { run in
      guard let end = run.pulseSeries?.ended,
        Calendar.current.isDate(end, inSameDayAs: current.date)
      else { return false }
      let source = run.pulseSource ?? run.source
      if origin.coros { return source == Feed.corosCN.name || source == Feed.corosUS.name }
      return source == origin.name
    }
    ForEach(matches) { run in
      if let end = run.pulseSeries?.ended,
        let change = PostRun(at: end, samples: current.daily.points)
      {
        VStack(alignment: .leading, spacing: 10) {
          Text(Fmt.date(end, "HH:mm") + " 结束 · " + run.title).font(.footnote)
          RecoveryNumbers(result: change)
        }.panel()
      }
    }
  }
  private func reset() {
    work?.cancel()
    loading = false
    data = nil
    error = nil
    store.heartFacts = nil
  }
  private func read() {
    guard !store.tempMode, !store.demo, !loading else { return }
    reset()
    let requested = origin
    let target = date
    loading = true
    work = Task {
      defer { if !Task.isCancelled { loading = false } }
      do {
        let loaded: HeartDay
        if requested.garmin {
          loaded = try await GarminFeed(
            feed: requested, key: Vault.access(requested), send: SyncJob.send
          ).heartDay(target)
        } else {
          loaded = try await HealthReader.heartDay(target, corosOnly: requested.coros)
        }
        try Task.checkCancellation()
        guard !store.demo, origin == requested, date == target else { return }
        data = loaded
        if Calendar.current.isDateInToday(target), !loaded.facts.isEmpty {
          store.heartFacts = (target, loaded.facts)
        }
      } catch {
        if !Task.isCancelled {
          self.error = (error as? SyncIssue)?.localizedDescription ?? "读取失败，请检查心率和睡眠权限或稍后重试。"
        }
      }
    }
  }
}

private struct HeartRangeCard: View {
  let window: HeartWindow
  let night: Bool
  let source: String
  @State private var selected: Date?
  private var color: Color { night ? .tone(0x6558BC, 0xC0B9FF) : .tone(0xC83751, 0xFF8FA1) }
  private var selectionText: String {
    guard let selected else { return "轻点或滑动查看各时段心率" }
    guard
      let bin = window.bins.first(where: {
        $0.start <= selected && selected.timeIntervalSince($0.start) < 300
      })
    else {
      return Fmt.date(selected, "HH:mm") + " · 无采样"
    }
    let label = bin.low == bin.high ? "\(bin.low)" : "\(bin.low)–\(bin.high)"
    return Fmt.date(bin.start, "HH:mm") + " 起 · " + label + " 次/分 · \(bin.sampleCount) 个样本"
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack {
        Label(night ? "睡眠心率" : "全天心率", systemImage: night ? "moon.fill" : "heart.fill")
          .font(.headline).foregroundStyle(color)
        Spacer()
        Text("次/分").font(.caption).foregroundStyle(Color.sub)
      }
      Numbers(entries: [
        ("最低", "\(window.low ?? 0)"), ("中位数", "\(window.median ?? 0)"),
        ("最高", "\(window.high ?? 0)"),
      ])
      Chart {
        ForEach(window.bins, id: \.start) { bin in
          RuleMark(
            x: .value("时间", bin.start), yStart: .value("最低", Double(bin.low) - 0.45),
            yEnd: .value("最高", Double(bin.high) + 0.45)
          )
          .lineStyle(StrokeStyle(lineWidth: night ? 2.2 : 1.4, lineCap: .round))
          .foregroundStyle(color)
        }
        if let selected {
          RuleMark(x: .value("查看", selected)).foregroundStyle(Color.sub.opacity(0.6))
        }
      }.chartXScale(domain: window.start...window.end)
        .chartYScale(domain: (Double(window.low ?? 25) - 5)...(Double(window.high ?? 250) + 5))
        .chartXAxis {
          AxisMarks(values: .stride(by: .hour, count: night ? 2 : 6)) {
            AxisGridLine()
            AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
          }
        }
        .chartXSelection(value: $selected)
        .frame(height: 186)
      Text(selectionText).font(.footnote.weight(.medium)).foregroundStyle(color)
        .accessibilityIdentifier(night ? "nightRange" : "dayRange")
      Divider()
      Text("\(source) · \(window.points.count) 个有效样本").font(.caption).foregroundStyle(Color.sub)
    }.panel(17)
  }
}
