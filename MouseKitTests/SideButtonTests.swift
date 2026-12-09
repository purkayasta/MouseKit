import Foundation
import Testing
@testable import MouseKit

private let ctrlLeft = KeyButton(usages: [0xE0, 0x50])
private let ctrlRight = KeyButton(usages: [0xE0, 0x4F])

@Test func noRemapUntilASideButtonIsMapped() {
    var c = Config()
    c.keyButtons["12994:26145"] = [ctrlLeft, ctrlRight]
    #expect(c.keyRemap().hid.isEmpty)
    #expect(c.keyRemap().tap.isEmpty)
}

@Test func onlyMappedSideButtonsAreRemapped() {
    var c = Config()
    var back = ctrlLeft; back.action = .back
    c.keyButtons["12994:26145"] = [back, ctrlRight]
    let r = c.keyRemap()
    // Only ← becomes F13 on this mouse; → and Control stay as they are, so the other side button still sends ⌃→.
    #expect(r.hid == ["12994:26145": [0x50: 0x68]])
    #expect(r.tap == [105: .back])
}

@Test func keyButtonDescribesWhatItSends() {
    #expect(ctrlLeft.display == "⌃←")
    #expect(KeyButton(usages: [0xE3, 0xE1, 0x05]).display == "⇧⌘B")
    #expect(KeyButton(usages: [0x3B]).display == "F2")
    #expect(KeyButton(usages: [0x99]).display == "Key 0x99")
}

@Test func spareKeysRunOutAfterSeven() {
    var c = Config()
    c.keyButtons["1:1"] = (0..<9).map { KeyButton(usages: [0x04 + $0], action: .paste) }
    #expect(c.keyRemap().tap.count == 7)
}

@Test func onlyNewKeysBecomeSideButtons() {
    var c = Config()
    #expect(c.newSideButton(for: [0xE0], mouse: "1:1") == nil)           // modifier alone: not a button yet
    let new = c.newSideButton(for: [0xE0, 0x50], mouse: "1:1")
    #expect(new?.display == "⌃←")
    c.keyButtons["1:1"] = [new!]
    #expect(c.newSideButton(for: [0xE0, 0x50], mouse: "1:1") == nil)     // already known
    #expect(c.newSideButton(for: [0xE0, 0x50], mouse: "2:2") != nil)     // known only on another mouse
}

@Test func olderConfigWithoutKeyButtonsStillLoads() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "mk-\(UUID()).json")
    try Data(#"{"mappings":{"1:2":{"4":{"back":{}}}}}"#.utf8).write(to: url)
    let c = Config.load(from: url)
    #expect(c.mappings["1:2"]?[4] == .back)
    #expect(c.keyButtons.isEmpty)
}

@Test func keyButtonsRoundTrip() throws {
    var c = Config()
    c.keyButtons["12994:26145"] = [ctrlLeft]
    let url = FileManager.default.temporaryDirectory.appending(path: "mk-\(UUID()).json")
    try c.save(to: url)
    #expect(Config.load(from: url) == c)
}

@Test func buttonListShowsRealButtonsNotDescriptorSlots() {
    #expect(DeviceMonitor.visibleButtons(declared: 8, pressed: []) == [3, 4, 5])
    #expect(DeviceMonitor.visibleButtons(declared: 8, pressed: [3, 7]) == [3, 4, 5, 7])
    #expect(DeviceMonitor.visibleButtons(declared: 3, pressed: []) == [3])
    #expect(DeviceMonitor.visibleButtons(declared: 2, pressed: [9]) == [])
}

@Test func deviceMatchingUsesIDsOrFallsBackToName() {
    #expect(Config.deviceMatching("12994:26145") as? [String: Int] == ["VendorID": 12994, "ProductID": 26145])
    #expect(Config.deviceMatching("Some BT Mouse") as? [String: String] == ["Product": "Some BT Mouse"])
}
