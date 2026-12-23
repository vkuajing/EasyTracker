import SwiftUI
import simd

#if VERIFY
  private var testValues: [String: Any] = [:]
  let domain = "local.easytracker.test." + UUID().uuidString
#else
  let domain = Bundle.main.bundleIdentifier ?? "local.lester.EasyTracker.isolated"
#endif
let commands: [(String, KeyCombo)] = [
  ("框选截图", .init(keyCode: 21, modifiers: 1_441_792, key: "4")),
  ("复制", .init(keyCode: 8, modifiers: 1_048_576, key: "C")),
  ("粘贴", .init(keyCode: 9, modifiers: 1_048_576, key: "V")),
  ("全选", .init(keyCode: 0, modifiers: 1_048_576, key: "A")),
  ("回车", .returnKey), ("撤销", .init(keyCode: 6, modifiers: 1_048_576, key: "Z")),
  ("剪切", .init(keyCode: 7, modifiers: 1_048_576, key: "X")),
  ("查找", .init(keyCode: 3, modifiers: 1_048_576, key: "F")),
  ("聚焦搜索", .init(keyCode: 49, modifiers: 1_048_576, key: "Space")),
  ("取消", .init(keyCode: 53, modifiers: 0, key: "Esc")),
]
let rows = [
  ("tap", "轻点", "hand.tap"), ("double", "轻点两下", "hand.tap.fill"), ("up", "上滑", "arrow.up"),
  ("down", "下滑", "arrow.down"), ("left", "左滑", "arrow.left"), ("right", "右滑", "arrow.right"),
  ("hold", "长按", "hand.point.up.left"), ("upLeft", "左上滑", "arrow.up.left"),
  ("upRight", "右上滑", "arrow.up.right"), ("downLeft", "左下滑", "arrow.down.left"),
  ("downRight", "右下滑", "arrow.down.right"),
]
let names = ["", "", "双指", "三指", "四指", "五指"]
struct Slot: Identifiable, Equatable {
  let n: Int, m: String
  init(_ n: Int, _ m: String) {
    self.n = n
    self.m = m
  }
  var id: String { "\(n)-\(m)" }
  var title: String { names[n] + (rows.first { $0.0 == m }?.1 ?? m) }
  var trigger: Trigger? {
    guard n >= 3, let motion = Motion(rawValue: m) else { return nil }
    return Trigger(fingers: n, motion: motion)
  }
}
func readPref(_ d: String, _ k: String) -> Any? {
  #if VERIFY
  return d == domain ? testValues[k] : nil
  #else
  return CFPreferencesCopyAppValue(k as CFString, d as CFString)
  #endif
}
func savePref(_ key: String, _ value: Any?) {
  #if VERIFY
  testValues[key] = value
  #else
  CFPreferencesSetAppValue(key as CFString, value as CFPropertyList?, domain as CFString)
  #endif
}
func native() -> [String: String] {
  let domains = [
    "com.apple.driver.AppleBluetoothMultitouch.trackpad", "com.apple.AppleMultitouchTrackpad",
  ]
  var r = [String: String]()
  func on(_ k: String) -> Bool {
    domains.compactMap { (readPref($0, k) as? NSNumber)?.intValue }.first.map { $0 > 0 } ?? false
  }
  if on("TrackpadRightClick") { r["2-tap"] = "辅助点按" }
  if on("TrackpadTwoFingerDoubleTapGesture") { r["2-double"] = "智能缩放" }
  if on("TrackpadScroll") {
    r["2-up"] = "向上滚动"
    r["2-down"] = "向下滚动"
  }
  if on("TrackpadHorizScroll") {
    r["2-left"] = "翻页 / 横滚"
    r["2-right"] = "翻页 / 横滚"
  }
  if on("TrackpadThreeFingerTapGesture") { r["3-tap"] = "查询" }
  let dock = "com.apple.dock"
  for (n, f) in [(3, "Three"), (4, "Four")] {
    if on("Trackpad\(f)FingerVertSwipeGesture") {
      if readPref(dock, "showMissionControlGestureEnabled") as? Bool != false {
        r["\(n)-up"] = "调度中心"
      }
      if readPref(dock, "showAppExposeGestureEnabled") as? Bool == true { r["\(n)-down"] = "应用窗口" }
    }
    if on("Trackpad\(f)FingerHorizSwipeGesture") {
      r["\(n)-left"] = "切换桌面"
      r["\(n)-right"] = "切换桌面"
    }
  }
  return r
}
@MainActor final class Panel: ObservableObject {
  static let shared = Panel()
  @Published var maps = [Mapping]()
  @Published var system = [String: String]()
  @Published var locks =
    UserDefaults.standard.dictionary(forKey: "locks") as? [String: String] ?? [:]
  {
    didSet { UserDefaults.standard.set(locks, forKey: "locks") }
  }
  @Published var status = ""
  @Published var latest: Slot?
  @Published var highlight: Slot?
  @Published var watching = false
  @Published var busy = false
  @Published var running = false
  var base: Data?
  var minimum = 0.08
  static func threshold(_ raw: Double) -> Double {
    raw.isFinite && (0.045...0.6).contains(raw) ? raw : 0.08
  }
  static let invalid = "配置无效，已停止手势和编辑"
  func reload() {
    guard !busy else { return }
    #if !VERIFY
    for d in [
      domain, "com.apple.dock", "com.apple.driver.AppleBluetoothMultitouch.trackpad",
      "com.apple.AppleMultitouchTrackpad",
    ] { CFPreferencesAppSynchronize(d as CFString) }
    #endif
    let current = native()
    if current != system { system = current }
    minimum = Self.threshold(readPref(domain, "minTapDuration") as? Double ?? 0.08)
    guard let b = readPref(domain, "mappings") as? Data,
      let a = try? JSONDecoder().decode([Mapping].self, from: b),
      a.allSatisfy({ (3...5).contains($0.trigger.fingers) }),
      Set(a.filter(\.enabled).map(\.trigger)).count == a.filter(\.enabled).count
    else {
      base = nil
      maps = []
      stopService()
      status = Self.invalid
      return
    }
    base = b
    if maps != a { maps = a }
    if status == Self.invalid { status = "" }
    refreshPermission()
  }
  func binding(_ s: Slot) -> Mapping? { maps.first { $0.enabled && $0.trigger == s.trigger } }
  func change(_ s: Slot, _ combo: KeyCombo?) async {
    guard !busy, let trigger = s.trigger, let b = base, locks[s.id] == nil else { return }
    reload()
    guard base != nil else { return }
    guard b == base, combo == nil || system[s.id] == nil else {
      status = "设置已变化，请重新核对"
      return
    }
    var updated = maps.filter { !($0.trigger == trigger && $0.enabled) }
    if let combo { updated.append(Mapping(trigger: trigger, action: .key(combo))) }
    guard let data = try? JSONEncoder().encode(updated) else { return }
    busy = true
    status = "正在应用…"
    defer {
      busy = false
      reload()
    }
    do {
      #if VERIFY
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
      #else
        let folder = FileManager.default.urls(
          for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
            domain)
      #endif
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try b.write(to: folder.appendingPathComponent("previous.json"), options: .atomic)
      #if !VERIFY
      CFPreferencesAppSynchronize(domain as CFString)
      #endif
      if (readPref(domain, "mappings") as? Data) == b {
        savePref("mappings", data)
        #if !VERIFY
        CFPreferencesAppSynchronize(domain as CFString)
        #endif
      }
      status = (readPref(domain, "mappings") as? Data) == data ? "已更新 · " + s.title : "设置已变化，请核对"
    } catch { status = "更新失败 · " + error.localizedDescription }
  }
  @Published var paused = false
  @Published var trusted = false
  @Published var filterReady = false
  @Published private var noDevices = false
  var deviceTitle: String {
    if base == nil { return "请检查手势配置" }
    if !trusted { return "等待辅助功能授权" }
    if paused { return "手势已暂停" }
    if sleeping { return "等待唤醒" }
    if watching { return "最近识别 · " + (latest?.title ?? "等待手势") }
    return noDevices ? "触控板未连接" : "触控板服务未就绪"
  }
  private var sleeping = false
  private var retry = RetryDelay()
  private var started = false
  @Published var polling = true
  @Published var filterEnabled = true
  private(set) var checks = 0
  private(set) var healthChecks = 0
  private var checking = false
  func poll() {
    guard polling, !paused else { return }
    refreshPermission()
  }
  func refreshPermission() {
    #if !VERIFY
    guard started, !sleeping, !checking else { return }
    checking = true
    defer { checking = false }
    checks += 1
    checkService(allowed: AXIsProcessTrusted(), now: ProcessInfo.processInfo.systemUptime)
    #endif
  }

  func checkService(allowed: Bool, now: Double) {
    if trusted != allowed {
      trusted = allowed
      retry = RetryDelay()
    }

    let wanted = trusted && !paused && !sleeping && base != nil
    if wanted && watching { healthChecks += 1 }
    if !wanted || (watching && !Multitouch.healthy()) {
      stopService()
    }
    if wanted && !watching && retry.due(now) {
      if Multitouch.start() {
        watching = true
        retry.succeeded(now)
      } else {
        retry.failed(now)
      }
    }
    let missing = wanted && !watching && Multitouch.emptyList
    if noDevices != missing { noDevices = missing }
    if watching { retry.succeeded(now) }
    if running != watching { running = watching }
    ScrollGuard.shared.update(self, now: now)
  }
  private func stopService() {
    if running { running = false }
    ScrollGuard.shared.stop(self)
    if watching {
      Multitouch.stop()
      watching = false
    }
  }
  func suspend() {
    sleeping = true
    stopService()
  }
  func reconnect() {
    stopService()
    retry = RetryDelay()
    refreshPermission()
  }
  func wake() {
    guard sleeping else { return }
    sleeping = false
    reconnect()
  }
  func begin() {
    if readPref(domain, "mappings") == nil,
      let file = Bundle.main.url(forResource: "InitialMappings", withExtension: "json"),
      let data = try? Data(contentsOf: file),
      (try? JSONDecoder().decode([Mapping].self, from: data)) != nil
    {
      savePref("mappings", data)
      savePref("minTapDuration", 0.08)
      #if !VERIFY
      CFPreferencesAppSynchronize(domain as CFString)
      #endif
    }
    started = true
    reload()
  }
  func executable(_ s: Slot) -> Mapping? {
    guard running, !busy, system[s.id] == nil, locks[s.id] == nil else { return nil }
    return binding(s)
  }
  var flash: Task<Void, Never>?
  func observe(_ slot: Slot) {
    guard slot.n >= 3 else { return }
    if latest != slot { latest = slot }
    highlight = slot
    flash?.cancel()
    flash = Task {
      try? await Task.sleep(for: .milliseconds(850))
      if !Task.isCancelled { highlight = nil }
    }
  }
}
