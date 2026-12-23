import AppKit
import IOKit
import Synchronization

// MARK: - MultitouchSupport (private framework, the same one BetterTouchTool uses)

@MainActor
enum Multitouch {
  typealias Callback =
    @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
  private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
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
  private static let generation = Mutex<UInt64>(0)
  private static var connected = Set<UInt64>()
  private static func identifiers() -> Set<UInt64>? {
    var iterator: io_iterator_t = 0
    var ids = Set<UInt64>()
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iterator) == KERN_SUCCESS else { return nil }
    defer { IOObjectRelease(iterator) }
    while case let service = IOIteratorNext(iterator), service != 0 {
      defer { IOObjectRelease(service) }
      var id: UInt64 = 0
      guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { return nil }
      ids.insert(id)
    }
    return ids
  }
  #if VERIFY
  static var available = false
  static var emptyList = true
  static var attempts = 0
  #else
  private(set) static var emptyList = false
  #endif
  static func healthy() -> Bool {
    #if VERIFY
    return available
    #else
    guard let ids = identifiers() else { return devices != nil }
    return devices != nil && connected == ids
    #endif
  }

  // One touch record is 96 bytes. state is at offset 20, normalized x/y at 32/36.
  private static let callback: Callback = { device, data, count, timestamp, _ in
    let id = UInt(bitPattern: device)
    let queued = ProcessInfo.processInfo.systemUptime
    guard (0...32).contains(count) else { return 0 }
    let epoch = generation.withLock { $0 }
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
        guard generation.withLock({ $0 == epoch }), Panel.shared.running else { return }
        Detector.device(id).receive(touching, centroid, timestamp,
          age: ProcessInfo.processInfo.systemUptime - queued, id: id)
      }
    }
    return 0
  }

  @discardableResult
  static func start() -> Bool {
    #if VERIFY
    attempts += 1
    return available
    #else
    stop()
    emptyList = false
    let ids = identifiers()
    connected = ids ?? []
    guard let createList = sym("MTDeviceCreateList", CreateList.self),
      let register = sym("MTRegisterContactFrameCallback", Register.self),
      sym("MTUnregisterContactFrameCallback", Register.self) != nil,
      sym("MTDeviceStop", Stop.self) != nil,
      let startDevice = sym("MTDeviceStart", Start.self)
    else { return false }
    guard let list = createList()?.takeRetainedValue() else { return false }
    guard CFArrayGetCount(list) > 0 else {
      emptyList = ids?.isEmpty == true
      return false
    }
    devices = list
    for i in 0..<CFArrayGetCount(list) {
      guard let device = CFArrayGetValueAtIndex(list, i) else { continue }
      let ptr = UnsafeMutableRawPointer(mutating: device)
      register(ptr, callback)
      startDevice(ptr, 0)
    }
    return true
    #endif
  }

  static func stop() {
    defer { Detector.disconnect() }
    guard let list = devices, let unregister = sym("MTUnregisterContactFrameCallback", Register.self), let stopDevice = sym("MTDeviceStop", Stop.self) else { return }
    for i in 0..<CFArrayGetCount(list) {
      if let device = CFArrayGetValueAtIndex(list, i) {
        let ptr = UnsafeMutableRawPointer(mutating: device)
        unregister(ptr, callback)
        stopDevice(ptr)
      }
    }
    devices = nil
    generation.withLock { $0 &+= 1 }
  }
}

// MARK: - Shortcuts.app
