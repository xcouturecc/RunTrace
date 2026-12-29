import SwiftUI

@main struct RunTraceApp: App {
  @State private var store = Store()
  @Environment(\.scenePhase) var phase
  var body: some Scene {
    WindowGroup {
      TabView(selection: $store.tab) {
        Tab("今日", systemImage: "house.fill", value: 0) { Home() }
        Tab("记录", systemImage: "chart.bar.xaxis", value: 1) { History() }
        Tab("足迹", systemImage: "map.fill", value: 2) { Atlas() }
        Tab("教练", systemImage: "sparkles", value: 3) { Coach() }
      }
      .environment(store)
      .environment(\.locale, Locale(identifier: "zh_CN"))
      .tint(Color.leaf).foregroundStyle(Color.ink)
      .onChange(of: phase) { if phase == .active { store.now = .now } }
      .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
        store.now = .now
      }
      .alert(
        "本机数据",
        isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
      ) {
        Button("知道了") { store.error = nil }
      } message: {
        Text(store.error ?? "")
      }
    }
  }
}

struct Home: View {
  @Environment(Store.self) var store
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var settings = false
  @State private var data = false
  @State private var focus: Run?
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 16) {
          HStack(spacing: 9) {
            Brand()
            if store.demo {
              Button {
                data = true
              } label: {
                Text("示例").font(.caption2.bold()).padding(.horizontal, 8).padding(.vertical, 5)
                  .background(Color.pale, in: .capsule)
              }.accessibilityLabel("切换示例数据")
            }
            Spacer(minLength: 2)
            Button {
              settings = true
            } label: {
              Image(systemName: "slider.horizontal.3").frame(width: 32, height: 32)
            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("自定义首页")
            Button {
              data = true
            } label: {
              Image(systemName: "tray.and.arrow.down.fill").frame(width: 32, height: 32)
            }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
              .buttonBorderShape(.circle).accessibilityLabel("导入数据")
          }.padding(.top, 6)
          Button {
            store.tab = 3
          } label: {
            Hero(report: store.analysis, date: store.now)
          }.buttonStyle(SpringButton()).accessibilityIdentifier("todayPlan")
          if store.runs.isEmpty {
            Button {
              data = true
            } label: {
              Label("导入第一条跑步记录", systemImage: "plus.circle.fill")
                .font(.headline).frame(maxWidth: .infinity).padding(12)
            }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
          }
          ForEach(store.profile.order) { item in
            switch item {
            case .volume: Volume { settings = true }
            case .recent:
              VStack(spacing: 8) {
                HStack {
                  Text("最近跑步").font(.title3.bold())
                  Spacer()
                  Button {
                    store.tab = 1
                  } label: {
                    HStack(spacing: 5) {
                      Text("全部")
                      Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .font(.subheadline).frame(minHeight: 40)
                  }
                }
                if store.runs.isEmpty { Text("导入后，这里会显示最近的训练。").foregroundStyle(Color.sub).panel() }
                ForEach(store.runs.prefix(3)) { run in
                  Button {
                    focus = run
                  } label: {
                    RunRow(run: run).panel(14)
                  }
                  .buttonStyle(SpringButton())
                }
              }
            case .calendar: CalendarTile()
            }
          }
        }
        .frame(maxWidth: 600).padding(.horizontal, 18).padding(.bottom, 28)
        .animation(
          reduced ? nil : .spring(duration: 0.42, bounce: 0.17), value: store.profile.order)
      }.background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $settings) { Settings() }
        .sheet(isPresented: $data) { ImportPanel() }
        .sheet(item: $focus) { run in RunDetail(run: run) }
    }
  }
}

struct Hero: View {
  let report: Analysis
  let date: Date
  @Environment(\.dynamicTypeSize) var size
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        Image(systemName: "sparkles").font(.subheadline)
        Text("今日训练").font(.subheadline.bold())
        Text("·  " + Fmt.date(date, "M月d日 EEE")).font(.caption.weight(.medium))
      }
      Spacer(minLength: 35)
      ArrivalText(title: report.headline).id(report.headline)
        .font(.system(size: size.isAccessibilitySize ? 42 : 32, weight: .bold, design: .rounded))
        .minimumScaleFactor(0.58).lineLimit(1).padding(.trailing, 46)
      HStack {
        Text(report.context).font(.subheadline.weight(.medium)).foregroundStyle(
          .white.opacity(0.85))
      }
      HStack(spacing: 5) {
        Text("查看建议").font(.subheadline.bold())
        Image(systemName: "arrow.up.right").font(.caption.bold())
      }.padding(.horizontal, 16).frame(height: 40)
        .glassEffect(.regular.tint(Color.white.opacity(0.09)).interactive(), in: .capsule)
        .padding(.top, 6)
    }.foregroundStyle(.white).padding(22).frame(
      maxWidth: .infinity, minHeight: 226, alignment: .leading
    )
    .background {
      GeometryReader { proxy in
        SceneArt().overlay {
          Image(systemName: "figure.run").font(.system(size: 24, weight: .bold))
            .foregroundStyle(Color(rgb: 0xFFDE99))
            .position(x: proxy.size.width * 0.803, y: proxy.size.height * 0.684)
        }
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 29))
    .shadow(color: Color.fir.opacity(0.11), radius: 10, y: 6)
  }
}

struct Volume: View {
  @Environment(Store.self) var store
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var long = false
  @State private var expanded = false
  var settings: () -> Void
  var body: some View {
    let days = long ? 28 : 7
    let logs = store.runs.filter { $0.start >= day(1 - days, from: store.now) }
    let totals = Totals(logs)
    let goal = store.profile.goal * days / 7
    let bars: [Double] = (0..<7).map { index in
      let start = day(1 - days + index * days / 7, from: store.now)
      let end = day(days / 7, from: start)
      return Totals(logs.filter { $0.start >= start && $0.start < end }).km
    }
    return VStack(spacing: 12) {
      HStack {
        HStack(spacing: 6) {
          Image(systemName: "chart.bar.fill").foregroundStyle(Color.leaf)
          Text("跑量目标").font(.headline.bold())
        }
        Spacer()
        Picker("统计范围", selection: $long) {
          Text("7 天").tag(false)
          Text("28 天").tag(true)
        }.pickerStyle(.segmented).frame(width: 135)
      }
      HStack(spacing: 4) {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .lastTextBaseline, spacing: 5) {
            Text(Fmt.km(totals.km)).font(.system(size: 42, weight: .bold, design: .rounded))
              .tracking(-1.1).contentTransition(.numericText(value: totals.km))
            Text("/ \(goal) km").font(.subheadline.weight(.medium)).foregroundStyle(Color.sub)
          }.lineLimit(1).minimumScaleFactor(0.5)
          Text("近 \(days) 天 · \(totals.count) 次跑步").font(.subheadline).foregroundStyle(Color.sub)
        }
        Spacer()
        Button(action: settings) { ProgressDial(ratio: totals.km / Double(goal)) }
          .buttonStyle(SpringButton()).accessibilityHint("打开目标设置")
      }
      Divider()
      Button {
        withAnimation(reduced ? nil : .spring(duration: 0.43, bounce: 0.18)) { expanded.toggle() }
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "waveform.path.ecg").foregroundStyle(Color.leaf)
          Text(long ? "28 天跑量分布" : store.analysis.delta).font(.subheadline.weight(.medium))
          Spacer()
          HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<7, id: \.self) { index in
              Capsule().fill(bars[index] == 0 ? Color.sub.opacity(0.23) : Color.leaf)
                .frame(width: 4, height: 3 + 17 * bars[index] / max(bars.max() ?? 1, 1))
            }
          }
          Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(Color.sub)
            .rotationEffect(.degrees(expanded ? 180 : 0))
        }.frame(minHeight: 28).contentShape(.rect)
      }.buttonStyle(.plain).accessibilityIdentifier("expandVolume")
      if expanded {
        HStack(alignment: .bottom) {
          ForEach(0..<7, id: \.self) { i in
            VStack {
              Text(Fmt.km(bars[i])).font(.caption2.bold()).minimumScaleFactor(0.65)
              Capsule().fill(Color.leaf.gradient).frame(
                width: 14, height: 3 + 54 * bars[i] / max(bars.max() ?? 1, 1))
              Text(Fmt.date(day(1 - days + i * days / 7, from: store.now), "M/d")).font(.caption2)
                .foregroundStyle(Color.sub)
            }.frame(maxWidth: .infinity)
          }
        }.lineLimit(1).transition(.opacity.combined(with: .move(edge: .top)))
        Text(long ? "每栏为自标注日期起 4 天的公里数" : "每日跑量 · 千米").font(.caption).foregroundStyle(Color.sub)
      }
    }.panel().animation(reduced ? nil : .spring(duration: 0.52, bounce: 0.14), value: long)
  }
}

struct CalendarTile: View {
  @Environment(Store.self) var store
  var body: some View {
    let counts = Dictionary(grouping: store.runs) { day(from: $0.start) }.mapValues {
      Totals($0).km
    }
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("训练日历").font(.headline)
        Spacer()
        Text("近 12 周 · \(counts.keys.filter{$0 >= day(-83,from:store.now)}.count) 天").font(.caption)
          .foregroundStyle(Color.sub)
      }
      HStack(spacing: 5) {
        ForEach(0..<12, id: \.self) { col in
          VStack(spacing: 5) {
            ForEach(0..<7, id: \.self) { row in
              let offset: Int = col * 7 + row - 83
              let date: Date = day(offset, from: store.now)
              CalendarDay(date: date, distance: counts[date] ?? 0.0)
            }
          }
        }
      }
      HStack {
        Text("色块越深，当天跑量越多")
        Spacer()
        Text("今天 ↗")
      }.font(.caption).foregroundStyle(Color.sub)
    }.panel()
  }
}

private struct CalendarDay: View {
  let date: Date
  let distance: Double
  var fill: Color {
    if distance == 0 { return Color.sub.opacity(0.1) }
    let opacity: Double = Swift.min(1.0, 0.28 + distance / 15.0)
    return Color.leaf.opacity(opacity)
  }
  var body: some View {
    let label: String = Fmt.date(date, "M月d日") + " " + Fmt.km(distance) + " 公里"
    RoundedRectangle(cornerRadius: 4)
      .fill(fill)
      .aspectRatio(CGFloat(1.3), contentMode: .fit)
      .accessibilityLabel(Text(verbatim: label))
  }
}
