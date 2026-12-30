import CoreBluetooth
import SwiftUI

struct RecoveryNumbers: View {
  let result: PostRun
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("跑后心率恢复").font(.subheadline.bold())
      Numbers(entries: [
        ("结束时", "\(result.finish)"), ("1 分钟", result.change(result.drop1)),
        ("2 分钟", result.change(result.drop2)),
      ])
      Text("单位为次/分。与结束前 10 秒内的最后一次采样比较，各取目标时刻前后 10 秒内最近的读数。").font(.caption).foregroundStyle(
        Color.sub)
    }
  }
}

struct ZoneSettings: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var values = ["", "", "", ""]
  var body: some View {
    let limits = ZoneLimits(edges: values.compactMap(Int.init))
    NavigationStack {
      Form {
        Section {
          ForEach(0..<4, id: \.self) { index in
            HStack {
              Text("Z\(index+2) 起点")
              Spacer()
              TextField("次/分", text: $values[index]).keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .accessibilityIdentifier("zone\(index+2)")
            }
          }
        } header: {
          Text("个人心率区间")
        } footer: {
          Text("按手表或教练给出的区间填入 4 个递增的下限，单位为次/分。低于 Z2 起点归入 Z1。有效范围 26–250。")
        }
        if store.profile.heartZones != nil {
          Button("取消区间划分") {
            store.change { $0.heartZones = nil }
            dismiss()
          }
        }
      }.navigationTitle("心率区间").navigationBarTitleDisplayMode(.inline)
        .onAppear {
          if let old = store.profile.heartZones, old.valid { values = old.edges.map { String($0) } }
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("保存") {
              store.change { $0.heartZones = limits }
              dismiss()
            }.disabled(!limits.valid)
          }
        }
    }
  }
}

struct TrainingPulse: View {
  @Environment(Store.self) private var store
  let signal: PulseSeries
  var workout = true
  @State private var edit = false
  private var palette: [Color] { [.teal, .green, .yellow, .orange, .pink] }
  var body: some View {
    VStack(alignment: .leading, spacing: 11) {
      Divider()
      HStack {
        Text("心率区间").font(.subheadline.bold())
        Spacer()
        Button("设置") { edit = true }.font(.footnote.bold())
      }
      if let limits = store.profile.heartZones, let counts = limits.shares(signal) {
        ForEach(0..<5, id: \.self) { index in
          let part = Double(counts[index]) / Double(max(signal.count, 1))
          HStack(spacing: 10) {
            Text("Z\(index+1)").bold()
            Text(range(index, limits.edges)).frame(width: 78, alignment: .trailing)
            ProgressView(value: part).tint(palette[index])
            Text("\(Int((100*part).rounded()))%").frame(width: 42, alignment: .trailing)
          }.font(.caption.monospacedDigit()).accessibilityElement(children: .combine)
        }
        Text("按有效采样次数计算占比，采样间隔会影响分布。").font(.caption).foregroundStyle(Color.sub)
      } else {
        Text(signal.histogram == nil ? "旧版记录需补取逐点心率后查看区间。" : "设置手表上的 4 个区间分界值，查看 Z1 至 Z5 的采样占比。")
          .font(.footnote).foregroundStyle(Color.sub)
      }
      if workout {
        Divider()
        Text("心率漂移").font(.subheadline.bold())
        if let drift = signal.drift {
          Text(drift.description).font(.footnote)
          Text("对比前后半段的速度与心率比值。坡度、天气和停顿都可能影响结果。").font(.caption).foregroundStyle(Color.sub)
        } else {
          Text("需要至少 20 分钟的时间、距离与心率采样，且两半程速度相近、采样充分。").font(.footnote).foregroundStyle(Color.sub)
        }
        if let recovery = signal.postRun {
          Divider()
          RecoveryNumbers(result: recovery)
        } else {
          Text("跑后心率不足时，可在心率带页记录恢复，或读取当天心率寻找结束后的样本。").font(.caption).foregroundStyle(Color.sub)
        }
      }
    }.sheet(isPresented: $edit) { ZoneSettings() }
  }
  private func range(_ index: Int, _ edges: [Int]) -> String {
    if index == 0 { return "< \(edges[0])" }
    if index == 4 { return "≥ \(edges[3])" }
    return "\(edges[index-1])–\(edges[index]-1)"
  }
}

struct StrapPanel: View {
  @Environment(Store.self) private var store
  let strap: ChestStrap
  @State private var saved = false
  @State private var discard = false
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Label(strap.name, systemImage: "waveform.path.ecg").font(.headline)
      if strap.phase == .live {
        live
      } else {
        Text(strap.message).font(.subheadline)
        if strap.phase == .scanning || strap.phase == .connecting { ProgressView() }
      }
      ForEach(strap.found, id: \.identifier) { device in
        Button {
          strap.connect(device)
        } label: {
          HStack {
            Text(device.name ?? "心率带")
            Text(String(device.identifier.uuidString.suffix(4))).font(.caption)
            Spacer()
            Text("连接")
          }.frame(minHeight: 35)
        }
      }
      if strap.active {
        Button(strap.phase == .live ? "结束并断开" : "停止连接") { strap.stop() }.buttonStyle(.bordered)
      } else if let summary = strap.summary {
        review(summary)
        Button("保存到本机") {
          var p = store.personal
          p.straps = Array(([summary] + (p.straps ?? [])).prefix(20))
          if store.save(p) {
            strap.reset()
            saved = true
          }
        }.buttonStyle(.borderedProminent).disabled(
          store.busy || store.locked || store.demo || store.tempMode)
        Button("放弃本次记录", role: .destructive) { discard = true }
          .confirmationDialog("放弃本次未保存的记录？", isPresented: $discard, titleVisibility: .visible) {
            Button("确认放弃", role: .destructive) { strap.reset() }
          }
      } else {
        Button {
          saved = false
          strap.scan()
        } label: {
          Label("扫描心率带", systemImage: "dot.radiowaves.left.and.right").frame(
            maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.glassProminent).foregroundStyle(Color.onLeaf)
          .disabled(store.demo || store.tempMode || store.locked).accessibilityIdentifier(
            "scanStrap")
        if store.demo { Text("切换到我的记录后才会开启蓝牙扫描。").font(.footnote).foregroundStyle(Color.sub) }
        if saved { Label("已保存到本机", systemImage: "checkmark.circle").font(.footnote) }
      }
      Text("支持标准蓝牙心率服务。仅支持 ANT+ 的设备请先连接手表，再同步跑步。设备广播需保持开启。").font(.caption).foregroundStyle(
        Color.sub)
    }.panel(17)
    Text("连接后自动记录。锁屏期间系统允许时继续接收，关闭页面即断开。保存后只在本机保留最近 20 次摘要与精简曲线，不计入跑量，不转发。").font(.caption)
      .foregroundStyle(Color.sub)
    if let history = store.profile.straps, !history.isEmpty {
      VStack(alignment: .leading, spacing: 15) {
        Text("心率带记录").font(.headline)
        ForEach(history) { item in
          DisclosureGroup(Fmt.date(item.start) + " · " + Fmt.duration(item.seconds)) {
            review(item).padding(.top, 12)
          }.font(.subheadline)
        }
      }.panel(17)
    }
  }
  private var live: some View {
    TimelineView(.periodic(from: .now, by: 1)) { tick in
      let rate = strap.current(tick.date)
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .lastTextBaseline) {
          Text(rate.map { String($0) } ?? "—").font(
            .system(size: 56, weight: .bold, design: .rounded)
          ).monospacedDigit()
          Text("次/分").font(.subheadline)
        }.foregroundStyle(Color.tone(0xBC3E50, 0xFF8999))
        if let s = strap.livePlot, s.count > 1 { PulsePlot(data: s).frame(height: 115) }
        Text(rate == nil && strap.last != nil ? "10 秒未收到新心率，请检查佩戴与连接。" : strap.message).font(
          .footnote)
        if let end = strap.finish {
          Text("恢复采样剩余 \(max(0,130-Int(tick.date.timeIntervalSince(end)))) 秒").monospacedDigit()
        } else {
          Button("标记跑步结束，记录恢复") { strap.markFinish() }.buttonStyle(.borderedProminent).disabled(
            rate == nil)
          Text("标记后继续佩戴 2 分 10 秒，记录第 1 和第 2 分钟心率变化。").font(.caption).foregroundStyle(Color.sub)
        }
      }
    }
  }
  private func review(_ item: StrapSummary) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Numbers(entries: [
        ("时长", Fmt.duration(item.seconds)), ("平均", "\(item.signal.average)"),
        ("峰值", "\(item.signal.maxBPM)"),
      ])
      if item.signal.count > 1 { PulsePlot(data: item.signal).frame(height: 98) }
      if let recovery = item.recovery {
        RecoveryNumbers(result: recovery)
      } else {
        Text("未标记结束时间或缺少跑后采样。").font(.caption).foregroundStyle(Color.sub)
      }
      TrainingPulse(signal: item.signal, workout: false)
    }
  }
}
