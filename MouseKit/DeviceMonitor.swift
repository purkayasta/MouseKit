import Foundation
import IOKit.hid
import Observation

/// Lists connected external mice. Reads device properties only (never elements or input values), so no Input Monitoring permission.
@Observable final class DeviceMonitor {
    struct Mouse: Identifiable, Hashable {
        let id: String          // "vendor:product", the Config key
        let name: String
        let buttonCount: Int    // highest Button-page usage the device declares
        var sendsKeys = false   // also a keyboard: its side buttons may send keystrokes
    }

    private(set) var mice: [Mouse] = []
    /// Called after every connect/disconnect, e.g. to re-apply key remaps a reconnect wiped.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    init() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse,
        ] as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let changed: IOHIDDeviceCallback = { ctx, _, _, _ in
            MainActor.assumeIsolated { Unmanaged<DeviceMonitor>.fromOpaque(ctx!).takeUnretainedValue().refresh() }
        }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, changed, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, changed, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        refresh()
    }

    private func refresh() {
        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        var byID: [String: Mouse] = [:]
        for d in devices {
            let name = prop(d, kIOHIDProductKey) as? String ?? "Unknown mouse"
            if prop(d, kIOHIDBuiltInKey) as? Bool == true || name.localizedCaseInsensitiveContains("trackpad") { continue }
            let vendor = prop(d, kIOHIDVendorIDKey) as? Int ?? 0
            let product = prop(d, kIOHIDProductIDKey) as? Int ?? 0
            // Elements need Input Monitoring (they come back nil without it); the descriptor property does not.
            // shortcut: a device that publishes no descriptor is assumed to be a common 5-button mouse; read elements if Input Monitoring is ever added.
            let buttons = (prop(d, kIOHIDReportDescriptorKey) as? Data).map(Self.buttonCount) ?? 5
            // Some Bluetooth mice report no vendor/product IDs; key them by name so two such mice don't merge.
            let id = vendor == 0 && product == 0 ? name : Config.deviceKey(vendor: vendor, product: product)
            // One physical mouse can expose several HID interfaces; keep the richest one.
            let pairs = prop(d, kIOHIDDeviceUsagePairsKey) as? [[String: Int]] ?? []
            let keyboard = pairs.contains { $0[kIOHIDDeviceUsagePageKey] == kHIDPage_GenericDesktop
                && [kHIDUsage_GD_Keyboard, kHIDUsage_GD_Keypad].contains($0[kIOHIDDeviceUsageKey]) }
            let sendsKeys = keyboard || byID[id]?.sendsKeys == true
            if buttons >= byID[id]?.buttonCount ?? -1 { byID[id] = Mouse(id: id, name: name, buttonCount: max(buttons, 2)) }
            byID[id]?.sendsKeys = sendsKeys
        }
        mice = byID.values.sorted { $0.name < $1.name }
        onChange?()
    }

    /// Buttons 3+ to list. Descriptors declare button *slots* (often 8 or 16), not physical buttons,
    /// so show the usual 3–5 and anything higher only once it has actually been pressed.
    static func visibleButtons(declared: Int, pressed: Set<Int>) -> [Int] {
        guard declared >= 3 else { return [] }
        return Array(3...min(declared, 5)) + pressed.filter { $0 > 5 && $0 <= declared }.sorted()
    }

    private func prop(_ d: IOHIDDevice, _ key: String) -> Any? { IOHIDDeviceGetProperty(d, key as CFString) }

    /// Highest Button-page (0x09) usage declared in a raw HID report descriptor (HID 1.11 §6.2.2 short items).
    static func buttonCount(reportDescriptor d: Data) -> Int {
        let b = [UInt8](d)
        var page = 0, pages: [Int] = [], best = 0, i = 0
        while i < b.count {
            let prefix = b[i]
            if prefix == 0xFE { i += 3 + (i + 1 < b.count ? Int(b[i + 1]) : 0); continue }   // long item: skip
            let size = [0, 1, 2, 4][Int(prefix & 3)]
            guard i + size < b.count else { break }
            let value = b[(i + 1)..<(i + 1 + size)].reversed().reduce(0) { $0 << 8 | Int($1) }
            switch prefix & 0xFC {
            case 0x04: page = value                                       // Usage Page
            case 0xA4: pages.append(page)                                 // Push
            case 0xB4: page = pages.popLast() ?? page                     // Pop
            case 0x08, 0x18, 0x28:                                        // Usage, Usage Min, Usage Max
                let (p, u) = size == 4 ? (value >> 16, value & 0xFFFF) : (page, value)
                if p == kHIDPage_Button { best = max(best, u) }
            default: break
            }
            i += 1 + size
        }
        return best
    }
}
