import Foundation
import IOKit.hid
import IOKit.hidsystem

/// The macOS mouse settings MouseKit edits. Uses the same calls System Settings → Mouse uses, so both always agree.
struct SystemValues: Codable, Equatable {
    var naturalScrolling: Bool
    var scrollSpeed: Double
    var primaryIsRight: Bool
}

enum SystemMouseSettings {
    static let swipeKey = "com.apple.swipescrolldirection" as CFString
    static let scrollKey = "com.apple.scrollwheel.scaling" as CFString
    static let hidScrollKey = kIOHIDMouseScrollAccelerationKey as CFString      // "HIDMouseScrollAcceleration", 16.16 fixed point
    static let buttonModeKey = kIOHIDPointerButtonMode as CFString               // "HIDPointerButtonMode"
    static let swipeChanged = Notification.Name("SwipeScrollDirectionDidChangeNotification")

    static func read() -> SystemValues {
        let natural = CFPreferencesCopyAppValue(swipeKey, kCFPreferencesAnyApplication) as? Bool ?? true
        var speed = CFPreferencesCopyAppValue(scrollKey, kCFPreferencesAnyApplication) as? Double ?? 0
        if speed == 0, let fixed = property(hidScrollKey) as? Int { speed = Double(fixed) / 65536 }
        return SystemValues(naturalScrolling: natural, scrollSpeed: speed, primaryIsRight: buttonMode == Int32(kIOHIDButtonMode_ReverseLeftRightClicks.rawValue))
    }

    static func write(_ v: SystemValues) {
        let old = read()
        if v.naturalScrolling != old.naturalScrolling { setNaturalScrolling(v.naturalScrolling) }
        if v.scrollSpeed != old.scrollSpeed {
            CFPreferencesSetValue(scrollKey, v.scrollSpeed as CFNumber, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            setProperty(hidScrollKey, Int((v.scrollSpeed * 65536).rounded()) as CFNumber)
        }
        if v.primaryIsRight != old.primaryIsRight, !primarySwapLocked {
            buttonMode = Int32((v.primaryIsRight ? kIOHIDButtonMode_ReverseLeftRightClicks : kIOHIDButtonMode_EnableRightClick).rawValue)
        }
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    /// Set by IT policy (MDM); System Settings honours it too.
    static var primarySwapLocked: Bool { (param("HIDDisallowRemappingOfPrimaryClick" as CFString) ?? 0) != 0 }

    // MARK: - private

    /// The HID event system client: the supported way to read and write these properties.
    private static let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    private static func property(_ key: CFString) -> Any? { IOHIDEventSystemClientCopyProperty(client, key) }
    private static func setProperty(_ key: CFString, _ value: CFTypeRef) { _ = IOHIDEventSystemClientSetProperty(client, key, value) }
    private static func param(_ key: CFString) -> Int32? { (property(key) as? NSNumber)?.int32Value }

    private static var buttonMode: Int32 {
        get { param(buttonModeKey) ?? Int32(kIOHIDButtonMode_EnableRightClick.rawValue) }
        set { setProperty(buttonModeKey, newValue as CFNumber) }
    }

    /// System Settings calls the private `setSwipeScrollDirection`; that applies it live. If it ever disappears, the pref + notification still persist it.
    private static func setNaturalScrolling(_ on: Bool) {
        typealias Setter = @convention(c) (Bool) -> Void
        if let lib = dlopen("/System/Library/PrivateFrameworks/PreferencePanesSupport.framework/PreferencePanesSupport", RTLD_LAZY),
           let sym = dlsym(lib, "setSwipeScrollDirection") {
            unsafeBitCast(sym, to: Setter.self)(on)
        }
        CFPreferencesSetValue(swipeKey, on as CFBoolean, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        DistributedNotificationCenter.default().postNotificationName(swipeChanged, object: nil, deliverImmediately: true)
    }
}

/// The user's settings from before MouseKit first touched anything, for "Restore Original Settings".
enum OriginalSettings {
    static let url = Config.folder.appending(path: "original-system-settings.json")

    /// Records the current system values once; later launches never overwrite it.
    static func captureIfNeeded() {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.createDirectory(at: Config.folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(SystemMouseSettings.read()).write(to: url, options: .atomic)
    }

    static func load() -> SystemValues? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SystemValues.self, from: $0) }
    }
}
