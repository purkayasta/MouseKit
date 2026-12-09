import Foundation

/// A side button that sends keystrokes instead of a mouse-button event (e.g. UGREEN sends ⌃←).
struct KeyButton: Codable, Hashable {
    var usages: [Int]       // HID keyboard usages it sends (modifiers are ≥ 0xE0)
    var action: Action = .default

    /// The key (not modifier) that identifies this button.
    var key: Int? { usages.first { $0 < 0xE0 } }

    /// What it sends, e.g. "⌃←".
    var display: String {
        let mods = [0xE0: "⌃", 0xE4: "⌃", 0xE2: "⌥", 0xE6: "⌥", 0xE1: "⇧", 0xE5: "⇧", 0xE3: "⌘", 0xE7: "⌘"]
        let names = [0x4F: "→", 0x50: "←", 0x51: "↓", 0x52: "↑", 0x4B: "Page Up", 0x4E: "Page Down", 0x4A: "Home", 0x4D: "End",
                     0x28: "↩", 0x29: "⎋", 0x2A: "⌫", 0x2B: "⇥", 0x2C: "Space", 0x2F: "[", 0x30: "]"]
        let m = ["⌃", "⌥", "⇧", "⌘"].filter { sym in usages.contains { mods[$0] == sym } }.joined()
        guard let k = key else { return m }
        let name: String = switch k {
        case 0x04...0x1D: String(UnicodeScalar(UInt8(k - 0x04) + 65))                  // A–Z
        case 0x1E...0x26: String(k - 0x1D)                                              // 1–9
        case 0x27: "0"
        case 0x3A...0x45: "F\(k - 0x39)"                                                  // F1–F12
        default: names[k] ?? String(format: "Key 0x%02X", k)
        }
        return m + name
    }
}

/// Button mappings per mouse, saved as JSON. Keys: "vendor:product" → HID button number (1-based) → action.
struct Config: Codable, Equatable {
    var mappings: [String: [Int: Action]] = [:]
    var keyButtons: [String: [KeyButton]] = [:]

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mappings = try c.decodeIfPresent([String: [Int: Action]].self, forKey: .mappings) ?? [:]
        keyButtons = try c.decodeIfPresent([String: [KeyButton]].self, forKey: .keyButtons) ?? [:]   // absent in older files
    }

    static func deviceKey(vendor: Int, product: Int) -> String { "\(vendor):\(product)" }

    /// IOHID / `hidutil` matching dictionary for a device key. Mice without IDs are keyed by name, so match on that.
    static func deviceMatching(_ key: String) -> [String: Any] {
        let ids = key.split(separator: ":").compactMap { Int($0) }
        return ids.count == 2 ? ["VendorID": ids[0], "ProductID": ids[1]] : ["Product": key]
    }

    /// CGEvent button numbers are 0-based; HID usages (what the UI shows) are 1-based.
    static func cgMapping(_ hid: [Int: Action]) -> [Int: Action] {
        Dictionary(uniqueKeysWithValues: hid.filter { $0.value != .default }.map { ($0.key - 1, $0.value) })
    }

    /// F13–F19: keys no Mac keyboard sends, as (HID usage, CGKeyCode).
    static let spareKeys: [(usage: Int, keyCode: UInt16)] = [(0x68, 105), (0x69, 107), (0x6A, 113), (0x6B, 106), (0x6C, 64), (0x6D, 79), (0x6E, 80)]

    /// Per-mouse HID key remap (usage → spare usage) and the action the event tap runs for each spare key.
    /// Only remapped side buttons change; Default ones keep sending their own keys untouched.
    /// Modifiers aren't remapped: the event tap catches the spare key whatever modifiers come with it.
    // shortcut: 7 remapped side buttons across all mice (F13–F19); two buttons sending the same key with different modifiers can't be told apart.
    func keyRemap() -> (hid: [String: [Int: Int]], tap: [UInt16: Action]) {
        var hid: [String: [Int: Int]] = [:], tap: [UInt16: Action] = [:], slot = 0
        for (mouse, buttons) in keyButtons.sorted(by: { $0.key < $1.key }) {
            for b in buttons where b.action != .default {
                guard slot < Self.spareKeys.count, let key = b.key else { continue }
                hid[mouse, default: [:]][key] = Self.spareKeys[slot].usage
                tap[Self.spareKeys[slot].keyCode] = b.action
                slot += 1
            }
        }
        return (hid, tap)
    }

    /// The side button for a key this mouse hasn't sent before, or nil if it is known (or only modifiers are down).
    func newSideButton(for keys: Set<Int>, mouse: String) -> KeyButton? {
        guard let key = keys.first(where: { $0 < 0xE0 }),
              !(keyButtons[mouse] ?? []).contains(where: { $0.key == key }) else { return nil }
        return KeyButton(usages: keys.sorted())
    }

    static let folder = URL.applicationSupportDirectory.appending(path: "MouseKit")
    static let url = folder.appending(path: "config.json")

    static func load(from url: URL = url) -> Config {
        guard let data = try? Data(contentsOf: url) else { return Config() }
        do { return try JSONDecoder().decode(Config.self, from: data) } catch {
            // Keep the unreadable file instead of silently overwriting it on next save.
            // moveItem fails if an older .corrupt exists, which would leave this file to be overwritten; keep the newest.
            let aside = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
            return Config()
        }
    }

    func save(to url: URL = url) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
