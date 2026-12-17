import AppKit

@MainActor final class ShortcutHUD {
  static let shared = ShortcutHUD()
  static let disabledKey = "hideShortcutHUD"
  private var panel: NSPanel?
  private var hide: Task<Void, Never>?

  func present(_ key: KeyCombo) {
    dismiss()
    guard !UserDefaults.standard.bool(forKey: Self.disabledKey),
      key.modifiers == 1_048_576,
      let name = [0: "全选", 8: "复制", 9: "粘贴"][Int(key.keyCode)]
    else { return }
    let text = key.label + "   " + name
    #if VERIFY
      messages.append(text)
    #else
      guard
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
          ?? NSScreen.main
      else { return }
      let rect = screen.visibleFrame
      let frame = NSRect(
        x: (rect.midX - 85).rounded(), y: (rect.minY + rect.height * 0.22).rounded(), width: 170,
        height: 56)
      let w = NSPanel(
        contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      w.isReleasedWhenClosed = false
      w.level = .statusBar
      w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
      w.ignoresMouseEvents = true
      w.hidesOnDeactivate = false
      w.isOpaque = false
      w.backgroundColor = .clear
      w.hasShadow = true
      w.animationBehavior = .none
      let bg = NSView(frame: NSRect(origin: .zero, size: frame.size))
      bg.wantsLayer = true
      bg.layer?.backgroundColor =
        NSColor(srgbRed: 0.075, green: 0.105, blue: 0.16, alpha: 0.91).cgColor
      bg.layer?.cornerRadius = 16
      let label = NSTextField(labelWithString: text)
      label.font = .systemFont(ofSize: 21, weight: .semibold)
      label.textColor = .white
      label.sizeToFit()
      label.setFrameOrigin(
        NSPoint(
          x: (frame.width - label.frame.width) / 2, y: (frame.height - label.frame.height) / 2))
      bg.addSubview(label)
      w.contentView = bg
      panel = w
      w.orderFrontRegardless()
      hide = Task { [weak self] in
        do {
          try await Task.sleep(for: .milliseconds(490))
          for step in (0...7).reversed() {
            try await Task.sleep(for: .milliseconds(16))
            self?.panel?.alphaValue = CGFloat(step) / 8
          }
          self?.dismiss()
        } catch {}
      }
    #endif
  }
  #if VERIFY
    var messages: [String] = []
  #endif
  func dismiss() {
    hide?.cancel()
    hide = nil
    panel?.orderOut(nil)
    panel = nil
  }
}
