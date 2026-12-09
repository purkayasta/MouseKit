# 📦 Installing MouseKit

✅ Requires macOS 27 or later.
⚠️ MouseKit is unsigned, so macOS may warn about it the first time (see Troubleshooting).

## 🎁 Option 1: Prebuilt app (no Xcode needed)

1. Get `MouseKit-<version>.zip` (for example `MouseKit-1.0.0.zip`) and unzip it.
2. Open Terminal in the unzipped `MouseKit` folder and run:
   ```
   ./install.sh
   ```
   This copies `MouseKit.app` to `/Applications` and opens it.
3. Grant the permissions (see below), then quit and reopen MouseKit once. 🎉

Prefer no script? Double-click `MouseKit.app` from wherever it is. MouseKit offers to move itself to `/Applications`, which is where it always lives, however it was installed. (If macOS blocks the first launch, see Troubleshooting.)

## 🛠️ Option 2: Build from source (needs Xcode)

1. Install Xcode from the App Store and open it once to accept the licence.
2. Clone or download this repository.
3. From the repository root, run:
   ```
   scripts/install.sh
   ```
   It builds a Release copy, installs it to `/Applications` and opens it.
4. Grant the permissions (see below), then quit and reopen MouseKit once.

To make the prebuilt zip for other people: `scripts/package.sh` creates `dist/MouseKit-<version>.zip`. The version is `MARKETING_VERSION` in the Xcode project (target settings → General → Version); the build number is the git commit count. MouseKit shows both in its menu bar menu.

**Optional, recommended:** run `scripts/make-signing-cert.sh` once before installing. It creates a free self-signed certificate on your Mac, and `install.sh` and `package.sh` then sign with it. macOS keeps your Accessibility and Input Monitoring permissions across rebuilds, so you only grant them once.

## 🔐 Permissions

macOS only lets you grant these by hand. Open System Settings → Privacy & Security, click **+**, pick MouseKit from Applications and switch it on:

| Permission | Needed for |
|---|---|
| Accessibility | Required. Remapping side buttons that send mouse-button clicks, and running actions. |
| Input Monitoring | Only for side buttons that send keystrokes (for example ⌃←/⌃→, which macOS otherwise treats as a desktop switch). |

Then quit and reopen MouseKit so the permissions take effect.

## 🖱️ Using it

Open MouseKit from the menu bar icon, press each side button once so it is learned, pick an action, and click **Save**. The button turns blue as soon as there is something to save.

## 🗑️ Uninstalling

Run `./uninstall.sh` (from the zip folder) or `scripts/uninstall.sh` (from the repository). It restores your original scroll and primary-button settings, removes the side-button remaps, login item and permissions, and deletes the app and its data. If you created the optional signing certificate, it is kept (a later install would need it again); the script prints the command to delete it: `security delete-keychain ~/Library/Keychains/MouseKit-signing.keychain-db`.

## 🩺 Troubleshooting

- 🚫 **"MouseKit can't be opened because it is from an unidentified developer"**: right-click the app → Open → Open. Or run `xattr -dr com.apple.quarantine /Applications/MouseKit.app`.
- 🔎 **MouseKit isn't in the permission list**: use **+** and choose it from `/Applications`. Apps in other folders (such as Downloads or temporary build folders) are hard to find there.
- 🔄 **Permission shows as on but MouseKit says it isn't granted**: macOS ties a permission to the app's signing identity. When the identity changes (an ad-hoc build, or switching between ad-hoc and the local certificate), the old switch stays on but stops applying. `install.sh` clears the old grant when it sees the identity changed, and MouseKit clears its own stale entry when it starts without Accessibility. Quit and reopen MouseKit, then switch Accessibility on once. If it still shows as on but isn't granted, select MouseKit in the list, click **−**, then add it again with **+**. With the signing certificate (see above) the identity stays the same, so this happens only once. Builds run from Xcode are ad-hoc signed, so they need the grant again after each build.
- 🧩 **Moving to Applications**: if an older MouseKit is running, MouseKit asks it to quit first (it may show an "unsaved changes" dialog), then replaces the app and relaunches. If the old copy doesn't quit within about 10 seconds you get an error; quit it from the menu bar and try again.
- ⌨️ **A real F13–F19 key triggers a side-button action**: MouseKit uses those keys internally for remapped side buttons and can't tell which keyboard sent one. Use **Pause** from the menu bar to give them back.
- 🔗 **Keyboard and mouse on one combo receiver**: not supported. They share a USB ID, so a remapped key can change on the keyboard too.
- 🖲️ **Side button still switches desktops**: check that Input Monitoring is on, press the button with the MouseKit window open so it is learned, give it an action, and Save.
- 🔌 **Remap lost after the mouse reconnects**: MouseKit re-applies it automatically on reconnect. If it doesn't, quit and reopen the app.
