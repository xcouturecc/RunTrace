import MapKit
import SwiftUI

struct Trace: View {
  let logs: [Run]
  var progress = 1.0
  var dark = false
  var body: some View {
    Canvas { ctx, s in
      let lines = logs.flatMap(\.segments)
      var minLat = 90.0
      var maxLat = -90.0
      var minLon = 180.0
      var maxLon = -180.0
      var total = 0
      for line in lines {
        total += line.count
        for p in line {
          minLat = min(minLat, p.lat)
          maxLat = max(maxLat, p.lat)
          minLon = min(minLon, p.lon)
          maxLon = max(maxLon, p.lon)
        }
      }
      guard total > 0 else { return }
      let ratio = cos((maxLat + minLat) * Double.pi / 360)
      let scale = min(
        (s.width - 10) / max(0.00001, (maxLon - minLon) * ratio),
        (s.height - 10) / max(0.00001, maxLat - minLat))
      func xy(_ p: Point) -> CGPoint {
        CGPoint(
          x: s.width / 2 + (p.lon - (maxLon + minLon) / 2) * ratio * scale,
          y: s.height / 2 - (p.lat - (maxLat + minLat) / 2) * scale)
      }
      let number = Int(Double(total) * progress)
      var drawn = 0
      for (idx, line) in lines.enumerated() where !line.isEmpty {
        var path = Path()
        let n = min(number - drawn, line.count)
        if n <= 0 { break }
        path.addLines(line.prefix(n).map(xy))
        let color =
          dark ? [Color(rgb: 0xA0F1D7), Color.sun, Color(rgb: 0x78D3FF)][idx % 3] : Color.leaf
        ctx.stroke(
          path, with: .color(color.opacity(logs.count > 6 ? 0.6 : 1)),
          style: .init(lineWidth: dark ? 2.5 : 2.3, lineCap: .round, lineJoin: .round))
        drawn += n
        if drawn == number {
          let p = xy(line[n - 1])
          ctx.fill(
            Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
            with: .color(Color.sun))
          ctx.stroke(
            Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
            with: .color(.white), lineWidth: 1.5)
        }
      }
    }.accessibilityHidden(true)
  }
}

struct RunRow: View {
  let run: Run
  var body: some View {
    HStack(spacing: 13) {
      ZStack {
        RoundedRectangle(cornerRadius: 16).fill(Color.tone(0xE1F1E9, 0x1D4137))
        if run.hasPath {
          Trace(logs: [run]).padding(5)
        } else {
          Image(systemName: "figure.run").foregroundStyle(Color.leaf)
        }
      }.frame(width: 54, height: 54)
      VStack(alignment: .leading, spacing: 7) {
        Text(run.title).font(.subheadline.bold()).lineLimit(1)
        Text(Fmt.date(run.start, "M月d日") + " · " + run.source).font(.caption).foregroundStyle(
          Color.sub)
      }
      Spacer(minLength: 0)
      VStack(alignment: .trailing, spacing: 5) {
        Text(Fmt.km(run.km) + " km").font(.system(.headline, design: .rounded))
        Text(run.pace + " /km").font(.caption).foregroundStyle(Color.sub)
      }.lineLimit(1).minimumScaleFactor(0.7)
    }.foregroundStyle(Color.ink).contentShape(.rect).accessibilityElement(children: .combine)
  }
}

struct Numbers: View {
  var entries: [(String, String)]
  var onDark = false
  var body: some View {
    HStack(spacing: 3) {
      ForEach(entries.indices, id: \.self) { i in
        VStack(spacing: 6) {
          Text(entries[i].1).font(.system(.title3, design: .rounded).bold()).lineLimit(1)
            .minimumScaleFactor(0.5)
          Text(entries[i].0).font(.caption).foregroundStyle(
            onDark ? Color(rgb: 0xC3DDD4) : Color.sub)
        }.frame(maxWidth: .infinity)
      }
    }
  }
}

struct History: View {
  @Environment(Store.self) var store
  @State private var source = "全部来源"
  @State private var selected: Run?
  @State private var importing = false
  var body: some View {
    let filtered = store.runs.filter { run in
      source == "全部来源" || run.source == source
        || run.identities.contains(where: { $0.hasPrefix(source + ":") })
    }
    let total = Totals(filtered)
    let aliases = store.runs.flatMap(\.identities).compactMap {
      $0.split(separator: ":").first.map(String.init)
    }
    let sources = ["全部来源"] + Set(store.runs.map(\.source) + aliases).sorted()
    NavigationStack {
      ScrollView {
        LazyVStack(spacing: 0) {
          HStack {
            Text("跑步记录").font(.largeTitle.bold())
            Spacer()
            Button {
              importing = true
            } label: {
              Image(systemName: "tray.and.arrow.down").frame(width: 28, height: 31)
            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("导入数据")
          }.padding(.top, 8).padding(.bottom, 16)
          VStack(spacing: 18) {
            Numbers(
              entries: [
                ("总距离 km", Fmt.km(total.km)), ("跑步次数", "\(total.count)"),
                ("平均配速 /km", Fmt.pace(total.seconds, total.km)),
              ], onDark: true)
            if let mostRecent = filtered.first {
              WeekRhythm(runs: filtered, latest: mostRecent.start)
            }
          }.padding(.vertical, 19).padding(.horizontal, 14).foregroundStyle(.white).background {
            ZStack {
              LinearGradient(
                colors: [Color(rgb: 0x0B332D), Color(rgb: 0x196754)], startPoint: .bottomLeading,
                endPoint: .topTrailing)
              ContourLines().opacity(0.56)
            }.clipShape(.rect(cornerRadius: 24))
          }.environment(\.colorScheme, .dark)
          HStack {
            Menu {
              ForEach(sources, id: \.self) { item in
                Button(item) { source = item }
              }
            } label: {
              Label(source, systemImage: "line.3.horizontal.decrease.circle")
            }
            Spacer()
            if store.demo { Text("示例数据").font(.caption).foregroundStyle(Color.sub) }
          }.padding(.vertical, 17)
          if filtered.isEmpty {
            ContentUnavailableView(
              "暂无跑步记录", systemImage: "figure.run", description: Text("点击右上角导入运动数据。"))
          }
          ForEach(filtered) { run in
            Button {
              selected = run
            } label: {
              RunRow(run: run).padding(.vertical, 12)
            }
            .buttonStyle(SpringButton())
            Divider().padding(.leading, 67)
          }
        }.padding(.horizontal, 18).frame(maxWidth: 600)
      }.background(Color.paper).toolbar(.hidden, for: .navigationBar)
        .onAppear { if store.previewFocus { selected = store.runs.first } }
        .sheet(isPresented: $importing) { ImportPanel() }
        .sheet(item: $selected) { run in RunDetail(run: run) }
        .onChange(of: store.demo) { source = "全部来源" }
    }
  }
}

struct Routes: View {
  var logs: [Run]
  @State private var map = false
  @State private var progress = 1.0
  @State private var playing = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    VStack(spacing: 12) {
      ZStack {
        if map {
          Map {
            ForEach(logs) { run in
              ForEach(run.segments.indices, id: \.self) { i in
                MapPolyline(
                  coordinates: run.segments[i].map { .init(latitude: $0.lat, longitude: $0.lon) }
                )
                .stroke(Color(rgb: 0x058666).opacity(0.8), lineWidth: 3)
              }
            }
          }.mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
        } else {
          LinearGradient(
            colors: [Color(rgb: 0x184A3F), Color(rgb: 0x0C2824)], startPoint: .topLeading,
            endPoint: .bottomTrailing)
          ContourLines().opacity(0.8)
          Canvas { ctx, s in
            var p = Path()
            for x in stride(from: 0.0, to: s.width, by: 24) {
              p.move(to: .init(x: x, y: 0))
              p.addLine(to: .init(x: x, y: s.height))
            }
            for y in stride(from: 0.0, to: s.height, by: 24) {
              p.move(to: .init(x: 0, y: y))
              p.addLine(to: .init(x: s.width, y: y))
            }
            ctx.stroke(p, with: .color(.white.opacity(0.065)), lineWidth: 0.7)
          }
          Trace(logs: Array(logs.reversed()), progress: progress, dark: true).padding(36).shadow(
            color: Color(rgb: 0x76FFD7).opacity(0.28), radius: 6)
          VStack {
            HStack {
              Label(
                "\(logs.count) 条轨迹",
                systemImage: "point.bottomleft.forward.to.point.topright.scurvepath"
              ).font(.caption.bold())
              Spacer()
              Image(systemName: "location.north.fill").font(.footnote)
            }
            Spacer()
          }.foregroundStyle(.white.opacity(0.87)).padding(18).allowsHitTesting(false)
        }
      }.frame(height: 320).clipShape(.rect(cornerRadius: 26))
      HStack {
        Button {
          playing = false
          progress = 1
          map.toggle()
        } label: {
          Label(
            map ? "轨迹图" : "显示地图",
            systemImage: map ? "point.topleft.down.to.point.bottomright.curvepath" : "map"
          )
          .font(.subheadline.bold()).padding(.vertical, 5)
        }.buttonStyle(.glass)
        if !map {
          Button {
            if progress >= 1 { progress = 0 }
            playing.toggle()
          } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 29, height: 32)
          }
          .buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf).buttonBorderShape(.circle)
          .accessibilityLabel(playing ? "暂停" : "回放")
          Slider(value: $progress, in: 0...1, onEditingChanged: { _ in playing = false })
            .accessibilityLabel("回放进度")
        }
      }
    }
    .task(id: playing) {
      guard playing else { return }
      while progress < 1 && !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(reduced ? 200 : 40)) } catch { return }
        progress = min(1, progress + (reduced ? 0.05 : 0.01))
      }
      playing = false
    }
  }
}

struct Atlas: View {
  @Environment(Store.self) var store
  @State private var period = 0
  var body: some View {
    let current = store.runs.filter { period == 0 || $0.start >= day(1 - period, from: store.now) }
    let paths = current.filter(\.hasPath)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          HStack {
            Text("跑步足迹").font(.largeTitle.bold())
            Spacer()
            if store.demo {
              Text("示例数据").font(.caption.bold()).foregroundStyle(Color.leaf).padding(8).background(
                Color.pale, in: .capsule)
            }
          }.padding(.top, 8)
          Picker("轨迹范围", selection: $period) {
            Text("全部").tag(0)
            Text("近 28 天").tag(28)
            Text("近 7 天").tag(7)
          }.pickerStyle(.segmented)
          if paths.isEmpty {
            ContentUnavailableView(
              "没有可绘制的路线", systemImage: "map", description: Text("导入含有 GPS 坐标的户外跑步记录后再试。"))
          } else {
            Routes(logs: paths).id(paths.map(\.id))
            Numbers(entries: [
              ("有轨迹的跑步", "\(paths.count) 次"), ("对应距离", Fmt.km(Totals(paths).km) + " km"),
              ("无轨迹", "\(current.count-paths.count) 次"),
            ]).panel()
            Text((store.demo ? "当前为示意路线。" : "") + "按记录时间逐条回放，播放速度与实际配速无关。切换到地图会载入 Apple 地图底图。")
              .font(.footnote).foregroundStyle(Color.sub)
          }
        }.padding(.horizontal, 18).frame(maxWidth: 600)
      }.background(Color.paper).toolbar(.hidden, for: .navigationBar)
    }
  }
}

struct RunDetail: View {
  @State private var original: Feed?
  @Environment(\.dismiss) var dismiss
  @Environment(Store.self) var store
  let run: Run
  var body: some View {
    let run = store.runs.first(where: { $0.id == self.run.id }) ?? self.run
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Text(
            Fmt.date(run.start, "yyyy年M月d日 HH:mm") + " · " + run.source
              + (store.demo ? " · 示例" : "")
          )
          .font(.subheadline).foregroundStyle(Color.sub)
          Numbers(entries: [
            ("距离 km", Fmt.km(run.km)), ("时长", Fmt.duration(run.seconds)), ("配速 /km", run.pace),
          ]).panel()
          if run.hasPath && store.profile.routes {
            Routes(logs: [run]).id(run.routeSource)
          }
          RunSensors(run: run)
          ShareLink(
            item:
              "\(store.demo ? "示例 · " : "")RunTrace  |  \(Fmt.km(run.km)) km · \(Fmt.duration(run.seconds)) · \(run.pace) /km"
          ) {
            Label("分享跑步摘要", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity).padding(
              9)
          }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
          Text("摘要仅包含距离、时长和配速。").font(.caption).foregroundStyle(Color.sub)
          if let source = store.originals(run).first {
            Button {
              original = source
            } label: {
              Label("原始 FIT · Strava", systemImage: "arrow.up.doc").frame(maxWidth: .infinity)
                .padding(8)
            }.buttonStyle(.glass)
              .sheet(item: $original) { f in OriginalShare(run: run, source: f) }
          }
        }.padding(18).frame(maxWidth: 600)
      }.background(Color.paper).navigationTitle(run.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() } }
    }
  }
}

struct WeekRhythm: View {
  let runs: [Run]
  let latest: Date
  var body: some View {
    let stop = day(1, from: latest)
    let begin = day(-28, from: stop)
    let groups = Dictionary(grouping: runs.filter { $0.start >= begin }) { day(from: $0.start) }
    let bars = (0..<28).map { i in Totals(groups[day(i, from: begin)] ?? []).km }
    let top = max(1, bars.max() ?? 0)
    VStack(spacing: 7) {
      HStack(alignment: .bottom, spacing: 4) {
        ForEach(0..<28, id: \.self) { i in
          let color = i == 27 ? Color.sun : Color(rgb: 0x94EDD0)
          Capsule().fill(bars[i] == 0 ? Color.white.opacity(0.22) : color).frame(
            height: 4 + 40 * bars[i] / top)
        }
      }.frame(height: 44, alignment: .bottom)
      HStack {
        Text(Fmt.date(begin, "M/d"))
        Spacer()
        Text("每日跑量 · km")
        Spacer()
        Text(Fmt.date(latest, "M/d"))
      }.font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.82))
    }.accessibilityElement(children: .combine)
  }
}
