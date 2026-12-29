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
          Image(systemName: "arrow.triangle.2.circlepath").font(.body.bold())
            .frame(width: 28, height: 31).symbolEffect(.rotate, isActive: store.busy)
        }.buttonStyle(.glassProminent).buttonBorderShape(.circle).foregroundStyle(Color.onLeaf)
          .accessibilityLabel("同步中心").accessibilityIdentifier("syncCenter")
      }.padding(.top, 6)
      if store.linked.isEmpty {
        Button(action: center) {
          HStack(spacing: 10) {
            Image(systemName: "applewatch").font(.title3)
            Text("连接佳明、Apple 健康或跑步主页")
              .lineLimit(1).minimumScaleFactor(0.76)
            Spacer(minLength: 2)
            Image(systemName: "arrow.right").font(.caption.bold())
          }.font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 44)
            .foregroundStyle(Color.leaf).background(Color.pale, in: .rect(cornerRadius: 16))
        }.buttonStyle(SpringButton())
      } else {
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
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 6) {
        Image(systemName: "figure.run").font(.body.bold()).foregroundStyle(Color(rgb: 0x9FF6CE))
        Text("最近一次").font(.subheadline.bold())
        Text("· " + Fmt.date(run.start, "M月d日 HH:mm")).font(.caption.weight(.medium))
          .foregroundStyle(.white.opacity(0.8))
        Spacer()
        Image(systemName: "arrow.up.right").font(.subheadline.bold()).frame(width: 32, height: 32)
          .glassEffect(.regular.interactive(), in: .circle)
      }
      HStack(alignment: .lastTextBaseline, spacing: 5) {
        Text(String(format: "%.2f", run.km)).font(
          .system(size: 54, weight: .bold, design: .rounded)
        )
        .tracking(-1.6).contentTransition(.numericText(value: run.km))
        Text("km").font(.headline).foregroundStyle(.white.opacity(0.8))
      }.lineLimit(1).minimumScaleFactor(0.55).padding(.trailing, 110)
      Text(run.title + "  ·  " + run.source).font(.footnote.weight(.medium)).lineLimit(1)
        .foregroundStyle(Color(rgb: 0xBCDDD2)).padding(.top, -10).padding(.trailing, 106)
      Divider().overlay(.white.opacity(0.2))
      HStack(spacing: 0) {
        stat("配速 /km", run.pace)
        stat("时长", Fmt.duration(run.seconds))
        stat("心率 bpm", run.pulse.map(String.init) ?? "—")
      }
    }.foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 17)
      .background {
        ZStack {
          LinearGradient(
            colors: [Color(rgb: 0x082F2A), Color(rgb: 0x104B3D), Color(rgb: 0x208269)],
            startPoint: .bottomLeading, endPoint: .topTrailing)
          ContourLines()
          LinearGradient(
            colors: [Color(rgb: 0x042823).opacity(0.7), .clear], startPoint: .leading,
            endPoint: .trailing)
          GeometryReader { proxy in
            Group {
              if showingRoute && run.hasPath {
                Trace(logs: [run], dark: true).shadow(
                  color: Color(rgb: 0x6AFFC4).opacity(0.5), radius: 6)
              } else {
                Image(systemName: "figure.run").font(.system(size: 68, weight: .semibold))
                  .foregroundStyle(.white.opacity(0.2))
              }
            }.frame(width: proxy.size.width * 0.36, height: proxy.size.height * 0.44)
              .position(x: proxy.size.width * 0.755, y: proxy.size.height * 0.42)
          }
        }
      }.clipShape(.rect(cornerRadius: 28)).shadow(color: Color.fir.opacity(0.12), radius: 10, y: 5)
  }
  func stat(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.72))
      Text(value).font(.system(.title3, design: .rounded).bold()).lineLimit(1).minimumScaleFactor(
        0.7)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct Hero: View {
  let report: Analysis
  let date: Date
  var body: some View {
    HStack(spacing: 12) {
      SceneArt().frame(width: 72, height: 72).clipShape(.rect(cornerRadius: 19))
      VStack(alignment: .leading, spacing: 5) {
        Label("今日建议", systemImage: "sparkles").font(.caption.bold()).foregroundStyle(Color.leaf)
        ArrivalText(title: report.headline).id(report.headline)
          .font(.system(.title3, design: .rounded).bold()).minimumScaleFactor(0.75).lineLimit(1)
        Text(report.context).font(.caption).foregroundStyle(Color.sub)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Color.sub).padding(
        .trailing, 4)
    }.panel(13).contentShape(.rect)
  }
}
