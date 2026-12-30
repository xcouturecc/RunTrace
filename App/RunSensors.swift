import SwiftUI

struct RunSensors: View {
  @Environment(Store.self) var store
  let run: Run
  @State private var note: String?
  @State private var loading = false
  @State private var analyze = false
  private var sensorSource: String {
    if store.demo { return "示例数据" }
    let average = run.averagePulseSource ?? run.source
    let curve = run.pulseSource ?? run.source
    return average == curve ? curve : "平均来自" + average + "，曲线来自" + curve
  }
  var routeDescription: String {
    if store.demo { return "示例路线 · 合成数据" }
    guard run.hasPath else {
      if store.linked.contains(where: { source in
        (store.connection(source)?.pending ?? []).contains(where: {
          run.identities.contains(source.name + ":" + $0)
        })
      }) {
        return "原始轨迹仍在等待下载，可在下方单独补取。"
      }
      if run.source == Feed.health.name { return "Apple 健康未返回路线。请检查体能训练路线权限，以及原 App 是否写入 GPS。" }
      if run.source == Feed.intervals.name {
        return "Intervals.icu 仅导入跑步摘要，可补充同一次跑步的 FIT、GPX 或 TCX。"
      }
      return "这条记录没有可用 GPS 点。室内跑或仅同步摘要的记录通常没有路线。"
    }
    if !store.profile.routes { return "已在首页设置隐藏轨迹。" }
    let source = run.routeSource ?? (run.linkedIDs?.isEmpty == false ? "历史合并记录" : run.source)
    let count = run.segments.reduce(0) { $0 + $1.count }
    return "轨迹来自 \(source) · \(run.segments.count) 段 · \(count) 个显示点"
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(routeDescription, systemImage: "location").font(.footnote).foregroundStyle(Color.sub)
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Label("运动心率", systemImage: "heart.fill").font(.headline).foregroundStyle(
            Color.tone(0xB4334A, 0xFFA1AB))
          Spacer()
          Text("次/分").font(.caption).foregroundStyle(Color.sub)
        }
        if let signal = run.pulseSeries, signal.count > 1 {
          Numbers(entries: [
            ("平均", String(run.pulse ?? signal.average)), ("峰值", String(signal.maxBPM)),
            ("最低", String(signal.minBPM)),
          ])
          PulsePlot(data: signal).frame(height: 94)
          Text(
            sensorSource + " · \(signal.count) 个有效采样。按采样顺序绘制，轻点或滑动查看心率。"
          )
          .font(.caption).foregroundStyle(Color.sub)
        } else if let rate = run.pulse {
          Text("平均 \(rate) 次/分").font(.title3.bold())
          Text("没有足够的逐点心率，无法绘制曲线或计算峰值。").font(.footnote).foregroundStyle(Color.sub)
        } else {
          Text("没有运动心率。可从设备补取，或导入含心率的运动文件。").font(.footnote).foregroundStyle(Color.sub)
        }
        if let comparison = PulseComparison(run: run, runs: store.runs) {
          Text(comparison.summary).font(.footnote).foregroundStyle(Color.sub)
          if comparison.typical != nil {
            Text("同一来源 · 距离相差不超过 20% · 配速相差不超过 5%").font(.caption2).foregroundStyle(Color.sub)
          }
        }
        if let signal = run.pulseSeries, signal.count > 1 { TrainingPulse(signal: signal) }
        if !store.detailSources(run).isEmpty {
          Divider()
          ForEach(store.detailSources(run)) { f in
            Button {
              loading = true
              Task {
                note = await store.supplement(run.id, from: f)
                loading = false
              }
            } label: {
              Label("从" + f.name + "补取轨迹与心率", systemImage: "arrow.down.circle").font(
                .subheadline.bold())
            }.disabled(loading || store.busy)
          }
          if loading { ProgressView() }
          if let note { Text(note).font(.footnote).foregroundStyle(Color.sub) }
        }
      }.panel(17)
      Button {
        analyze = true
      } label: {
        Label("AI 复盘这次跑步", systemImage: "sparkles").frame(maxWidth: .infinity, minHeight: 35)
      }.buttonStyle(.glass).accessibilityIdentifier("reviewRun")
    }.sheet(isPresented: $analyze) { InsightsView(run: run) }
  }
}

struct PulsePlot: View {
  let data: PulseSeries
  @State private var selected: Int?
  var body: some View {
    GeometryReader { frame in
      Canvas { ctx, size in draw(&ctx, size) }
        .contentShape(Rectangle())
        .onTapGesture { point in select(point.x, width: frame.size.width) }
        .simultaneousGesture(
          DragGesture(minimumDistance: 8).onChanged { change in
            if abs(change.translation.width) > abs(change.translation.height) {
              select(change.location.x, width: frame.size.width)
            }
          }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("运动心率曲线，按采样顺序")
        .accessibilityValue(reading)
        .accessibilityAdjustableAction { direction in
          guard !data.plot.isEmpty else { return }
          let next = (selected ?? 0) + (direction == .increment ? 1 : -1)
          selected = min(max(0, next), data.plot.count - 1)
        }
        .onChange(of: data.plot) { selected = nil }
    }
  }
  private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
    let span = CGFloat(max(data.maxBPM - data.minBPM, 8))
    var line = Path()
    for (i, b) in data.plot.enumerated() {
      let x: CGFloat = CGFloat(i) * size.width / CGFloat(max(1, data.plot.count - 1))
      let y: CGFloat = 6 + (size.height - 12) * (1 - CGFloat(b - data.minBPM) / span)
      if i == 0 {
        line.move(to: CGPoint(x: x, y: y))
      } else {
        line.addLine(to: CGPoint(x: x, y: y))
      }
    }
    var area = line
    area.addLine(to: CGPoint(x: size.width, y: size.height))
    area.addLine(to: CGPoint(x: 0, y: size.height))
    area.closeSubpath()
    let color = Color.tone(0xD3455B, 0xFF8797)
    ctx.fill(
      area,
      with: .linearGradient(
        .init(colors: [color.opacity(0.28), color.opacity(0.01)]), startPoint: .zero,
        endPoint: CGPoint(x: 0, y: size.height)))
    ctx.stroke(line, with: .color(color), style: .init(lineWidth: 2, lineJoin: .round))
    if let selected, data.plot.indices.contains(selected) {
      let rate = data.plot[selected]
      let x: CGFloat = CGFloat(selected) * size.width / CGFloat(max(1, data.plot.count - 1))
      let y: CGFloat = 6 + (size.height - 12) * (1 - CGFloat(rate - data.minBPM) / span)
      var marker = Path()
      marker.move(to: CGPoint(x: x, y: 0))
      marker.addLine(to: CGPoint(x: x, y: size.height))
      ctx.stroke(marker, with: .color(color.opacity(0.5)), lineWidth: 1)
      let dot = Path(ellipseIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
      ctx.fill(dot, with: .color(color))
      ctx.stroke(dot, with: .color(.white), lineWidth: 1.4)
      let label: Text = Text("\(rate) 次/分").font(.caption.bold()).foregroundColor(.white)
      let cx = min(max(x, 37), size.width - 37)
      let cy: CGFloat = y < size.height / 2 ? size.height - 13 : 13
      let box = CGRect(x: cx - 36, y: cy - 12, width: 72, height: 24)
      ctx.fill(Path(roundedRect: box, cornerRadius: 12), with: .color(Color(rgb: 0x8B233D)))
      ctx.draw(label, at: CGPoint(x: cx, y: cy))
    }
  }
  private var reading: String {
    guard let selected, data.plot.indices.contains(selected) else {
      return "\(data.minBPM) 至 \(data.maxBPM) 次/分"
    }
    return "图上第 \(selected + 1) 点，\(data.plot[selected]) 次/分"
  }
  private func select(_ x: CGFloat, width: CGFloat) {
    guard width > 0, !data.plot.isEmpty else { return }
    let fraction = min(max(0, x / width), 1)
    selected = Int((fraction * CGFloat(data.plot.count - 1)).rounded())
  }
}
