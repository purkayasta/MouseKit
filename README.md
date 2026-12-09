<p align="center"><img src="docs/icon.png" width="160" alt="MouseKit icon"></p>

<h1 align="center">MouseKit</h1>
<p align="center"><b>🖱️ The side-button settings Apple forgot to ship. ✨</b><br>A tiny native menu bar app that finally lets your third-party mouse use all its buttons on macOS.</p>

```
            ✦                     ✦
        ┌───────┬───────┐
        │   L   │   R   │      ← macOS: "that's a mouse. done."
        │      ▐█▌      │
   ▐▌ ◄─┤  side button  │      ← MouseKit: "oh, you want these to do things?"
   ▐▌ ◄─┤  side button  │
        │               │
        └───────────────┘
```

## 🤔 Why this exists

macOS has no setting for the extra buttons on a third-party mouse. Worse, some mice (our test subject was a UGREEN M571S) don't send "button 4 / button 5" at all. They pretend to be a **keyboard** and type <kbd>⌃</kbd><kbd>←</kbd> / <kbd>⌃</kbd><kbd>→</kbd>, which macOS happily turns into *switch desktop*. You press "Back", your whole screen slides away.

MouseKit catches those presses and gives them a real job. 💪

## 🚀 What it does

- 🔍 **Finds your mouse**, ignores the trackpad, and shows a live diagram that lights up as you click, scroll and press the side buttons.
- 🎯 **Remaps buttons 3 and up** to Back, Forward, Mission Control, Previous/Next Space, Show Desktop, Copy, Paste, Undo, Redo, Screenshot, middle click, or **any shortcut you record**.
- 🐴 **Tames keystroke-sending side buttons** by remapping them only on that mouse. Your real keyboard is never touched, unless it shares a receiver (same USB ID) with the mouse. Keyboard and mouse on one combo receiver aren't supported. Real F13–F19 keys also trigger a mapped side button while MouseKit isn't paused.
- ⚙️ **Edits the real system settings** for natural scrolling, scroll speed and left/right primary button, so MouseKit and System Settings never disagree.
- 💾 **Nothing happens until you Save.** The Save button turns 🔵 blue the moment you change something, and MouseKit warns you before throwing away unsaved changes.
- 📌 **Lives in the menu bar**, and shows up in the Dock (and ⌘-Tab) only while its window is open. It can launch at login and has a pause switch.
- 🧹 **Leaves no trace.** Uninstall puts every setting back the way it found it.

## 🎩 How the trick works

```
 side button ──► mouse sends ⌃← as a KEYBOARD ──► macOS: "switch desktop!"   ❌

 side button ──► mouse sends ⌃←
                      │
                      ▼  hidutil remaps it, on that one mouse only
                    F13  ──► MouseKit's event tap catches it ──► your action ✅
```

Real mouse buttons (4, 5, …) take the shorter route: an event tap swallows the click and runs your action instead.

## 📦 Install

See **[INSTALL.md](INSTALL.md)**. Short version:

```bash
./install.sh        # from the prebuilt zip, no Xcode needed
scripts/install.sh  # from source (needs Xcode)
```

Then give it **Accessibility** (and **Input Monitoring** for keystroke-style side buttons) in System Settings. macOS makes you do that part yourself.

## 🗑️ Uninstall

```bash
./uninstall.sh      # or scripts/uninstall.sh
```

Restores your original scroll and primary-button settings, clears the remaps, login item and permissions, then deletes the app and its data. The optional local signing certificate (see INSTALL.md) is kept, and the script tells you how to delete it.

## 🔐 Permissions, honestly

| Permission | Why | Without it |
|---|---|---|
| Accessibility | Event tap that swallows mapped buttons and sends keystrokes | Nothing is remapped |
| Input Monitoring | Tell the mouse's own keystrokes apart from the keyboard's | Keystroke-style side buttons can't be learned |

MouseKit has no network code, no analytics and no third-party packages. It only uses Apple frameworks.

## ⚠️ Good to know

- Needs macOS 27 or later. Unsigned, so macOS may warn the first time (see INSTALL.md).
- Up to seven remapped keystroke-style side buttons are supported across all your mice.
- Button mappings for real mouse buttons are shared across mice. Two mice with different mappings for the same button will conflict.
- Side buttons that send media-style keys (Back/Forward on the consumer page) aren't learned yet.
- A remapped side button sends F13–F19 to MouseKit's event tap, which can't tell which keyboard sent a key. While MouseKit isn't paused, a real F13–F19 key on your keyboard triggers the same action. Pause gives those keys back.
- A keyboard and mouse that share one receiver (same USB ID, as with some combo receivers) aren't supported: the keyboard's keys can be remapped too. Learning ignores such keyboards, but the remap can't tell them apart.
- Holding a side button runs its action once, not on every key repeat.
- "Permission shows as on but isn't granted" after an update: MouseKit now clears its own stale entry when it starts without Accessibility. Grant it again once (see INSTALL.md).

## 🗂️ Project layout

| Path | What lives there |
|---|---|
| `MouseKit/` | The app (SwiftUI + IOKit + CGEvent tap) |
| `MouseKitTests/` | Unit tests |
| `scripts/` | `install.sh`, `uninstall.sh`, `package.sh`, `make-signing-cert.sh` + `sign.sh` (optional stable signing), and `make-icon.swift` (the icon is drawn in code) |
| `docs/PLAN.md` | Original design notes |
| `LICENSE` | MIT |

## 📄 License

[MIT](LICENSE). Use it, change it, share it.
