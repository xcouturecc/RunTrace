import SwiftUI

struct SyncHeader: View {
  @Environment(Store.self) var store
  var settings: () -> Void
  var center: () -> Void
  var body: some View {
    VStack(spacing: 10) {
      HStack(spacing: 10) {
        Brand()
        if store.demo {
          Button(action: center) {
            Text("示例").font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 4)
              .background(Color.pale, in: .capsule)
          }.accessibilityLabel("切换示例数据")
        }
        Spacer(minLength: 1)
        Button(action: settings) {
          Image(systemName: "slider.horizontal.3").font(.body.weight(.semibold)).frame(
            width: 28, height: 31)
        }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("自定义首页")
        Button(action: center) {
          HStack(spacing: 5) {
            Image(systemName: "arrow.triangle.2.circlepath").font(.subheadline.bold()).symbolEffect(
              .rotate, isActive: store.busy)
            Text("同步").font(.subheadline.bold()).lineLimit(1)
          }.frame(minHeight: 31)
        }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
          .accessibilityLabel("同步中心").accessibilityIdentifier("syncCenter")
      }.padding(.top, 6)
      if !store.linked.isEmpty {
        HStack(spacing: 8) {
          Button(action: center) {
            HStack(spacing: 6) {
              if store.busy {
                ProgressView().controlSize(.small)
              } else {
                Image(
                  systemName: store.hasSyncIssue
                    ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
                )
                .foregroundStyle(store.hasSyncIssue ? Color.orange : Color.leaf)
              }
              Text(status).font(.caption.weight(.medium)).foregroundStyle(Color.sub)
                .lineLimit(2).multilineTextAlignment(.leading)
            }
          }
          Spacer(minLength: 0)
          Button(store.hasSyncIssue ? "重试" : "立即同步") { Task { await store.refresh() } }
            .font(.caption.bold()).disabled(store.busy)
        }.frame(minHeight: 34).padding(.horizontal, 3)
      }
    }
  }
  var status: String {
    if let route = store.forwarding { return route.name }
    if let f = store.syncing { return "正在同步 " + f.name }
    if store.hasSyncIssue { return "部分来源未更新，点此查看原因" }
    if let last = store.latestRefresh {
      let count = store.linked.reduce(0) { $0 + (store.connection($1)?.pending.count ?? 0) }
      let extra = count == 0 ? store.lastSyncSummary : "待补 \(count) 条轨迹"
      return Fmt.date(last, "M/d HH:mm") + " 已同步" + (extra.map { " · " + $0 } ?? "")
    }
    return "已连接 \(store.linked.count) 个来源"
  }
}

struct ContourLines: View {
  var body: some View {
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      ctx.translateBy(x: w * 0.85, y: h * 0.39)
      ctx.rotate(by: .degrees(-26))
      for j in 1...34 {
        var line = Path()
        for t in 0...128 {
          let a = Double(t) * Double.pi / 64
          let radius =
            (Double(j) * 7.8 + 3) * (1 + 0.14 * sin(3 * a + Double(j) * 0.05) + 0.07 * cos(5 * a))
          let pt = CGPoint(x: 1.36 * radius * cos(a), y: radius * sin(a))
          if t == 0 { line.move(to: pt) } else { line.addLine(to: pt) }
        }
        ctx.stroke(
          line, with: .color(.white.opacity(j % 5 == 0 ? 0.125 : 0.065)),
          lineWidth: j % 5 == 0 ? 1.1 : 0.7)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct LastActivity: View {
  let run: Run
  let showingRoute: Bool
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var traced = false
  var body: some View {
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Image(systemName: "figure.run").font(.subheadline.bold()).foregroundStyle(
            Color(rgb: 0xBDFFDC))
          Text("最近一次").font(.subheadline.bold())
          Spacer()
        }
        Text(Fmt.date(run.start, "M月d日  HH:mm")).font(.caption.weight(.medium)).foregroundStyle(
          .white.opacity(0.84)
        ).padding(.top, 5)
        Spacer(minLength: 12)
        HStack(alignment: .lastTextBaseline, spacing: 6) {
          Text(String(format: "%.2f", run.km)).font(
            .system(size: 68, weight: .bold, design: .rounded)
          ).tracking(-2.8).contentTransition(.numericText(value: run.km))
          Text("km").font(.system(.title3, design: .rounded).weight(.medium)).foregroundStyle(
            .white.opacity(0.85))
        }.lineLimit(1).minimumScaleFactor(0.52).padding(.trailing, 90)
        Text(run.title + "  ·  " + run.source).font(.footnote.weight(.medium)).lineLimit(1)
          .foregroundStyle(.white.opacity(0.9)).padding(.trailing, 76)
      }.padding(20).frame(minHeight: 197)
        .background {
          SceneArt()
        }.clipped()
      HStack(spacing: 6) {
        stat("配速 /km", run.pace)
        stat("时长", Fmt.duration(run.seconds))
        stat("心率 bpm", run.pulse.map(String.init) ?? "—")
        if showingRoute && run.hasPath {
          Trace(logs: [run], progress: traced || reduced ? 1 : 0, dark: true)
            .frame(width: 56, height: 51).padding(2)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 15))
            .onAppear {
              withAnimation(reduced ? nil : .timingCurve(0.2, 0.78, 0.28, 1, duration: 1.1)) {
                traced = true
              }
            }
        } else {
          Image(systemName: "arrow.up.right").font(.headline).frame(width: 40, height: 45)
        }
      }.padding(.leading, 20).padding(.trailing, 14).padding(.vertical, 12)
        .background(Color(rgb: 0x092F2A))
    }.foregroundStyle(.white).clipShape(.rect(cornerRadius: 28))
      .shadow(color: Color.fir.opacity(0.16), radius: 11, y: 5)
  }
  func stat(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).font(.caption2.weight(.medium)).foregroundStyle(Color(rgb: 0xADD2C8))
      Text(value).font(.system(.title3, design: .rounded).bold()).monospacedDigit()
    }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct Hero: View {
  let report: Analysis
  let date: Date
  var body: some View {
    HStack(spacing: 13) {
      Image(systemName: "sparkles").font(.system(size: 23, weight: .medium)).foregroundStyle(
        Color.tone(0xA34B14, 0xFFBC74)
      )
      .frame(width: 50, height: 50).background(Color.tone(0xFFE9CC, 0x513620), in: .circle)
      VStack(alignment: .leading, spacing: 5) {
        Text("今日建议  ·  " + report.context).font(.caption.weight(.medium)).foregroundStyle(Color.sub)
          .lineLimit(1)
        ArrivalText(title: report.headline).id(report.headline)
          .font(.system(.title3, design: .rounded).bold()).minimumScaleFactor(0.72).lineLimit(1)
      }
      Spacer(minLength: 0)
      Image(systemName: "arrow.up.right").font(.subheadline.bold()).foregroundStyle(Color.ink)
        .frame(width: 36, height: 36).background(Color.paper, in: .circle)
    }.padding(.horizontal, 4).panel(13).contentShape(.rect)
  }
}
