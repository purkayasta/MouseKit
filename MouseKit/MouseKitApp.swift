import AppKit
import Observation
import ServiceManagement
import SwiftUI

@main
struct MouseKitApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("MouseKit", systemImage: delegate.model.paused ? "computermouse" : "computermouse.fill") {
            MenuContent(model: delegate.model, openSettings: delegate.showSettings)
        }
    }
}

/// Shared app state: saved vs draft, permissions, login item.
@Observable final class AppModel {
    let devices = DeviceMonitor()
    @ObservationIgnored let tapper = EventTapper()
    @ObservationIgnored private let watcher = KeyLearner()       // side-button presses for the diagram
    @ObservationIgnored private let activity = MouseActivity()   // clicks + scroll for the diagram
    @ObservationIgnored private var watchedMouse: String?
    @ObservationIgnored private var remapped: Set<String> = []   // mice that currently have a key remap applied
    @ObservationIgnored private var shuttingDown = false         // set once remaps are cleared for quit/uninstall

    private(set) var saved: Config
    var draft: Config
    private(set) var savedSystem: SystemValues
    var draftSystem: SystemValues
    let original: SystemValues?

    var trusted = EventTapper.isTrusted(prompt: false)
    var paused = false { didSet { tapper.paused = paused; applyKeyRemap() } }
    var inputMonitoring = KeyLearner.granted
    var askUnregister = false
    var pressed: Set<Int> = []        // HID buttons seen since launch
    var lastPressed: Int?
    var loginStatus = SMAppService.mainApp.status
    var lastError: String?
    // UI state lives here: the CLT ship without the SwiftUI macro plugin that @State needs on this SDK.
    var selectedMouse: String? { didSet { updateWatching() } }
    var windowVisible = false { didSet { updateWatching() } }
    var held: Set<Int> = []           // diagram: HID buttons held right now
    var heldSide: Set<Int> = []       // diagram: learned side buttons held right now
    var scroll = 0                    // diagram: +1/-1 briefly after a wheel tick
    @ObservationIgnored private var scrollReset: DispatchWorkItem?
    var askRestore = false
    var recordingButton: Int?

    var isDirty: Bool { draft != saved || draftSystem != savedSystem }

    init() {
        OriginalSettings.captureIfNeeded()
        original = OriginalSettings.load()
        let config = Config.load(), system = SystemMouseSettings.read()
        saved = config; draft = config
        savedSystem = system; draftSystem = system
        tapper.onPress = { [weak self] b in
            self?.pressed.insert(b)
            self?.lastPressed = b
        }
        devices.onChange = { [weak self] in self?.applyKeyRemap(); self?.updateWatching() }
        activity.onButton = { [weak self] b, down in if down { self?.held.insert(b) } else { self?.held.remove(b) } }
        activity.onScroll = { [weak self] dir in self?.showScroll(dir) }
        watcher.onDown = { [weak self] keys in self?.sideKeysChanged(keys) }
        applyMapping()
        startTapWhenTrusted()
        DistributedNotificationCenter.default().addObserver(forName: SystemMouseSettings.swipeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshSystem() }
        }
    }

    func save() {
        do {
            try draft.save()
            saved = draft
            let wanted = draftSystem
            SystemMouseSettings.write(wanted)
            savedSystem = SystemMouseSettings.read()
            draftSystem = savedSystem
            applyMapping()
            // macOS can refuse a value (policy, out of range); say so instead of silently snapping back.
            lastError = savedSystem == wanted ? nil : "macOS didn't apply every setting; showing what it kept."
        } catch {
            lastError = "Couldn't save: \(error.localizedDescription)"
        }
    }

    func discard() {
        draft = saved
        draftSystem = savedSystem
    }

    /// Puts the system back the way it was before MouseKit and removes every button mapping.
    func restoreOriginal() {
        draft = Config()
        if let original { draftSystem = original }
        save()
    }

    /// Re-read macOS settings after someone changed them elsewhere. Fields with unsaved edits keep the edit.
    func refreshSystem() {
        let now = SystemMouseSettings.read()
        if draftSystem.naturalScrolling == savedSystem.naturalScrolling { draftSystem.naturalScrolling = now.naturalScrolling }
        if draftSystem.scrollSpeed == savedSystem.scrollSpeed { draftSystem.scrollSpeed = now.scrollSpeed }
        if draftSystem.primaryIsRight == savedSystem.primaryIsRight { draftSystem.primaryIsRight = now.primaryIsRight }
        savedSystem = now
        trusted = EventTapper.isTrusted(prompt: false)   // also turns "All set" off if Accessibility was revoked
        loginStatus = SMAppService.mainApp.status
        inputMonitoring = KeyLearner.granted
        updateWatching()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            lastError = nil
        } catch {
            lastError = "Launch at login: \(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }

    func requestAccessibility() {
        trusted = EventTapper.isTrusted(prompt: true)
    }

    private func applyMapping() {
        // shortcut: merges mappings of all saved mice into one (see EventTapper); fine for one mouse at a time.
        var merged: [Int: Action] = [:]
        for hid in saved.mappings.values { merged.merge(Config.cgMapping(hid)) { a, _ in a } }
        tapper.mapping = merged
        applyKeyRemap()
    }

    /// Re-applies every saved side-button remap. Cheap; called on save, pause, and every mouse (re)connect.
    func applyKeyRemap() {
        guard !shuttingDown else { return }   // a late device callback must not undo the clear
        let remap = saved.keyRemap()
        tapper.keyMapping = paused ? [:] : remap.tap   // paused: real F13–F19 keys pass through
        let active = paused ? [:] : remap.hid
        for id in remapped.union(active.keys) { KeyRemapper.apply(active[id] ?? [:], mouse: id) }
        remapped = Set(active.keys)
    }

    func clearKeyRemaps() {
        shuttingDown = true
        for id in remapped { KeyRemapper.apply([:], mouse: id) }
        remapped = []
        KeyRemapper.waitUntilApplied()
    }

    /// Input Monitoring lets MouseKit see a mouse's own keystrokes (side buttons) apart from the keyboard's.
    func requestInputMonitoring() {
        inputMonitoring = KeyLearner.granted || KeyLearner.request()
        if !inputMonitoring {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
        }
        updateWatching()
    }

    // MARK: Live diagram

    /// The mouse the settings window shows.
    var shownMouse: DeviceMonitor.Mouse? { devices.mice.first { $0.id == selectedMouse } ?? devices.mice.first }

    /// Watches clicks/scroll and the shown mouse's side buttons only while the window is open.
    func updateWatching() {
        if windowVisible { activity.start() } else { activity.stop(); held = []; scroll = 0 }
        let target = windowVisible && inputMonitoring ? shownMouse?.id : nil
        guard target != watchedMouse else { return }
        watcher.stop(); heldSide = []; watchedMouse = nil
        guard let target else { return }
        watcher.start(matching: Config.deviceMatching(target))
        watchedMouse = target
    }

    /// Keys held on the shown mouse changed. A key not seen from it before is a new side button:
    /// it's added and saved right away (action Default, so nothing changes until the user picks one).
    private func sideKeysChanged(_ keys: Set<Int>) {
        guard let mouse = watchedMouse else { return }
        if let new = draft.newSideButton(for: keys, mouse: mouse) {
            draft.keyButtons[mouse, default: []].append(new)
            if saved.newSideButton(for: keys, mouse: mouse) != nil {
                saved.keyButtons[mouse, default: []].append(new)
                do { try saved.save() } catch { lastError = "Couldn't save: \(error.localizedDescription)" }
            }
        }
        let buttons = draft.keyButtons[mouse] ?? []
        heldSide = Set(buttons.indices.filter { i in buttons[i].key.map(keys.contains) ?? false })
    }

    private func showScroll(_ direction: Int) {
        scroll = direction
        scrollReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.scroll = 0 }
        scrollReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: reset)
    }

    /// Stops launching at login, removes MouseKit's key remaps and permission grants, then quits.
    func unregister() {
        try? SMAppService.mainApp.unregister()
        clearKeyRemaps()
        resetPermissions(["Accessibility", "ListenEvent"])
        NSApp.terminate(nil)
    }

    /// A grant left over from an older build (different signature) shows as "on" in System Settings but doesn't apply.
    /// If we aren't trusted there is no working grant to lose, so drop the stale row; the prompt then adds a fresh one.
    func dropStaleAccessibilityGrant() {
        #if !DEBUG   // an Xcode build is always ad-hoc (untrusted) and shares the bundle id: it would wipe the installed app's valid grant
        guard !trusted else { return }
        resetPermissions(["Accessibility"])
        #endif
    }

    private func resetPermissions(_ services: [String]) {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for service in services {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            p.arguments = ["reset", service, id]
            try? p.run()
            p.waitUntilExit()
        }
    }

    /// Accessibility can be granted at any time in System Settings; poll cheaply until it is.
    private func startTapWhenTrusted() {
        if EventTapper.isTrusted(prompt: false), tapper.start() { trusted = true; return }
        trusted = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startTapWhenTrusted() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Headless mode for scripts/uninstall.sh: put macOS back as it was, drop remaps, permissions and login item, quit.
        if CommandLine.arguments.contains("--reset-and-quit") {
            model.restoreOriginal()
            model.unregister()
            return
        }
        #if !DEBUG   // dev builds run from Xcode's build folder
        if moveToApplicationsIfNeeded() { return }
        #endif
        if !model.trusted {
            // Wait past one trust poll (2 s) so a login-time blip isn't mistaken for a stale grant and wiped.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [model] in
                guard !model.trusted else { return }
                model.dropStaleAccessibilityGrant()
                model.requestAccessibility()
            }
        }
        showSettings()
    }

    /// However MouseKit was installed (zip, drag, script), it lives in /Applications so permissions, the login item
    /// and the uninstaller always find the same copy. Returns true when it relaunched from there and is quitting.
    private func moveToApplicationsIfNeeded() -> Bool {
        let current = Bundle.main.bundleURL
        let target = URL(filePath: "/Applications/MouseKit.app")
        guard current.deletingLastPathComponent().path != "/Applications" else { return false }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Move MouseKit to Applications?"
        alert.informativeText = "MouseKit works best from the Applications folder, where macOS permissions, launch at login and the uninstaller expect it."
        alert.addButton(withTitle: "Move to Applications")
        alert.addButton(withTitle: "Not Now")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        do {
            // An older copy is usually still running in the menu bar; relaunching would just bring it to the front.
            let me = ProcessInfo.processInfo.processIdentifier
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").filter { $0.processIdentifier != me }
            others.forEach { $0.terminate() }
            // isTerminated only updates while the run loop runs, so spin it instead of sleeping. 10 s leaves time for an "unsaved changes" dialog.
            for _ in 0..<100 where others.contains(where: { !$0.isTerminated }) { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
            if others.contains(where: { !$0.isTerminated }) {
                throw CocoaError(.userCancelled, userInfo: [NSLocalizedDescriptionKey: "The running MouseKit didn't quit (it may be waiting on a dialog). Quit it from the menu bar and try again."])
            }
            // Copy beside the target first, then swap, so a failed copy never removes the installed app.
            let staged = target.deletingLastPathComponent().appending(path: ".MouseKit-new.app")
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.copyItem(at: current, to: staged)
            let x = Process()
            x.executableURL = URL(filePath: "/usr/bin/xattr")
            x.arguments = ["-dr", "com.apple.quarantine", staged.path]   // unsigned app: skip Gatekeeper's block
            try? x.run(); x.waitUntilExit()
            if FileManager.default.fileExists(atPath: target.path) {
                _ = try FileManager.default.replaceItemAt(target, withItemAt: staged)
            } else {
                try FileManager.default.moveItem(at: staged, to: target)
            }
            try? FileManager.default.trashItem(at: current, resultingItemURL: nil)
            NSWorkspace.shared.openApplication(at: target, configuration: .init()) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return true
        } catch {
            let fail = NSAlert(error: error)
            fail.messageText = "Couldn't move MouseKit to Applications"
            fail.runModal()
            return false
        }
    }

    func showSettings() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ContentView(model: model)))
            w.title = "MouseKit"
            w.setContentSize(NSSize(width: 760, height: 560))
            w.styleMask.insert(.fullSizeContentView)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)   // Dock icon + ⌘-Tab while the window is open
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        model.windowVisible = true
    }

    func windowWillClose(_ notification: Notification) {
        model.windowVisible = false
        NSApp.setActivationPolicy(.accessory)   // back to menu bar only
    }

    /// Clicking the Dock icon brings the window back (also when it is minimized).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) { model.refreshSystem() }

    func applicationWillTerminate(_ notification: Notification) { model.clearKeyRemaps() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { confirmDiscard() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        confirmDiscard() ? .terminateNow : .terminateCancel
    }

    /// Returns true when it is OK to continue closing (nothing unsaved, or user chose Discard).
    private func confirmDiscard() -> Bool {
        guard model.isDirty else { return true }
        showSettings()
        let alert = NSAlert()
        alert.messageText = "You have unsaved changes"
        alert.informativeText = "Discard them, or cancel to go back and keep editing."
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        model.discard()
        return true
    }
}

struct MenuContent: View {
    @Bindable var model: AppModel
    let openSettings: () -> Void

    var body: some View {
        Text(!model.trusted ? "Needs Accessibility permission" : model.paused ? "Paused" : "Active")
        Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
        Divider()
        Button("Open Settings…", action: openSettings).keyboardShortcut(",")
        Button(model.paused ? "Resume" : "Pause") { model.paused.toggle() }
        Toggle("Launch at Login", isOn: Binding(get: { model.loginStatus == .enabled }, set: model.setLaunchAtLogin))
        Button("Restore Original Settings…") {
            openSettings()
            model.askRestore = true
        }
        Divider()
        Button("Quit MouseKit") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
