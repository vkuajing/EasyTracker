import AppKit

// MARK: - MultitouchSupport (private framework, the same one BetterTouchTool uses)

@MainActor
enum Multitouch {
  typealias Callback =
    @convention(c) (Int32, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
  private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>
  private typealias Register = @convention(c) (UnsafeMutableRawPointer, Callback) -> Void
  private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
  private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Void

  private static let lib = dlopen(
    "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
  private static func sym<T>(_ name: String, _: T.Type) -> T? {
    guard let lib, let p = dlsym(lib, name) else { return nil }
    return unsafeBitCast(p, to: T.self)
  }

  private static var devices: CFArray?

  // One touch record is 96 bytes. state is at offset 20, normalized x/y at 32/36.
  private static let callback: Callback = { _, data, count, timestamp, _ in
    var touching = 0
    var sum = SIMD2<Float>(0, 0)
    if let data {
      for i in 0..<Int(count) {
        let touch = data + i * 96
        let state = touch.load(fromByteOffset: 20, as: Int32.self)
        guard state == 4 || state == 5 else { continue }  // make-touch, touching
        touching += 1
        sum += SIMD2(
          touch.load(fromByteOffset: 32, as: Float.self),
          touch.load(fromByteOffset: 36, as: Float.self))
      }
    }
    let centroid = touching > 0 ? sum / Float(touching) : sum
    DispatchQueue.main.async {
      MainActor.assumeIsolated {
        Detector.shared.frame(fingers: touching, centroid: centroid, time: timestamp)
      }
    }
    return 0
  }

  @discardableResult
  static func start() -> Bool {
    stop()
    guard let createList = sym("MTDeviceCreateList", CreateList.self),
      let register = sym("MTRegisterContactFrameCallback", Register.self),
      let startDevice = sym("MTDeviceStart", Start.self)
    else { return false }
    let list = createList().takeRetainedValue()
    devices = list
    for i in 0..<CFArrayGetCount(list) {
      guard let device = CFArrayGetValueAtIndex(list, i) else { continue }
      let ptr = UnsafeMutableRawPointer(mutating: device)
      register(ptr, callback)
      startDevice(ptr, 0)
    }
    return CFArrayGetCount(list) > 0
  }

  static func stop() {
    guard let list = devices, let stopDevice = sym("MTDeviceStop", Stop.self) else { return }
    for i in 0..<CFArrayGetCount(list) {
      if let device = CFArrayGetValueAtIndex(list, i) {
        stopDevice(UnsafeMutableRawPointer(mutating: device))
      }
    }
    devices = nil
    Detector.shared.reset()
  }
}

// MARK: - Shortcuts.app
