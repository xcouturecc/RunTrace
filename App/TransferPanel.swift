import SwiftUI

struct TransferPanel: View {
  @Environment(Store.self) var store
  @Environment(\.accessibilityReduceMotion) var reduced
  var connect: (Feed) -> Void
  @State private var from = Feed.corosCN
  @State private var to = Feed.health
  @State private var days = 30
  @State private var preview = false
  @State private var enabling = false
  @State private var note: String?
  var route: Transfer { Transfer(from: from, to: to) }
  var on: Bool { store.personal.rules?.contains(where: { $0.route == route }) == true }
  var runs: [Run] {
    guard store.ready(route) else { return [] }
    return route.pending(store.personal.runs, since: days == 0 ? .distantPast : day(1 - days))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 6) {
        endpoint(from, choices: Feed.allCases, label: "从") { selected in
          if selected == to { to = selected == .health ? .intervals : .health }
          from = selected
        }
        if Transfer.targets.contains(from) {
          Button {
            let old = from
            from = to
            to = old
          } label: {
            Image(systemName: "arrow.left.arrow.right").frame(width: 32, height: 36)
          }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("交换方向")
        } else {
          Image(systemName: "arrow.right").font(.title3.bold()).foregroundStyle(Color.sub).frame(
            width: 42)
        }
        endpoint(to, choices: Transfer.targets, label: "写入") { selected in
          if selected == from { from = to }
          to = selected
        }
      }.panel(12)
      Text("点击平台切换方向。仅写入跑步时间、时长和距离，不传路线、心率或自定义标题。").font(.footnote).foregroundStyle(Color.sub)
      if let missing = [from, to].first(where: { store.connection($0) == nil }) {
        Button {
          connect(missing)
        } label: {
          Text("连接" + missing.name).font(.headline).frame(maxWidth: .infinity, minHeight: 36)
        }.accessibilityLabel(Text("连接" + missing.name)).buttonStyle(.glassProminent)
          .foregroundStyle(Color.onLeaf)
      } else if store.demo {
        Button("切换到我的记录") { store.toggleDemo() }.buttonStyle(.glass)
      } else {
        VStack(alignment: .leading, spacing: 14) {
          Toggle(
            "自动转同步新跑步",
            isOn: Binding(
              get: { on },
              set: { flag in
                if flag {
                  enabling = true
                } else {
                  store.disable(route)
                  note = nil
                }
              }))
          Text("只处理开启后开始的跑步。同步来源时执行，关闭后不再写入。").font(.caption).foregroundStyle(Color.sub)
          Divider()
          Picker("补传范围", selection: $days) {
            Text("7 天").tag(7)
            Text("30 天").tag(30)
            Text("90 天").tag(90)
            Text("全部").tag(0)
          }.pickerStyle(.segmented)
          Button {
            preview = true
          } label: {
            Text(runs.isEmpty ? "暂无待传跑步" : "预览 \(runs.count) 次跑步").frame(
              maxWidth: .infinity, minHeight: 34)
          }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf).disabled(runs.isEmpty)
        }.panel()
      }
      if let note { Text(note).font(.footnote).foregroundStyle(Color.sub) }
      if !store.demo, let rules = store.personal.rules, !rules.isEmpty {
        Text("已开启的方向").font(.headline)
        ForEach(rules) { rule in
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text(rule.route.name).font(.subheadline.bold())
              Text(rule.status ?? "等待新的跑步").font(.caption).foregroundStyle(
                rule.failed ? Color.orange : Color.sub)
            }
            Spacer()
            Button("关闭") {
              store.disable(rule.route)
              note = nil
            }.font(.footnote)
          }.panel(14)
        }
      }
      VStack(alignment: .leading, spacing: 9) {
        Label("发送原始 FIT 到 Strava", systemImage: "arrow.up.doc").font(.subheadline.bold())
        Text("打开一条佳明或高驰跑步记录，在详情页单独授权发送。原始文件可能含精确轨迹和心率。").font(.footnote).foregroundStyle(Color.sub)
      }.panel(16)
      Text("Apple 健康和 Intervals.icu 可互传。佳明、高驰与 running_page 可作为来源，不能写回。平台未授权读取时，可能无法识别已有记录。").font(
        .footnote
      ).foregroundStyle(Color.sub)
    }
    .animation(reduced ? nil : .snappy, value: route)
    .onChange(of: route) { note = nil }
    .confirmationDialog(
      "今后自动将新跑步从\(from.name)写入\(to.name)？", isPresented: $enabling, titleVisibility: .visible
    ) {
      Button("确认开启") { Task { note = await store.startTransfer(route, ids: [], enable: true) } }
    }
    .sheet(isPresented: $preview) {
      TransferPreview(route: route, items: Array(runs.prefix(30)), total: runs.count)
    }
  }
  func endpoint(_ f: Feed, choices: [Feed], label: String, set: @escaping (Feed) -> Void)
    -> some View
  {
    Menu {
      ForEach(choices) { source in Button(source.name) { set(source) } }
    } label: {
      VStack(spacing: 9) {
        Text(label).font(.caption).foregroundStyle(Color.sub)
        FeedMark(source: f)
        HStack(spacing: 3) {
          Text(f.name).font(.subheadline.bold()).minimumScaleFactor(0.65).lineLimit(1)
          if choices.count > 1 { Image(systemName: "chevron.down").font(.caption2) }
        }
      }.padding(.vertical, 6).frame(maxWidth: .infinity).contentShape(.rect)
    }.disabled(choices.count < 2)
  }
}

struct TransferPreview: View {
  @Environment(Store.self) var store
  @Environment(\.dismiss) var dismiss
  let route: Transfer
  let items: [Run]
  let total: Int
  @State private var ignored = Set<UUID>()
  @State private var confirm = false
  @State private var result: String?
  var body: some View {
    NavigationStack {
      List {
        Section {
          Text(route.name).font(.headline)
          Text("仅发送开始时间、时长和距离。将跳过目标端可识别的重复记录。每批最多 30 次，本次显示 \(items.count) / \(total) 次。").font(
            .footnote)
        }
        if store.busy {
          ProgressView("正在核对并写入…")
        } else if let result {
          Text(result)
        } else {
          ForEach(items) { run in
            Button {
              if !ignored.insert(run.id).inserted { ignored.remove(run.id) }
            } label: {
              HStack {
                Image(systemName: ignored.contains(run.id) ? "circle" : "checkmark.circle.fill")
                Text(Fmt.date(run.start, "yyyy/M/d HH:mm"))
                Spacer()
                Text(Fmt.km(run.km) + " km")
              }.font(.subheadline)
            }
          }
        }
      }.navigationTitle("确认跑步记录").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("完成") { dismiss() }.disabled(store.busy) }
        .safeAreaInset(edge: .bottom) {
          if result == nil && !store.busy {
            Button("写入 \(items.count-ignored.count) 次") { confirm = true }
              .buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf).padding().disabled(
                ignored.count == items.count)
          }
        }
        .confirmationDialog(
          "确认写入\(route.to.name)？已写入的跑步需在目标平台删除。", isPresented: $confirm, titleVisibility: .visible
        ) {
          Button("确认写入") {
            let ids = items.map(\.id).filter { !ignored.contains($0) }
            Task { result = await store.startTransfer(route, ids: ids, enable: false) }
          }
        }.interactiveDismissDisabled(store.busy)
    }
  }
}
