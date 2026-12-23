import ServiceManagement
import SwiftUI

let blue = Color(red: 0.13, green: 0.43, blue: 0.92)
let teal = Color(red: 0, green: 0.58, blue: 0.49)
let amber = Color.orange
let muted = Color.primary.opacity(0.055)
func settings() {
  if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
    NSWorkspace.shared.open(url)
  }
}
struct Edit: View {
  @ObservedObject var p: Panel
  let slot: Slot
  @State private var note = ""
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(slot.title).font(.title3.bold())
      if let value = p.system[slot.id] {
        Label("系统 · " + value, systemImage: "lock.fill")
        Text("请在系统设置中调整，返回后自动刷新。").foregroundStyle(.secondary)
        Button("打开触控板设置") {
          dismiss()
          settings()
        }
      }
      if p.locks[slot.id] != nil {
        Text("手动锁定 · " + (p.locks[slot.id] ?? ""))
        Button("解除手动锁定") {
          p.locks[slot.id] = nil
          dismiss()
        }
      } else {
        if p.system[slot.id] == nil, slot.trigger != nil, p.base != nil {
          Text("选择快捷键后立即生效。").font(.callout).foregroundStyle(.secondary)
          LazyVGrid(columns: [GridItem(.fixed(134)), GridItem(.fixed(134))]) {
            ForEach(commands.indices, id: \.self) { i in
              Button {
                let key = commands[i].1
                dismiss()
                Task { await p.change(slot, key) }
              } label: {
                HStack {
                  Text(commands[i].0)
                  Spacer()
                  Text(commands[i].1.label).font(.caption).foregroundStyle(.secondary)
                }.padding(3)
              }
            }
          }
        } else if slot.trigger == nil && p.system[slot.id] == nil {
          Text("此手势仅支持标注，可在此记录其他工具或系统的用途。").foregroundStyle(.secondary)
        }
        if p.binding(slot) != nil {
          Button("取消快捷键", role: .destructive) {
            dismiss()
            Task { await p.change(slot, nil) }
          }
        } else if p.system[slot.id] == nil {
          Divider()
          Text("手动标注原生用途").bold()
          TextField("例如：显示桌面", text: $note)
          HStack {
            Menu("常用标注") {
              ForEach(["调度中心", "切换桌面", "应用窗口", "显示桌面", "查询", "系统保留"], id: \.self) { item in
                Button(item) { note = item }
              }
            }
            Button("锁定") {
              p.locks[slot.id] = String(note.prefix(24))
              dismiss()
            }.disabled(note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
          Text("仅保护此处的编辑，不会更改系统手势。").font(.caption).foregroundStyle(.secondary)
        }
      }
    }.padding(18).frame(width: 328)
      .onExitCommand { dismiss() }
      .background(Color.clear.contentShape(Rectangle()).onTapGesture { dismiss() })
  }
}
struct Cell: View {
  @ObservedObject var p: Panel
  let s: Slot
  @State private var hover = false
  @State private var editing = false
  var body: some View {
    let a = p.binding(s)
    let native = p.system[s.id]
    let lock = p.locks[s.id]
    let conflict = a != nil && (native != nil || lock != nil)
    let tint: Color = conflict ? .red : a != nil ? blue : lock != nil ? amber : .secondary
    let hot = p.highlight == s
    Button {
      editing = true
    } label: {
      HStack(spacing: 6) {
        if let a {
          if case .key(let k) = a.action {
            Text(
              commands.first { $0.1.keyCode == k.keyCode && $0.1.modifiers == k.modifiers }?.0
                ?? "快捷键"
            ).fontWeight(.semibold)
            Text(k.label).font(.caption.monospaced())
          } else {
            Text(a.summary)
          }
          if conflict { Image(systemName: "exclamationmark.triangle.fill") }
        } else if let desc = lock ?? native {
          Image(systemName: "lock.fill").font(.caption2)
          Text(desc)
        } else if s.trigger == nil {
          Text("仅标注").font(.caption).opacity(0.65)
        } else {
          Image(systemName: "plus").font(.system(size: 14, weight: .medium))
        }
      }.lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(hot ? Color.white : tint)
        .frame(maxWidth: .infinity, minHeight: 49)
        .background(
          hot
            ? teal
            : a != nil || lock != nil
              ? tint.opacity(0.115) : native != nil ? muted : Color.primary.opacity(0.018),
          in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 10).strokeBorder(
            hover ? blue : tint.opacity(a != nil ? 0.2 : 0.11), lineWidth: hover ? 1.5 : 1)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hover = $0 }.popover(isPresented: $editing) {
      Edit(p: p, slot: s)
    }
    .accessibilityLabel(
      s.title + " · " + (a?.summary ?? lock ?? native ?? (s.trigger == nil ? "仅标注" : "添加")))
  }
}
struct Board: View {
  @StateObject var p = Panel.shared
  @State private var more = false
  @Environment(\.scenePhase) var phase
  @Environment(\.dismissWindow) private var dismissWindow
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
        VStack(alignment: .leading, spacing: 3) {
          Text("Easy Tracker").font(.system(size: 23, weight: .bold, design: .rounded))
          Text("触控板手势总览").foregroundStyle(.secondary)
        }
        Spacer()
        if !p.trusted { Button("允许辅助功能") { PermissionGuide.shared.show() }.buttonStyle(.borderedProminent) }
        Label(p.serviceTitle, systemImage: "circle.fill").font(.caption).foregroundStyle(
          p.running && p.filterReady ? teal : amber)
        Button {
          p.reload()
          if p.base != nil { p.status = "已刷新" }
        } label: {
          Image(systemName: "arrow.clockwise")
        }.help("重新读取系统和手势配置")
        Button("系统触控板设置") { settings() }
      }.padding(.bottom, 18)
      HStack(spacing: 20) {
        Label("系统识别  \(p.system.count)", systemImage: "lock.fill").foregroundStyle(.secondary)
        Label("自定义  \(p.maps.filter{$0.enabled}.count)", systemImage: "command").foregroundStyle(
          blue)
        Label("手动锁定  \(p.locks.count)", systemImage: "lock.square").foregroundStyle(amber)
        Spacer()
        Text("点击格子编辑或查看来源").foregroundStyle(.secondary)
      }.font(.callout).padding(.bottom, 14)
      Divider()
      HStack(spacing: 8) {
        Text("手势").frame(width: 104, alignment: .leading)
        ForEach(2...5, id: \.self) { n in Text(names[n]).frame(maxWidth: .infinity) }
      }.font(.headline).padding(.vertical, 12)
      ScrollView {
        VStack(spacing: 7) {
          ForEach(0..<(more ? rows.count : 7), id: \.self) { i in
            HStack(spacing: 8) {
              HStack(spacing: 8) {
                Image(systemName: rows[i].2).foregroundStyle(.secondary).frame(width: 22)
                Text(rows[i].1).fontWeight(.medium)
              }.frame(width: 104, alignment: .leading)
              ForEach(2...5, id: \.self) { n in Cell(p: p, s: Slot(n, rows[i].0)) }
            }
          }
          Button {
            more.toggle()
          } label: {
            Label(more ? "收起斜向手势" : "展开斜向手势", systemImage: more ? "chevron.up" : "chevron.down")
              .font(.callout)
          }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.vertical, 8)
        }
      }.scrollIndicators(.hidden)
      Divider()
      HStack {
        Image(systemName: "waveform").foregroundStyle(teal)
        Text(p.deviceTitle)
        Spacer()
        Text(p.status.isEmpty ? "轻点阈值 \(Int((p.minimum*1000).rounded())) ms" : p.status)
          .foregroundStyle(.secondary).lineLimit(1)
      }.padding(.top, 14)
    }.padding(24).frame(minWidth: 850, minHeight: 650)
      .background(Color(nsColor: .windowBackgroundColor).onTapGesture { PermissionGuide.shared.close() })
      .disabled(p.busy)
      .onExitCommand { dismissWindow(id: "board") }
      .onChange(of: phase) { _, v in
        if v == .active { DispatchQueue.main.async { p.reload() } }
      }
  }
}
extension Panel {
  var serviceTitle: String {
    if !trusted { return "等待授权" }
    if paused { return "手势已暂停" }
    if running && !filterEnabled { return "滚动过滤已手动关闭" }
    if running && !filterReady { return "滚动过滤未启用" }
    return running ? "手势服务运行中" : "手势服务未就绪"
  }
}
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
  var timer: Timer?
  private var lockFD: Int32 = -1
  private func claimService() -> Bool {
    let ids = ["local.lester.EasyTracker", "io.github.vkuajing.EasyTracker", "local.lester.EasyTracker.isolated"]
    guard let own = Bundle.main.bundleIdentifier, ids.contains(own) else { return false }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("EasyTracker-service.lock")
    lockFD = open(file.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard lockFD >= 0, flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { return false }
    return !NSWorkspace.shared.runningApplications.contains {
      $0.processIdentifier != getpid() && ids.contains($0.bundleIdentifier ?? "")
    }
  }
  @objc func changedTarget(_ note: Notification) { Detector.cancelAll() }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let p = Panel.shared
    guard claimService() else { NSApp.terminate(nil); return }
    p.begin()
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(self, selector: #selector(changedTarget(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
    center.addObserver(
      self, selector: #selector(wake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
    center.addObserver(self, selector: #selector(sleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
    if domain == "local.lester.EasyTracker" && !UserDefaults.standard.bool(forKey: "loginMigrated") {
      do {
        if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
        UserDefaults.standard.set(true, forKey: "loginMigrated")
      } catch { p.status = "请在菜单栏开启登录启动" }
    }
    timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
      MainActor.assumeIsolated { p.poll() }
    }
    timer?.tolerance = 1
  }
  @objc func sleep(_ note: Notification) { Panel.shared.suspend() }
  @objc func wake(_ note: Notification) { Panel.shared.wake() }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationWillTerminate(_ n: Notification) {
    PermissionGuide.shared.close()
    timer?.invalidate()
    Panel.shared.suspend()
  }
}
struct Tray: View {
  @AppStorage("hideShortcutHUD") var hideHUD = false
  @ObservedObject var p = Panel.shared
  @Environment(\.openWindow) var openWindow
  var body: some View {
    Text(p.serviceTitle)
    Button("手势总览") {
      openWindow(id: "board")
      NSApp.activate(ignoringOtherApps: true)
    }
    if !p.trusted { Button("允许辅助功能") { PermissionGuide.shared.show() } }
    Button(p.paused ? "恢复手势" : "暂停手势") {
      p.paused.toggle()
      p.reconnect()
    }
    Toggle("显示快捷键提示", isOn: Binding(get: { !hideHUD }, set: { hideHUD = !$0 }))
    Menu("诊断") {
      Toggle("定时检查", isOn: Binding(get: { p.polling }, set: {
        p.polling = $0
        if $0 { p.poll() }
      }))
      Toggle("滚动过滤", isOn: Binding(get: { p.filterEnabled }, set: {
        p.filterEnabled = $0
        p.refreshPermission()
      }))
      Button("查看计数") {
        let g = ScrollGuard.shared
        if p.base != nil {
          p.status = "权限检查 \(p.checks) · 设备检查 \(p.healthChecks) · 过滤创建 \(g.creations) · 禁用 \(g.disables)"
        }
      }
    }
    Button("重新连接触控板") { p.reconnect() }
    if domain == "local.lester.EasyTracker" {
    Button(SMAppService.mainApp.status == .enabled ? "关闭登录启动" : "开启登录启动") {
      do {
        if SMAppService.mainApp.status == .enabled {
          try SMAppService.mainApp.unregister()
        } else {
          try SMAppService.mainApp.register()
        }
      } catch { p.status = error.localizedDescription }
    }
    }
    Divider()
    Button("退出 Easy Tracker") { NSApp.terminate(nil) }.keyboardShortcut("q")
  }
}
@main struct EasyTracker: App {
  @NSApplicationDelegateAdaptor(Delegate.self) var delegate
  var body: some Scene {
    Window("Easy Tracker", id: "board") { Board() }.defaultSize(width: 940, height: 672)
      .windowResizability(.contentMinSize)
    MenuBarExtra("Easy Tracker", systemImage: "hand.tap.fill") { Tray() }
  }
}
