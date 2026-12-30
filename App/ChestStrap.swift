import CoreBluetooth
import SwiftUI

@MainActor @Observable
final class ChestStrap: NSObject, @MainActor CBCentralManagerDelegate,
  @MainActor CBPeripheralDelegate
{
  enum Phase { case idle, scanning, connecting, live, ended }
  private let service = CBUUID(string: "180D")
  private let characteristic = CBUUID(string: "2A37")
  private var manager: CBCentralManager?
  private var sensor: CBPeripheral?
  private var deadline: Task<Void, Never>?
  private var requested = false
  private(set) var found = [CBPeripheral]()
  private(set) var phase = Phase.idle
  private(set) var message = "佩戴并唤醒心率带，把它放在 iPhone 附近。"
  private(set) var finish: Date?
  private(set) var last: Beat?
  private(set) var summary: StrapSummary?
  @ObservationIgnored private var samples = [Beat]()
  var active: Bool { phase == .scanning || phase == .connecting || phase == .live }
  var name: String { sensor?.name ?? "蓝牙心率带" }
  var livePlot: PulseSeries? {
    guard last != nil else { return nil }
    return PulseSeries(samples.suffix(90).map(\.bpm))
  }
  func current(_ now: Date) -> Int? {
    guard let last, now.timeIntervalSince(last.time) <= 10, phase == .live else { return nil }
    return last.bpm
  }
  func scan() {
    guard !active, summary == nil else { return }
    found.removeAll()
    phase = .scanning
    requested = true
    message = "正在准备蓝牙…"
    if let manager {
      centralManagerDidUpdateState(manager)
    } else {
      manager = CBCentralManager(delegate: self, queue: .main)
    }
  }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard requested || active else { return }
    switch central.state {
    case .poweredOn:
      guard requested else { return }
      requested = false
      message = "正在寻找附近的蓝牙心率带…"
      let known = central.retrieveConnectedPeripherals(withServices: [service])
      found = known
      central.scanForPeripherals(withServices: [service])
      timeout(20)
    case .unknown: break
    case .unauthorized: stop("请在系统设置里允许跑迹使用蓝牙。")
    case .poweredOff: stop("蓝牙已关闭，请开启后重新扫描。")
    case .resetting: stop("蓝牙已重置，请稍后重试。")
    default: stop("当前设备不支持蓝牙低功耗心率服务。")
    }
  }
  private func timeout(_ seconds: Int) {
    deadline?.cancel()
    deadline = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
      guard let self else { return }
      if self.phase == .scanning {
        self.manager?.stopScan()
        self.phase = .idle
        self.message = self.found.isEmpty ? "没有发现心率带。请检查佩戴状态、蓝牙广播和连接占用。" : "扫描结束，选择要连接的心率带。"
      } else if self.phase == .connecting {
        self.stop("连接超时，请确认心率带未被其他设备占用。")
      }
    }
  }
  func centralManager(
    _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber
  ) {
    guard phase == .scanning, !found.contains(where: { $0.identifier == peripheral.identifier })
    else { return }
    found.append(peripheral)
  }
  func connect(_ device: CBPeripheral) {
    guard let manager, manager.state == .poweredOn, phase == .scanning || phase == .idle,
      found.contains(where: { $0.identifier == device.identifier })
    else { return }
    manager.stopScan()
    sensor = device
    found.removeAll()
    phase = .connecting
    message = "正在连接 " + name
    device.delegate = self
    manager.connect(device)
    timeout(18)
  }
  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard peripheral === sensor, phase == .connecting else { return }
    peripheral.discoverServices([service])
  }
  func centralManager(
    _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
  ) {
    if peripheral === sensor { stop("连接失败，请重新扫描。") }
  }
  func centralManager(
    _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
  ) {
    if peripheral === sensor { stop("心率带连接已中断。") }
  }
  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard peripheral === sensor else { return }
    guard error == nil, let hr = peripheral.services?.first(where: { $0.uuid == service }) else {
      stop("没有找到标准蓝牙心率服务。")
      return
    }
    peripheral.discoverCharacteristics([characteristic], for: hr)
  }
  func peripheral(
    _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
  ) {
    guard peripheral === sensor else { return }
    guard error == nil,
      let ch = service.characteristics?.first(where: { $0.uuid == characteristic }),
      ch.properties.contains(.notify)
    else {
      stop("心率带不支持标准心率通知。")
      return
    }
    peripheral.setNotifyValue(true, for: ch)
  }
  func peripheral(
    _ peripheral: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?
  ) {
    guard peripheral === sensor, ch.uuid == characteristic else { return }
    guard error == nil, ch.isNotifying else {
      stop("无法订阅心率，请重新连接。")
      return
    }
    deadline?.cancel()
    phase = .live
    message = "已连接，等待心率数据。"
  }
  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?)
  {
    guard peripheral === sensor, ch.uuid == characteristic, phase == .live else { return }
    guard error == nil, let data = ch.value else {
      last = nil
      message = "信号中断，等待心率数据。"
      return
    }
    let now = Date.now
    if let finish, now.timeIntervalSince(finish) > 130 {
      stop("恢复记录结束。")
      return
    }
    switch HeartPacket.decode(data) {
    case .noContact:
      last = nil
      message = "接触不良，请检查心率带佩戴。"
    case .invalid:
      last = nil
      message = "暂未收到有效心率。"
    case .rate(let bpm):
      if let recent = samples.last, now.timeIntervalSince(recent.time) < 0.5 { return }
      let beat = Beat(time: now, bpm: bpm)
      samples.append(beat)
      last = beat
      message = finish == nil ? "正在记录" : "正在采集恢复心率"
      if samples.count >= 86400 { stop("已达到单次采样上限。") }
    }
  }
  func markFinish() {
    guard phase == .live, finish == nil, current(.now) != nil else { return }
    finish = Date()
    message = "正在采集恢复心率"
    deadline = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(130)) } catch { return }
      self?.stop("恢复记录结束。")
    }
  }
  func stop(_ status: String = "已停止连接。") {
    deadline?.cancel()
    requested = false
    if manager?.state == .poweredOn {
      if manager?.isScanning == true { manager?.stopScan() }
      if let sensor {
        sensor.delegate = nil
        manager?.cancelPeripheralConnection(sensor)
      }
    }
    sensor = nil
    found.removeAll()
    message = status
    if let first = samples.first, let latest = samples.last {
      let end = finish ?? latest.time
      if let signal = PulseSeries(samples.prefix(while: { $0.time <= end }).map(\.bpm)) {
        summary = StrapSummary(
          start: first.time, seconds: max(0, Int(end.timeIntervalSince(first.time))),
          signal: signal, recovery: finish.flatMap { PostRun(at: $0, samples: samples) })
      }
    }
    phase = summary == nil ? .idle : .ended
    last = nil
    samples.removeAll()
    finish = nil
  }
  func reset() {
    guard !active else { return }
    summary = nil
    phase = .idle
    message = "可再次扫描并连接心率带。"
  }
}
