import SwiftUI

struct RunSensors: View {
  @Environment(Store.self) var store
  let run: Run
  @State private var note: String?
  @State private var loading = false
  @State private var analyze = false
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
            (store.demo ? "示例数据" : (run.pulseSource ?? run.source))
              + " · \(signal.count) 个有效采样，横轴按采样顺序。平均值优先采用活动摘要。"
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
  var body: some View {
    Canvas { ctx, size in
      let span = Double(max(data.maxBPM - data.minBPM, 8))
      var line = Path()
      for (i, b) in data.plot.enumerated() {
        let x = Double(i) * size.width / Double(max(1, data.plot.count - 1))
        let y = 6 + (size.height - 12) * (1 - Double(b - data.minBPM) / span)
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
    }.accessibilityHidden(true)
  }
}
