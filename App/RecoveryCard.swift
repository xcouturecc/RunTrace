import SwiftUI

extension Recovery {
  static func example(_ date: Date) -> Recovery {
    var sample = Recovery(.health, date: date)
    for i in 0...28 {
      let key = Recovery.key(day(-i, from: date))
      let a = Double(i)
      sample.add(.sleep, 7.4 + 0.6 * sin(a * 1.14), dayKey: key)
      sample.add(.hrv, 52 + 5 * sin(a * 0.5) + 3 * cos(a * 1.3), dayKey: key)
      sample.add(.resting, 55 + 3 * sin(a * 0.92), dayKey: key)
    }
    return sample
  }
}

struct MetricStrip: View {
  let trend: MetricTrend
  var color: Color {
    switch trend.kind {
    case .sleep: Color.tone(0x6558BC, 0xB9B1FF)
    case .hrv: Color.leaf
    case .resting: Color.tone(0xBC3E50, 0xFF8999)
    }
  }
  var symbol: String {
    switch trend.kind {
    case .sleep: "moon.fill"
    case .hrv: "waveform.path.ecg"
    case .resting: "heart.fill"
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 4) {
        Image(systemName: symbol).foregroundStyle(color)
        Text(trend.kind.rawValue)
      }.font(.caption.bold())
      HStack(alignment: .lastTextBaseline, spacing: 3) {
        Text(trend.today.map(trend.kind.format) ?? "—").font(
          .system(.title3, design: .rounded).bold())
        if trend.kind != .sleep { Text(trend.kind.unit).font(.caption2).foregroundStyle(Color.sub) }
      }.lineLimit(1).minimumScaleFactor(0.65)
      Canvas { ctx, size in
        let values = trend.values
        let visible = values.compactMap { $0 }
        guard let low = visible.min(), let high = visible.max() else { return }
        let span = max(high - low, 1)
        func y(_ n: Double) -> CGFloat { 3 + (size.height - 6) * (1 - (n - low) / span) }
        if let base = trend.baseline {
          var path = Path()
          path.move(to: CGPoint(x: 0, y: y(base)))
          path.addLine(to: CGPoint(x: size.width, y: y(base)))
          ctx.stroke(
            path, with: .color(color.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
        }
        var prior: CGPoint?
        for (i, value) in values.enumerated() {
          guard let value else {
            prior = nil
            continue
          }
          let xy = CGPoint(
            x: 3 + Double(i) * (size.width - 6) / Double(max(1, values.count - 1)), y: y(value))
          if let prior {
            var line = Path()
            line.move(to: prior)
            line.addLine(to: xy)
            ctx.stroke(line, with: .color(color), lineWidth: 1.6)
          }
          let r: CGFloat = i == values.count - 1 ? 2.8 : 1
          ctx.fill(
            Path(ellipseIn: CGRect(x: xy.x - r, y: xy.y - r, width: r * 2, height: r * 2)),
            with: .color(color))
          prior = xy
        }
      }.frame(height: 33).accessibilityHidden(true)
      Text(trend.comparison).font(.caption2.weight(.medium)).foregroundStyle(Color.sub).lineLimit(1)
        .minimumScaleFactor(0.7)
    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }
}

struct RecoveryCard: View {
  @Environment(Store.self) var store
  @State private var source = Feed.health
  @State private var loading = false
  @State private var supplement = false
  @State private var note: String?
  @State private var work: Task<Void, Never>?
  @State private var connections = false
  @State private var details = false
  private var options: [Feed] { [.health] + store.linked.filter { $0.garmin || $0.coros } }
  var evaluated: Recovery? {
    if store.demo { return .example(store.now) }
    guard let snapshot = store.recovery, snapshot.source == source,
      Calendar.current.isDate(snapshot.date, inSameDayAs: store.now)
    else { return nil }
    return snapshot
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("今日状态").font(.headline.bold())
        Spacer()
        if store.demo {
          Text("合成示例").font(.caption.bold()).foregroundStyle(Color.leaf)
        } else {
          Menu {
            Picker("状态来源", selection: $source) { ForEach(options) { f in Text(f.name).tag(f) } }
            Button("连接佳明或高驰") { connections = true }
          } label: {
            HStack(spacing: 4) {
              Text(source.name)
              Image(systemName: "chevron.down")
            }.font(.subheadline.bold())
          }.disabled(loading)
        }
      }
      if let current = evaluated {
        HStack(spacing: 10) {
          ForEach(Vital.allCases) { k in MetricStrip(trend: current.trend(k)) }
        }
        Divider()
        Text(current.overview(store.analysis, feeling: store.feeling)).font(.subheadline)
          .lineSpacing(3)
        DisclosureGroup("指标来源与个人基线", isExpanded: $details) {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(Vital.allCases) { k in
              let trend = current.trend(k)
              let title = k == .hrv ? current.hrvLabel : k.rawValue
              let usual =
                trend.baseline.map { k.format($0) + (k == .sleep ? "" : " " + k.unit) } ?? "样本不足"
              Text("\(title) · \(trend.history.count) 天 · \(usual)")
            }
            Text("虚线是此前 28 天的中位数，至少需要 5 天有效记录。只与当前来源比较，缺失的日期留空。")
            if current.source == .health || current.source.coros {
              Text("Apple 健康的睡眠按昨午至今午计算，合并重叠睡眠，排除清醒和卧床时间。Apple 健康的 HRV 与静息心率按当日样本中位数显示。")
            }
            ForEach(current.notes, id: \.self) { text in Text(text) }
          }.font(.footnote).foregroundStyle(Color.sub).padding(.top, 6).frame(
            maxWidth: .infinity, alignment: .leading)
        }.font(.footnote.weight(.medium))
        if !current.hasData {
          Text("暂无可用数据，请检查设备同步和读取权限。").font(.footnote).foregroundStyle(Color.sub)
        }
      } else {
        Text("读取今天与过去 28 天的睡眠、HRV 和静息心率，结合近期跑量与体感比较。只在本次使用期间保留。").font(.subheadline)
          .foregroundStyle(Color.sub)
      }
      if store.demo {
        Button("切换到我的记录，读取实际状态") { store.toggleDemo() }.font(.footnote.bold()).disabled(store.busy)
      } else {
        if source.coros {
          Toggle("从 Apple 健康补充高驰睡眠", isOn: $supplement).font(.footnote).disabled(loading)
          Text("高驰训练中心只取夜间 HRV 和静息心率。补充睡眠需先在高驰 App 开启睡眠共享。").font(.caption).foregroundStyle(
            Color.sub)
        }
        if let note { Text(note).font(.footnote).foregroundStyle(Color.sub) }
        HStack {
          if loading { ProgressView().controlSize(.small) }
          Button(loading ? "读取中…" : (evaluated == nil ? "授权并读取" : "刷新状态")) { read() }.disabled(
            loading || store.busy || store.locked)
          Spacer()
          if let current = evaluated {
            Text(Fmt.date(current.date, "HH:mm") + " 更新").font(.caption).foregroundStyle(Color.sub)
          }
        }.font(.subheadline.bold())
      }
    }.panel(17)
      .onAppear {
        if let data = store.recovery {
          source = data.source
          supplement = data.source.coros && data.samples[.sleep] != nil
        }
      }
      .onChange(of: source) {
        if store.recovery?.source != source {
          store.recovery = nil
          note = nil
          supplement = false
        }
      }
      .onChange(of: supplement) { if !supplement && source.coros { store.recovery = nil } }
      .onDisappear { work?.cancel() }
      .sheet(isPresented: $connections) { ImportPanel() }
  }
  func read() {
    guard !loading, !store.demo, !store.tempMode else { return }
    loading = true
    note = nil
    let selected = source
    let date = Date.now
    work = Task {
      defer { loading = false }
      do {
        var result: Recovery
        if selected.garmin {
          result = try await GarminFeed(
            feed: selected, key: Vault.access(selected), send: SyncJob.send
          ).healthMetrics(date: date)
        } else if selected.coros {
          let key = try Vault.access(selected)
          do {
            result = try await CorosFeed(feed: selected, send: SyncJob.send).healthMetrics(
              value: key, date: date)
          } catch {
            guard supplement else { throw error }
            result = Recovery(selected, date: date)
            result.notes.append("高驰训练中心未返回数据，请检查登录状态。")
          }
          if supplement {
            let health = try? await HealthReader.recovery(date, corosOnly: true)
            result.samplesFromHealth(health)
          }
        } else {
          result = try await HealthReader.recovery(date)
        }
        try Task.checkCancellation()
        guard !store.demo, source == selected, options.contains(selected) else { return }
        store.now = date
        store.recovery = result
        if !result.notes.isEmpty && selected != .health { details = true }
      } catch {
        if !Task.isCancelled {
          note = (error as? SyncIssue)?.localizedDescription ?? "暂未读到状态，请检查授权和网络。"
        }
      }
    }
  }
}
