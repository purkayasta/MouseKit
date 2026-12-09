import AppKit
import Carbon.HIToolbox

enum Action: Codable, Hashable {
    case `default`, disabled
    case middleClick, back, forward
    case missionControl, appExpose, previousSpace, nextSpace, showDesktop, apps
    case copy, paste, undo, redo, screenshot
    case shortcut(keyCode: UInt16, modifiers: UInt64, display: String)

    /// Marks events MouseKit posts so the event tap lets them through untouched.
    nonisolated static let syntheticMarker: Int64 = 0x4D4B_4D4B

    static let emptyShortcut = Action.shortcut(keyCode: 0, modifiers: 0, display: "")

    static let groups: [(String, [Action])] = [
        ("", [.default, .disabled]),
        ("Mouse", [.middleClick, .back, .forward]),
        ("Desktop", [.missionControl, .appExpose, .previousSpace, .nextSpace, .showDesktop, .apps]),
        ("Editing", [.copy, .paste, .undo, .redo, .screenshot]),
    ]

    var title: String {
        switch self {
        case .default: "Default (no change)"
        case .disabled: "Do nothing"
        case .middleClick: "Middle click"
        case .back: "Back (⌘[)"
        case .forward: "Forward (⌘])"
        case .missionControl: "Mission Control"
        case .appExpose: "App Exposé (⌃↓)"
        case .previousSpace: "Previous Space (⌃←)"
        case .nextSpace: "Next Space (⌃→)"
        case .showDesktop: "Show Desktop (F11)"
        case .apps: "Apps / Launchpad"
        case .copy: "Copy (⌘C)"
        case .paste: "Paste (⌘V)"
        case .undo: "Undo (⌘Z)"
        case .redo: "Redo (⇧⌘Z)"
        case .screenshot: "Screenshot area (⇧⌘4)"
        case .shortcut(_, _, let display): display.isEmpty ? "Custom shortcut…" : "Shortcut \(display)"
        }
    }

    func perform() {
        switch self {
        case .default, .disabled: break
        case .middleClick: Self.middleClick()
        case .back: Self.key(kVK_ANSI_LeftBracket, .maskCommand)
        case .forward: Self.key(kVK_ANSI_RightBracket, .maskCommand)
        case .missionControl: Self.open("/System/Applications/Mission Control.app")
        case .appExpose: Self.key(kVK_DownArrow, [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .previousSpace: Self.key(kVK_LeftArrow, [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .nextSpace: Self.key(kVK_RightArrow, [.maskControl, .maskSecondaryFn, .maskNumericPad])
        case .showDesktop: Self.key(kVK_F11, .maskSecondaryFn)
        case .apps:
            let launchpad = "/System/Applications/Launchpad.app"
            Self.open(FileManager.default.fileExists(atPath: launchpad) ? launchpad : "/System/Applications/Apps.app")
        case .copy: Self.key(kVK_ANSI_C, .maskCommand)
        case .paste: Self.key(kVK_ANSI_V, .maskCommand)
        case .undo: Self.key(kVK_ANSI_Z, .maskCommand)
        case .redo: Self.key(kVK_ANSI_Z, [.maskCommand, .maskShift])
        case .screenshot: Self.key(kVK_ANSI_4, [.maskCommand, .maskShift])
        case .shortcut(let code, let mods, let display):
            if !display.isEmpty { Self.key(Int(code), CGEventFlags(rawValue: mods)) }
        }
    }

    // shortcut: App Exposé/Spaces/Show Desktop use the default system hotkeys, switch to CoreDock APIs if users report remapped hotkeys.
    private static func key(_ code: Int, _ flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: down) else { continue }
            e.flags = flags
            e.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
            e.post(tap: .cghidEventTap)
        }
    }

    private static func middleClick() {
        let pos = CGEvent(source: nil)?.location ?? .zero
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: pos, mouseButton: .center) else { continue }
            e.setIntegerValueField(.eventSourceUserData, value: syntheticMarker)
            e.post(tap: .cghidEventTap)
        }
    }

    private static func open(_ path: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
    }
}
