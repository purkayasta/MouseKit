# MouseKit: a native macOS remapper for third-party mice

Status: built, working on the UGREEN M571S, installable by anyone. Open items are in "Still open" below.

## Context
macOS has no setting for the extra buttons on third-party mice. Worse, some mice (the test mouse is a UGREEN M571S on Bluetooth, vendor 0x32C2, product 0x6621) send their side buttons as **keyboard keystrokes** (⌃← and ⌃→), which macOS turns into "switch desktop". MouseKit is a small native menu bar app that:
1. Detects any external mouse and ignores the trackpad.
2. Shows the mouse's buttons in a live diagram that lights up on clicks, scrolls and side-button presses.
3. Remaps buttons 3 and up to actions, including side buttons that send keystrokes.
4. Edits the **system's own** scroll and primary-button settings, so MouseKit and System Settings never disagree.
5. Applies changes only on Save, and warns before unsaved changes are lost.
6. Runs at login, lives in the menu bar, and removes every trace of itself on uninstall.

Apple frameworks only, no third-party packages, no network code.

## Decisions (confirmed with the user)
- **Two permissions.** Accessibility is required (event tap + posting keystrokes). Input Monitoring is optional and only used to see keystroke-style side buttons apart from the keyboard. (The first plan said Accessibility only; that was wrong for mice like the M571S.)
- **Left/right buttons:** one control, "Primary button: Left / Right", writing the system setting. Other actions are disabled for them, with the reason "macOS only supports swapping these."
- **Scrolling:** reads and writes the system natural-scrolling and scroll-speed settings. Direction stays shared with the trackpad, as in macOS. No event-tap scroll handling.
- **Real mouse buttons 3+:** the event tap swallows the click and runs the action.
- **Keystroke side buttons:** per-device `hidutil` remap to a spare key (F13–F19), then the event tap catches that key and runs the action. Only keys from the matched vendor/product ID are remapped (a keyboard sharing a combo receiver's ID is not supported, see Known limits). Only side buttons given an action are remapped.
- **Learning is automatic:** with Input Monitoring on, a key not seen before from the shown mouse is added and saved at once as a side button (action Default, so nothing changes until the user picks one). The learner matches only devices that are mice (same Generic Desktop / Mouse match as `DeviceMonitor`), so a keyboard on the same receiver isn't learned. `Config.newSideButton` holds the "is this key new" rule and is unit-tested.
- **Unsaved changes:** closing the window or quitting asks Discard or Cancel.
- **Distribution:** unsigned. A prebuilt zip for people without Xcode, plus a build-from-source path. No Apple Developer account, so no notarization.
- **Uninstall resets everything:** original system settings, remaps, login item, permissions, then the app and its data.

## Permissions and why
| Permission | Why | Without it |
|---|---|---|
| Accessibility (required) | The active `CGEventTap` swallows mapped buttons and keys; actions send keystrokes with `CGEventPost`. | Nothing is remapped |
| Input Monitoring (optional) | `IOHIDManager` on the mouse's keyboard interface, to learn keystroke side buttons and light them in the diagram. | Keystroke side buttons aren't learned |
| Login Items approval (maybe, once) | `SMAppService.mainApp.register()` can report `.requiresApproval`. | No launch at login |
| None for system prefs | Scroll and primary-button prefs belong to the user's account. | n/a |

Device discovery reads properties only (including the HID report descriptor) and needs no permission.

## Layout (current)
```
MouseKit.xcodeproj                 // Xcode project, scheme MouseKit, bundle id app.mousekit.MouseKit
MouseKit/
  MouseKitApp.swift                // @main, MenuBarExtra, AppModel, AppDelegate (quit guard, --reset-and-quit)
  DeviceMonitor.swift              // IOHIDManager: connected mice, button count from the report descriptor
  SystemMouseSettings.swift        // read/write system scroll + primary-button prefs; OriginalSettings backup
  EventTapper.swift                // CGEventTap: buttons 3+, and the spare F-keys
  SideButtons.swift                // KeyLearner (IOHIDManager) + KeyRemapper (hidutil)
  Visualizer.swift                 // MouseActivity (listen-only tap) + live MouseDiagram
  Action.swift                     // enum Action, perform()
  Config.swift                     // mappings + keyButtons, JSON load/save, deviceMatching, F13–F19 slots
  ContentView.swift                // settings UI, draft vs saved, status panel
  Assets.xcassets                  // AppIcon
MouseKitTests/                     // Swift Testing: Config, DeviceMonitor, SideButton, EventTapper (real CGEvents)
scripts/
  install.sh                       // installs prebuilt app next to it, else builds from source (signs if a cert exists)
  uninstall.sh                     // full reset + removal
  package.sh                       // builds Apple silicon Release app, signs it -> dist/MouseKit-<version>.zip
  make-signing-cert.sh             // one-time: self-signed code-signing cert in its own keychain
  sign.sh                          // signs an app with that cert (no-op without it)
  make-icon.swift                  // draws the 1024px icon in code
README.md, INSTALL.md              // user docs
docs/PLAN.md, docs/icon.png
```
Data lives in `~/Library/Application Support/MouseKit/`: `config.json` and `original-system-settings.json` (the user's settings from before MouseKit first touched anything).

## Steps (build order)

### Step 1: Toolchain and project  ✅
- Folder `MouseKit`, `git init`, `.gitignore` (`build/`, `DerivedData/`, `xcuserdata/`, `*.app`, `dist/`).
- Started as a SwiftPM package; a stale Command Line Tools interface broke `swift build`, so the project moved to a standard Xcode project (Xcode 27.2). macOS 27+ only, Apple silicon only, Swift 6, default isolation MainActor, App Sandbox off, `LSUIElement`.
- Check: `xcodebuild -scheme MouseKit build` succeeds.

### Step 2: Menu bar scaffold  ✅
- `MenuBarExtra` plus a settings window. Check: the icon appears in the menu bar.

### Step 3: Spike the system preference keys  ✅
- Natural scrolling: `com.apple.swipescrolldirection`, applied live through the private `setSwipeScrollDirection` (PreferencePanesSupport), with the preference plus distributed notification as fallback.
- Scroll speed: `com.apple.scrollwheel.scaling`, plus `IOHIDSetAccelerationWithKey`.
- Primary button: `HIDPointerButtonMode` through IOHID. Locked by MDM policy when `HIDDisallowRemappingOfPrimaryClick` is set.
- Scroll speed and primary button now use the supported `IOHIDEventSystemClient` property API (the deprecated `NXOpenEventStatus` / `IOHIDGet/SetParameter` calls are gone, so the build has no warnings). Scroll speed is stored as 16.16 fixed point.
- `shortcut: natural scrolling still uses a private symbol, fall back to "applies after re-login" if macOS removes it.`

### Step 4: Mouse detection (`DeviceMonitor`)  ✅
- `IOHIDManager` matches Generic Desktop / Mouse, skips built-in devices and anything named "trackpad".
- Button count comes from parsing the **report descriptor** property, which needs no permission. (Reading elements returns nothing without Input Monitoring, which was the original "no extra buttons" bug.) No descriptor means assume 5.
- Descriptors declare button slots, not physical buttons, so the UI lists buttons 3–5 and higher ones only once pressed.
- Mice with vendor/product 0:0 are keyed by name. `sendsKeys` marks mice that also expose a keyboard interface.
- Check: parser tests use the M571S's real descriptor (8 slots) and other brands' encodings.

### Step 5: System settings bridge (`SystemMouseSettings`)  ✅
- Reads and writes the Step 3 keys and applies them live. Outside changes refresh fields without unsaved edits; edited fields keep the edit.
- `OriginalSettings` records the user's values once, for "Restore Original Settings" and uninstall.

### Step 6: Actions, config, event tap  ✅
- `Action`: Default, Do nothing, Middle click, Back/Forward, Mission Control, App Exposé, Previous/Next Space, Show Desktop, Launchpad, Copy, Paste, Undo, Redo, Screenshot, custom shortcut. Events carry a synthetic marker so the tap ignores them.
- `Config`: `mappings` (vendor:product → HID button → action) and `keyButtons` (learned side buttons per mouse). Older files still load; an unreadable file is kept as `.corrupt`.
- `EventTapper`: swallows mapped `otherMouse*` events, acts on press, re-enables after timeout, reports presses for "press to identify". For the spare F-keys it acts only on the first `keyDown` (macOS key repeat is swallowed, so holding a side button runs the action once).
- `shortcut: one mapping for all external mice, add per-device routing if two configured mice are used at once.`

### Step 7: Settings UI  ✅
- Sidebar of mice, detail form: primary button, buttons 3+, scrolling, side buttons, status panel (Accessibility, Input Monitoring, login item, Unregister).
- Draft vs saved: Save (⌘S) is a prominent toolbar button that turns blue as soon as there is a change and is grey and disabled otherwise. Close and Quit go through the Discard/Cancel guard.

### Step 8: Menu bar and launch at login  ✅
- Status line, Open Settings, Pause/Resume, Launch at Login (`SMAppService`), Quit through the guard. Pause also clears the remaps.
- One install location: `/Applications/MouseKit.app`. `install.sh` puts it there; an app opened from anywhere else (release builds only) offers to move itself there, strips the quarantine flag and relaunches. Because the menu bar app is usually already running, the move first asks any other running copy to quit (spinning the run loop up to 10 s, since `isTerminated` only updates while it runs), then copies to `/Applications/.MouseKit-new.app` and swaps it in, so a failed copy never removes the installed app. `uninstall.sh` removes `/Applications` and `~/Applications` copies and lists any others it finds.
- Menu-bar-only app (`LSUIElement`) that switches to a regular app, with a Dock icon and ⌘-Tab, while the settings window is open, and back when it closes. Clicking the Dock icon reopens the window.

### Step 9: Keystroke side buttons  ✅
Findings on the M571S: left/right/wheel-click are mouse buttons 1/2/3 (the descriptor's 8 is slots, 5 physical). The two side buttons are **not** mouse buttons: the mouse's keyboard interface sends ⌃← (usages 0xE0+0x50) and ⌃→ (0xE0+0x4F).
- `KeyLearner` records the usages per press; new keys are saved as side buttons automatically.
- `KeyRemapper` runs `hidutil property --matching <device> --set UserKeyMapping`, mapping the key to a spare F13–F19. Not persistent, so re-applied on every connect, pause toggle and save; cleared on pause, quit and unregister.
- The tap swallows the spare key and runs the action once per press (repeats ignored). Modifiers are left alone. While paused the tap's key map is empty, so real F13–F19 keys pass through.
- Check: with a mapping saved, `hidutil property --matching … --get UserKeyMapping` shows the remap and the side button runs its action instead of switching desktops.
- Root cause of the original "still switches desktops" report: no permissions could be granted because the build sat in `/tmp`, where System Settings couldn't pick it. Installed in `/Applications`, with both permissions granted, it learned both buttons (Back/Forward) and the remap applied.

### Step 10: Live diagram  ✅
- `MouseActivity` (listen-only tap, only while the window is open) lights left/right/wheel/side buttons and shows scroll direction. Side buttons light via a second `KeyLearner`.

### Step 11: Work with any mouse  ✅
- Nothing in the code is UGREEN-specific; keys are `vendor:product`.
- `Config.deviceMatching` builds the IOHID/`hidutil` match: vendor and product IDs, or the product **name** for mice that report no IDs. Both the learner and the remapper use it, so name-keyed mice are no longer skipped.
- Check: unit test for both forms. Only the UGREEN has been tested on hardware.

### Step 12: App icon  ✅
- `scripts/make-icon.swift` draws it in code: a tilted white mouse with glowing yellow and green side buttons, cyan wheel, speed arcs and sparkles on a violet → magenta → orange gradient. Exported to all ten sizes in `AppIcon.appiconset`.

### Step 13: Install, uninstall, package  ✅
- `scripts/install.sh`: uses `MouseKit.app` next to it (prebuilt zip) or builds from source with Xcode; compares the new app's designated requirement with the installed one and resets the Accessibility / Input Monitoring grants only if the identity differs; copies to `/Applications/MouseKit.app.new` first and swaps it in (a failed copy never leaves the Mac without an app), strips the quarantine flag (unsigned app), opens it, prints the permission steps.
- `scripts/package.sh`: Apple silicon (arm64) Release build, debug info stripped (`strip -S -x`, so the zip carries no build-machine paths or account name; the script refuses to package if `$HOME/` is still in the binary), signed, zipped with both scripts into `dist/MouseKit-<version>.zip`.
- Versioning: semantic version in `MARKETING_VERSION` (Xcode project, currently 1.0.0) is the single source of truth. The build number (`CURRENT_PROJECT_VERSION`) is the git commit count, set by `package.sh`. The menu bar menu shows "Version 1.0.0 (N)". Release = bump `MARKETING_VERSION`, run `package.sh`, tag `vX.Y.Z`.
- `scripts/uninstall.sh`: quits the app, runs it headless with `--reset-and-quit` (restore original settings, clear remaps, unregister login item, reset Accessibility and Input Monitoring), repeats `tccutil reset` as a fallback, then deletes the app (and a leftover `.MouseKit-new.app`), its data, preferences, caches and saved state. It keeps the optional signing keychain and prints the command to delete it. `sign.sh` shows `codesign` errors instead of hiding them.
- Check: uninstall run on the dev Mac left no app, no data folder, an empty remap, and scroll settings at their original values.

### Step 14: Documentation  ✅
- `README.md` (emoji style, how it works, honest permissions table, limits) and `INSTALL.md` (prebuilt vs Xcode, permissions, troubleshooting).

### Step 15: Stable signing  ✅
- Problem: ad-hoc signing makes the code requirement a per-build hash, so after any rebuild the old Accessibility switch stays on in System Settings but no longer applies (confirmed in the system log: "Failed to match existing code requirement").
- Fix: `scripts/make-signing-cert.sh` creates a free self-signed code-signing certificate ("MouseKit Local Signing") in its own keychain (`~/Library/Keychains/MouseKit-signing.keychain-db`, empty password, login keychain untouched). `scripts/sign.sh` signs an app with it; `install.sh` and `package.sh` call it when the certificate exists.
- The requirement becomes `identifier "app.mousekit.MouseKit" and certificate leaf = H"<cert hash>"`, identical across rebuilds (checked with two builds and a source change in between), so macOS keeps the permission grants.
- Without the certificate the build stays ad-hoc, and `install.sh` resets the old grant so the user re-adds it once. The status panel explains how.
- Switching identity (ad-hoc to certificate, or between certificates) leaves the old row "on" but not applied. Two fixes: `install.sh` resets when the designated requirement differs (ad-hoc prints it as `# designated => cdhash …`, with a leading `#`), and in release builds the app drops its own Accessibility entry when it is still untrusted 3 s after launch (no working grant to lose), then prompts. Debug builds skip that: they are always ad-hoc and share the bundle id, so they would wipe the installed app's valid grant.
- Prebuilt zips signed with the maker's certificate keep one identity across updates for everyone who installs them. Not Developer ID signed or notarized, so Gatekeeper still treats it as unidentified; `install.sh` strips the quarantine flag.
- Check: `codesign -dr - MouseKit.app` shows the `certificate leaf` requirement and `codesign --verify --deep --strict` passes.

### Step 16: Verify end to end
1. `xcodebuild -scheme MouseKit test`: 18 tests pass.
2. `scripts/package.sh`, unzip, `./install.sh` (ideally on a Mac without Xcode), grant both permissions, reopen. Confirmed working from the zip.
3. The mouse is listed; each button lights in the diagram when pressed.
4. Map a side button to Mission Control: nothing changes before Save; after Save it opens Mission Control and no desktop switch happens.
5. Natural scrolling, scroll speed and primary button changed in MouseKit match System Settings, and the reverse.
6. Close or quit with unsaved changes: Cancel keeps them, Discard drops them.
7. Turn the mouse off and on: the row returns with its mapping and the remap is re-applied.
8. Launch at Login survives logout.
9. `./uninstall.sh`: app, data, remaps and grants are gone; settings are back to the originals.

Steps 1–14 are verified on the dev Mac with the M571S except where noted in "Still open". Checks 7 and 8 in this list (reconnect re-apply, login item across logout) have not been run end to end, and check 2 hasn't been run on a Mac without Xcode.

## Still open
- Install from the prebuilt zip has been confirmed working by the user (not on a Mac known to lack Xcode). `uninstall.sh`'s headless reset timing is untested on a clean Mac (it waits 15 s, then removes everything regardless).
- Name-keyed mice (no vendor/product IDs) are untested on hardware.

## Known limits (shortcuts)
- Seven remapped keystroke-style side buttons across all mice (F13–F19). Two buttons sending the same key with different modifiers can't be told apart.
- Real mouse-button mappings merge across mice: CGEvents don't say which mouse sent them.
- Side buttons that send media-style keys (consumer page, for example Back/Forward) aren't learned; the learner only listens to the keyboard page.
- Gaming keyboards that expose a mouse interface appear as mice.
- A keyboard sharing a mouse's vendor/product ID (combo receivers) isn't supported: `hidutil --matching` uses the IDs only, so a remapped key can change on the keyboard too. Learning is mouse-only.
- The tap can't tell which keyboard sent a key, so real F13–F19 keys trigger a mapped side button while MouseKit isn't paused.
- DPI and other buttons handled inside the mouse never reach macOS.
- Secure text fields block synthetic keystrokes, so keyboard-shortcut actions do nothing there.

## Concurrency
- All app state, the event taps and the IOHID callbacks run on the main thread (taps and managers are scheduled on the main run loop). Swift 6 strict concurrency with main-actor default isolation enforces this; `MainActor.assumeIsolated` in the C callbacks is valid because of it.
- Nothing blocks the main thread on other work: `hidutil` runs on one serial background queue (`KeyRemapper`), so remaps apply in order and the taps never stall behind them. The queue never waits on main, so the `waitUntilApplied()` call at quit/uninstall cannot deadlock.
- No locks, semaphores or shared mutable state between threads. Once remaps are cleared for quit/uninstall, `shuttingDown` stops a late device callback from re-applying them.
- Left as is: the short `tccutil` and `xattr` calls (one-off, on unregister, on move-to-Applications, and the stale-grant reset at launch) still wait on the main thread. The move-to-Applications wait for the old copy spins the run loop rather than blocking it.

## Skipped
- Mouse-only scroll override.
- Arbitrary actions on left/right click.
- Per-app profiles.
- DPI and firmware control.
- Pointer speed.
- Notarization.

## Risks
- **Rebuilds and permissions:** solved by Step 15 for signed builds; ad-hoc builds (including every Xcode run) still lose the grant on every rebuild.
- **Stale-grant reset timing:** the launch-time reset runs 3 s after launch and only if the app is still untrusted (the trust poll runs every 2 s), so a brief false at login doesn't clear a valid grant. Not tested at a real login.
- **Certificate:** the self-signed certificate lives only on the machine that created it (valid 10 years). Rebuilding on another machine without it gives a different identity, so users re-grant once when they switch to a zip from a different signer.
- **Private API:** `setSwipeScrollDirection` (PreferencePanesSupport) applies natural scrolling live. If macOS removes it, the setting falls back to a preference write plus notification.
- **Primary-button swap:** locked by MDM policy on managed Macs; the control is disabled then.
- **Remap lifetime:** `hidutil` remaps are lost on mouse reconnect or wake; MouseKit re-applies them on every device change.
