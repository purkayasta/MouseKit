import CoreGraphics
import Testing
@testable import MouseKit

private let f13: UInt16 = 105

@MainActor private func key(_ down: Bool, code: UInt16 = f13, autorepeat: Bool = false, marker: Bool = false) -> CGEvent {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)!
    if autorepeat { e.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
    if marker { e.setIntegerValueField(.eventSourceUserData, value: Action.syntheticMarker) }
    return e
}

/// The tap hands actions to the main queue; give it a moment to run them.
@MainActor private func settle() async throws { try await Task.sleep(for: .milliseconds(50)) }

@MainActor private func tapper(_ ran: @escaping (Action) -> Void) -> EventTapper {
    let t = EventTapper()
    t.keyMapping = [f13: .paste]
    t.run = ran
    return t
}

@Test @MainActor func heldSideButtonRunsItsActionOnce() async throws {
    var ran: [Action] = []
    let t = tapper { ran.append($0) }
    #expect(t.shouldSwallow(.keyDown, key(true)))
    #expect(t.shouldSwallow(.keyDown, key(true, autorepeat: true)))   // key repeat: swallowed, not run again
    #expect(t.shouldSwallow(.keyDown, key(true, autorepeat: true)))
    #expect(t.shouldSwallow(.keyUp, key(false)))
    try await settle()
    #expect(ran == [.paste])
}

@Test @MainActor func keysThatAreNotMappedOrAreOurOwnPassThrough() async throws {
    var ran: [Action] = []
    let t = tapper { ran.append($0) }
    #expect(!t.shouldSwallow(.keyDown, key(true, code: 0)))               // an ordinary key
    #expect(!t.shouldSwallow(.keyDown, key(true, marker: true)))          // MouseKit's own synthetic key
    t.keyMapping = [:]                                                    // what pause does
    #expect(!t.shouldSwallow(.keyDown, key(true)))
    try await settle()
    #expect(ran.isEmpty)
}
