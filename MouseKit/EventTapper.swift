import AppKit
import ApplicationServices

/// Intercepts mouse buttons 3+ (CGEvent "other" buttons). Needs Accessibility.
/// Runs on the main run loop; all state is touched on the main thread only.
final class EventTapper {
    /// CGEvent button number (0-based) → action. Only saved mappings land here.
    var mapping: [Int: Action] = [:]
    /// Spare key code (F13–F19) a remapped side button now sends → action.
    /// shortcut: the tap can't tell which keyboard sent a key, so a real F13–F19 key also triggers it; empty while paused.
    var keyMapping: [UInt16: Action] = [:]
    var paused = false
    /// How a mapped press is carried out. Tests swap it to see what would run.
    var run: (Action) -> Void = { $0.perform() }
    /// Reports HID button number (1-based) of every extra-button press, for "press to identify".
    var onPress: ((Int) -> Void)?

    private var tap: CFMachPort?

    static func isTrusted(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    @discardableResult func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged, .keyDown, .keyUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, ctx in
                let me = Unmanaged<EventTapper>.fromOpaque(ctx!).takeUnretainedValue()
                nonisolated(unsafe) let e = event  // tap runs on the main run loop
                let swallow = MainActor.assumeIsolated { me.shouldSwallow(type, e) }
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        tap = port
        return true
    }

    /// True = drop the event (the button is mapped).
    func shouldSwallow(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        if event.getIntegerValueField(.eventSourceUserData) == Action.syntheticMarker { return false }
        if type == .keyDown || type == .keyUp {
            let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            guard let action = keyMapping[code] else { return false }
            // Holding the button makes macOS repeat keyDown; run the action once, still swallow the repeats.
            if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { DispatchQueue.main.async { self.run(action) } }
            return true
        }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        if type == .otherMouseDown { onPress?(button + 1) }
        // shortcut: one mapping for all external mice (CGEvents don't say which mouse sent them); add per-device routing if two configured mice are used at once.
        guard !paused, let action = mapping[button] else { return false }
        if type == .otherMouseDown { DispatchQueue.main.async { self.run(action) } }  // keep the tap callback fast
        return true
    }
}
