import AppKit
import ServiceManagement
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(model.devices.mice, selection: $model.selectedMouse) { mouse in
                Label(mouse.name, systemImage: "computermouse").tag(mouse.id)
            }
            .overlay {
                if model.devices.mice.isEmpty {
                    ContentUnavailableView("No Mouse", systemImage: "computermouse",
                                           description: Text("Connect a USB or Bluetooth mouse."))
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            Form {
                statusSection
                if let mouse = model.shownMouse {
                    buttonsSection(mouse)
                }
                primarySection
                scrollSection
                generalSection
                if let error = model.lastError {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                }
            }
            .formStyle(.grouped)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Save", action: model.save)
                    .buttonStyle(.borderedProminent)
                    .tint(model.isDirty ? .blue : .gray)   // blue as soon as there is something to save
                    .keyboardShortcut("s")
                    .disabled(!model.isDirty)
                    .help(model.isDirty ? "Apply your changes" : "No unsaved changes")
            }
        }
        .alert("Unregister MouseKit?", isPresented: $model.askUnregister) {
            Button("Unregister and Quit", role: .destructive, action: model.unregister)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Stops launching at login, removes MouseKit's Accessibility and Input Monitoring permissions and its side-button remaps, then quits. Your button mappings are kept.")
        }
        .alert("Restore original settings?", isPresented: $model.askRestore) {
            Button("Restore", role: .destructive, action: model.restoreOriginal)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes all button mappings and puts scrolling and the primary button back to how they were before MouseKit.")
        }
    }

    // MARK: Sections

    private var statusSection: some View {
        Section {
            Label(model.trusted ? "All set — required permissions granted" : "Action needed — grant Accessibility below",
                  systemImage: model.trusted ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(model.trusted ? .green : .orange)
            permissionRow("Accessibility", granted: model.trusted, note: model.trusted ? "Required: catches button presses and sends your actions."
                              : "Required. Switched on but still not granted? Quit and reopen MouseKit and switch it on again. If that doesn't help, select it in the list, click −, then add it with +. This happens after an update changes the app's signature.",
                          pane: "Privacy_Accessibility")
            permissionRow("Input Monitoring", granted: model.inputMonitoring, note: "Optional: only used to learn side buttons that send keystrokes.",
                          pane: "Privacy_ListenEvent")
            LabeledContent("Launch at login", value: model.loginStatus == .enabled ? "On" : "Off")
            LabeledContent("Remove MouseKit's permissions and login item") {
                Button("Unregister…") { model.askUnregister = true }
            }
        } header: {
            Text("Status")
        }
    }

    private func permissionRow(_ name: String, granted: Bool, note: String, pane: String) -> some View {
        LabeledContent {
            if granted {
                Label("Granted", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
                }
            }
        } label: {
            Text(name)
            Text(note)
        }
    }

    private func buttonsSection(_ mouse: DeviceMonitor.Mouse) -> some View {
        Section {
            HStack {
                Spacer()
                MouseDiagram(held: model.held, heldSide: model.heldSide, scroll: model.scroll)
                Spacer()
            }
            .padding(.vertical, 4)
            disabledRow("Button 1 · Primary click")
            disabledRow("Button 2 · Secondary click")
            let buttons = DeviceMonitor.visibleButtons(declared: mouse.buttonCount, pressed: model.pressed)
            if buttons.isEmpty {
                Text("This mouse reports no extra buttons.").foregroundStyle(.secondary)
            }
            ForEach(buttons, id: \.self) { n in
                ButtonRow(title: "Button \(n)",
                          detail: nil,
                          seen: model.pressed.contains(n),
                          action: binding(mouse: mouse.id, button: n),
                          enabled: model.trusted,
                          recording: Binding(get: { model.recordingButton == n },
                                             set: { model.recordingButton = $0 ? n : nil }))
                    .listRowBackground(model.lastPressed == n ? Color.accentColor.opacity(0.15) : nil)
            }
            ForEach(Array((model.draft.keyButtons[mouse.id] ?? []).enumerated()), id: \.offset) { i, key in
                HStack {
                    ButtonRow(title: "Side button \(i + 1)",
                              detail: "Sends \(key.display)",
                              seen: true,
                              action: keyBinding(mouse: mouse.id, index: i),
                              enabled: model.trusted,
                              recording: Binding(get: { model.recordingButton == -(i + 1) },
                                                 set: { model.recordingButton = $0 ? -(i + 1) : nil }))
                    Button("Forget", systemImage: "minus.circle") { forget(mouse: mouse.id, index: i) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .help("Forget this side button")
                }
            }
            if mouse.sendsKeys {
                if model.inputMonitoring {
                    Text((model.draft.keyButtons[mouse.id] ?? []).isEmpty
                         ? "Press each side button once — it appears here and lights up above."
                         : "Side button missing? Press it once and it appears here.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    LabeledContent {
                        Button("Allow…", action: model.requestInputMonitoring)
                    } label: {
                        Text("This mouse can send keystrokes from its side buttons")
                        Text("Allow Input Monitoring so MouseKit can see them apart from your keyboard.")
                    }
                }
            }
        } header: {
            Text(mouse.name)
        } footer: {
            Text("Press a button on the mouse to see it light up and find its row. Buttons like DPI are handled inside the mouse and never reach macOS.")
        }
    }

    private func keyBinding(mouse: String, index i: Int) -> Binding<Action> {
        Binding(get: { model.draft.keyButtons[mouse]?[i].action ?? .default },
                set: { model.draft.keyButtons[mouse]?[i].action = $0 })
    }

    private func forget(mouse: String, index i: Int) {
        model.draft.keyButtons[mouse]?.remove(at: i)
        if model.draft.keyButtons[mouse]?.isEmpty == true { model.draft.keyButtons[mouse] = nil }
    }

    private func disabledRow(_ title: String) -> some View {
        LabeledContent(title) {
            Text("macOS only supports swapping these").foregroundStyle(.secondary)
        }
        .disabled(true)
        .help("Use “Primary button” below. Remapping these could leave you unable to click.")
    }

    private var primarySection: some View {
        Section {
            Picker("Primary button", selection: $model.draftSystem.primaryIsRight) {
                Text("Left").tag(false)
                Text("Right").tag(true)
            }
            .disabled(SystemMouseSettings.primarySwapLocked)
        } footer: {
            if SystemMouseSettings.primarySwapLocked {
                Text("Your organization’s policy prevents changing the primary button.")
            } else {
                Text("This is the macOS setting, the same as System Settings → Mouse.")
            }
        }
    }

    private var scrollSection: some View {
        Section {
            Toggle("Natural scrolling", isOn: $model.draftSystem.naturalScrolling)
            // shortcut: range picked to cover System Settings' slider; widen if users report values above it.
            Slider(value: $model.draftSystem.scrollSpeed, in: 0...max(1.7, model.draftSystem.scrollSpeed)) {
                Text("Scrolling speed")
            } minimumValueLabel: { Text("Slow") } maximumValueLabel: { Text("Fast") }
        } header: {
            Text("Scrolling")
        } footer: {
            Text("macOS shares the scroll direction between mouse and trackpad. These are the System Settings values.")
        }
    }

    private var generalSection: some View {
        Section("General") {
            Toggle("Launch at login", isOn: Binding(get: { model.loginStatus == .enabled }, set: model.setLaunchAtLogin))
            if model.loginStatus == .requiresApproval {
                LabeledContent("Needs approval in Login Items") {
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            LabeledContent("Restore everything to how it was before MouseKit") {
                Button("Restore Original Settings…") { model.askRestore = true }
                    .disabled(model.original == nil)
            }
        }
    }

    private func binding(mouse: String, button: Int) -> Binding<Action> {
        Binding(
            get: { model.draft.mappings[mouse]?[button] ?? .default },
            set: { model.draft.mappings[mouse, default: [:]][button] = $0 == .default ? nil : $0
                   if model.draft.mappings[mouse]?.isEmpty == true { model.draft.mappings[mouse] = nil } }
        )
    }
}

struct ButtonRow: View {
    let title: String
    let detail: String?     // replaces the detected/not-detected line when set
    let seen: Bool
    @Binding var action: Action
    let enabled: Bool
    @Binding var recording: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Label(detail, systemImage: "keyboard").font(.caption).foregroundStyle(.secondary)
                } else {
                    Label(seen ? "Detected" : "Not detected yet — press it to confirm",
                          systemImage: seen ? "checkmark.circle.fill" : "questionmark.circle")
                        .font(.caption)
                        .foregroundStyle(seen ? .green : .secondary)
                }
            }
            Spacer()
            if case .shortcut = action {
                Button(recording ? "Press keys…" : "Record") { recording = true }
                    .background(ShortcutRecorder(isRecording: $recording) { action = $0 })
            }
            Picker("Action for \(title)", selection: $action) {
                ForEach(Action.groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Divider()
                let custom: Action = if case .shortcut = action { action } else { .emptyShortcut }
                Text(custom.title).tag(custom)
            }
            .labelsHidden()
            .fixedSize()
        }
        .disabled(!enabled)
        .help(enabled ? "" : "Grant Accessibility permission to remap this button.")
    }
}

/// Captures the next key combo while recording.
struct ShortcutRecorder: NSViewRepresentable {
    @Binding var isRecording: Bool
    let onRecord: (Action) -> Void

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        if isRecording, context.coordinator.monitor == nil {
            context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
                if event.keyCode != 53 {  // Esc cancels
                    onRecord(.shortcut(keyCode: event.keyCode,
                                       modifiers: CGEventFlags(rawValue: UInt64(mods.rawValue)).rawValue,
                                       display: Self.display(mods, event)))
                }
                isRecording = false
                return nil
            }
        } else if !isRecording, let m = context.coordinator.monitor {
            NSEvent.removeMonitor(m)
            context.coordinator.monitor = nil
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var monitor: Any? }

    private static func display(_ mods: NSEvent.ModifierFlags, _ e: NSEvent) -> String {
        var s = ""
        if mods.contains(.control) { s += "⌃" }
        if mods.contains(.option) { s += "⌥" }
        if mods.contains(.shift) { s += "⇧" }
        if mods.contains(.command) { s += "⌘" }
        // Arrows, F-keys, Space and Return give private-use or blank characters; name those by key code instead.
        let text = e.charactersIgnoringModifiers?.uppercased() ?? ""
        let printable = text.unicodeScalars.allSatisfy { !$0.properties.isWhitespace && !(0xF700...0xF8FF).contains($0.value) && $0.value > 0x20 }
        return s + (text.isEmpty || !printable ? "key \(e.keyCode)" : text)
    }
}
