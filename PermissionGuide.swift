import SwiftUI

private struct AppFile: NSViewRepresentable {
  let url: URL
  final class Icon: NSImageView, NSDraggingSource {
    var file: URL?
    private var origin: NSPoint?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
      super.resetCursorRects()
      addCursorRect(bounds, cursor: .openHand)
    }
    override func mouseDown(with event: NSEvent) { origin = event.locationInWindow }
    override func mouseUp(with event: NSEvent) { origin = nil }
    override func mouseDragged(with event: NSEvent) {
      let point = event.locationInWindow
      guard let start = origin, hypot(point.x - start.x, point.y - start.y) >= 3,
        bounds.width > 0, bounds.height > 0, let file, let image,
        FileManager.default.fileExists(atPath: file.path) else { return }
      origin = nil
      let item = NSDraggingItem(pasteboardWriter: file as NSURL)
      item.setDraggingFrame(bounds, contents: image)
      beginDraggingSession(with: [item], event: event, source: self)
    }
    func draggingSession(_ session: NSDraggingSession,
      sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
  }
  func makeNSView(context: Context) -> Icon {
    let icon = Icon(frame: NSRect(x: 0, y: 0, width: 72, height: 72))
    icon.file = url
    icon.image = NSWorkspace.shared.icon(forFile: url.path)
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.setAccessibilityLabel("将 Easy Tracker.app 拖入辅助功能列表")
    return icon
  }
  func updateNSView(_ nsView: Icon, context: Context) {}
}

private struct Instructions: View {
  @ObservedObject var model: Panel
  let url: URL
  let opened: Bool
  let close: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      if model.trusted {
        Label("辅助功能已授权", systemImage: "checkmark.circle.fill")
          .font(.title2.bold()).foregroundStyle(.green)
        Text(model.deviceTitle)
      } else {
        Text("允许 Easy Tracker 使用辅助功能").font(.headline)
        Text(opened ? "在辅助功能列表中打开 Easy Tracker 的开关。"
                    : "请打开「系统设置 → 隐私与安全性 → 辅助功能」。")
        HStack(spacing: 14) {
          AppFile(url: url).frame(width: 72, height: 72)
          VStack(alignment: .leading, spacing: 5) {
            Text("列表里没有 Easy Tracker？").bold()
            Text("把左侧图标拖入列表，然后打开开关。")
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
          }
        }
        Text("也可以点列表下方的「+」，按 ⇧⌘G，输入以下路径后选中应用。")
        Text((url.path as NSString).abbreviatingWithTildeInPath)
          .font(.callout.monospaced()).textSelection(.enabled)
      }
      Spacer(minLength: 0)
      HStack {
        if !model.trusted { Text("等待授权 · 开启后自动检查").foregroundStyle(.secondary) }
        Spacer()
        Button(model.trusted ? "完成" : "关闭", action: close).keyboardShortcut(.cancelAction)
      }
    }
    .padding(20).frame(width: 396, height: 328, alignment: .topLeading)
    .background(Color.clear.contentShape(Rectangle()).onTapGesture(perform: close))
  }
}

@MainActor final class PermissionGuide: NSObject, NSWindowDelegate {
  static let shared = PermissionGuide()
  private var window: NSPanel?
  private var timer: Timer?
  private var presenting = false
  func show() {
    guard !presenting else { return }
    presenting = true
    defer { presenting = false }
    if let window { window.makeKeyAndOrderFront(nil); return }
    let model = Panel.shared
    model.refreshPermission()
    guard !model.trusted else { return }
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 396, height: 328),
      styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
    window = panel
    panel.title = "辅助功能设置"
    panel.delegate = self
    panel.isReleasedWhenClosed = false
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    let opened = NSWorkspace.shared.open(settings)
    guard window === panel else { return }
    let view = Instructions(model: model, url: Bundle.main.bundleURL, opened: opened) {
      [weak self] in self?.close()
    }
    panel.contentView = NSHostingView(rootView: view)
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
      let area = screen.visibleFrame
      panel.setFrameOrigin(NSPoint(x: max(area.minX, area.maxX - panel.frame.width - 16),
        y: max(area.minY, area.midY - panel.frame.height / 2)))
    }
    panel.makeKeyAndOrderFront(nil)
    guard window === panel else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
      MainActor.assumeIsolated {
        guard self.window != nil else { return }
        if !model.trusted && AXIsProcessTrusted() { model.refreshPermission() }
        if model.trusted { self.stopTimer() }
      }
    }
  }
  private func stopTimer() {
    timer?.invalidate()
    timer = nil
  }
  func close() { window?.close() }
  func windowWillClose(_ notification: Notification) {
    stopTimer()
    window = nil
  }
}
