import Foundation
import Testing
@testable import MouseKit

@Test func configRoundTripsThroughJSON() throws {
    var config = Config()
    config.mappings["12994:26145"] = [4: .back, 5: .missionControl,
                                     6: .shortcut(keyCode: 0, modifiers: 1 << 20, display: "⌘A")]
    let url = FileManager.default.temporaryDirectory.appending(path: "mk-\(UUID()).json")
    try config.save(to: url)
    #expect(Config.load(from: url) == config)
}

@Test func hidButtonsMapToZeroBasedCGButtonsAndSkipDefault() {
    let cg = Config.cgMapping([3: .middleClick, 4: .back, 5: .default])
    #expect(cg == [2: .middleClick, 3: .back])   // HID 4 (back side button) = CGEvent button 3
}

@Test func corruptConfigIsKeptAsideNotLost() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "mk-\(UUID()).json")
    try Data("not json".utf8).write(to: url)
    #expect(Config.load(from: url) == Config())
    #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("corrupt").path))
}

@Test func aSecondCorruptConfigIsAlsoKeptNotOverwritten() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "mk-\(UUID()).json")
    let aside = url.appendingPathExtension("corrupt")
    try Data("first".utf8).write(to: aside)           // left over from an earlier corruption
    try Data("second".utf8).write(to: url)
    _ = Config.load(from: url)
    #expect(!FileManager.default.fileExists(atPath: url.path))                       // moved away, so a save can't overwrite it
    #expect(try Data(contentsOf: aside) == Data("second".utf8))
}
