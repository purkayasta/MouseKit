import Foundation
import IOKit.hid

/// Records which HID keyboard usages one mouse sends per side-button press. Needs Input Monitoring.
final class KeyLearner {
    /// Every change of the keys held down (for the live diagram).
    var onDown: ((Set<Int>) -> Void)?
    private var manager: IOHIDManager?
    private var down: Set<Int> = []

    static var granted: Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }
    /// Shows the system prompt the first time; returns the current grant.
    @discardableResult static func request() -> Bool { IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }

    func start(matching: [String: Any]) {
        stop()
        let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        // Same "is a mouse" match DeviceMonitor uses, so a keyboard sharing the mouse's vendor/product ID (combo receiver) isn't learned.
        let mouseOnly = matching.merging([kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse]) { a, _ in a }
        IOHIDManagerSetDeviceMatching(m, mouseOnly as CFDictionary)
        IOHIDManagerRegisterInputValueCallback(m, { ctx, _, _, value in
            let me = Unmanaged<KeyLearner>.fromOpaque(ctx!).takeUnretainedValue()
            let e = IOHIDValueGetElement(value)
            let usage = Int(IOHIDElementGetUsage(e)), pressed = IOHIDValueGetIntegerValue(value) != 0
            guard IOHIDElementGetUsagePage(e) == kHIDPage_KeyboardOrKeypad, (4...0xE7).contains(usage) else { return }
            MainActor.assumeIsolated { me.handle(usage, pressed) }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = m
    }

    func stop() {
        guard let m = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil; down = []
    }

    private func handle(_ usage: Int, _ pressed: Bool) {
        if pressed { down.insert(usage) } else { down.remove(usage) }
        onDown?(down)
    }
}

/// Per-device key remapping in the HID event system (what `hidutil property --set UserKeyMapping` does).
/// Only the matched mouse is affected; keyboards are not. Lost when the mouse reconnects, so callers re-apply.
enum KeyRemapper {
    /// One serial queue: remaps apply in order and never block the main thread, which also drives the event taps.
    private nonisolated static let queue = DispatchQueue(label: "app.mousekit.hidutil")

    /// Sets the remap for one mouse (Config key). An empty map clears it. Returns immediately.
    static func apply(_ map: [Int: Int], mouse id: String) {
        let pairs = map.map { "{\"HIDKeyboardModifierMappingSrc\":\(0x7_0000_0000 | $0.key),\"HIDKeyboardModifierMappingDst\":\(0x7_0000_0000 | $0.value)}" }
        let matching = String(decoding: (try? JSONSerialization.data(withJSONObject: Config.deviceMatching(id))) ?? Data(), as: UTF8.self)
        let arguments = ["property", "--matching", matching, "--set", "{\"UserKeyMapping\":[\(pairs.joined(separator: ","))]}"]
        queue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
            p.arguments = arguments
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
        }
    }

    /// Blocks until every queued remap has run. For quit/uninstall only; safe on main because the queue never needs main.
    static func waitUntilApplied() { queue.sync {} }
}
