import AppKit
import SwiftUI

/// Watches clicks and wheel scrolls for the live diagram. Listen-only (never blocks or changes events);
/// runs only while the settings window is open. Sits at the HID level so it also sees buttons MouseKit swallows.
final class MouseActivity {
    var onButton: ((Int, Bool) -> Void)?   // HID button number (1-based), pressed?
    var onScroll: ((Int) -> Void)?         // +1 wheel rolled up, -1 down
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    func start() {
        guard tap == nil else { return }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cghidEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: { _, type, event, ctx in
                let me = Unmanaged<MouseActivity>.fromOpaque(ctx!).takeUnretainedValue()
                nonisolated(unsafe) let e = event
                MainActor.assumeIsolated { me.handle(type, e) }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        tap = port; source = src
    }

    func stop() {
        guard let tap, let source else { return }
        CFMachPortInvalidate(tap)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = nil; self.source = nil
    }

    private func handle(_ type: CGEventType, _ e: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .scrollWheel:
            // Trackpads and Magic Mouse scroll "continuously"; a wheel doesn't.
            guard e.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return }
            let dy = e.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            guard dy != 0 else { return }
            let inverted = NSEvent(cgEvent: e)?.isDirectionInvertedFromDevice ?? false   // natural scrolling flips the sign
            onScroll?((dy > 0) != inverted ? 1 : -1)
        default:
            let down = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type)
            onButton?(Int(e.getIntegerValueField(.mouseEventButtonNumber)) + 1, down)
        }
    }
}

/// A generic mouse whose parts light up while held.
struct MouseDiagram: View {
    let held: Set<Int>          // HID buttons held (1 left, 2 right, 3 wheel, 4/5 side…)
    let heldSide: Set<Int>      // learned keystroke side buttons held (index)
    let scroll: Int             // +1 up, -1 down, 0 idle

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let body = CGRect(x: 26, y: 4, width: w - 30, height: h - 8)
            let shape = Path(roundedRect: body, cornerRadius: body.width / 2.1)
            let split = body.minY + body.height * 0.42
            let lit = Color.accentColor, idle = Color.secondary.opacity(0.12), line = Color.secondary.opacity(0.6)

            // Side buttons on the left edge: first = button 4 or side button 1, second = button 5 or side button 2.
            for (i, y) in [body.minY + body.height * 0.36, body.minY + body.height * 0.52].enumerated() {
                let r = Path(roundedRect: CGRect(x: 6, y: y, width: 16, height: body.height * 0.12), cornerRadius: 5)
                ctx.fill(r, with: .color(held.contains(4 + i) || heldSide.contains(i) ? lit : idle))
                ctx.stroke(r, with: .color(line), lineWidth: 1)
            }

            var inner = ctx
            inner.clip(to: shape)
            inner.fill(Path(CGRect(x: body.minX, y: body.minY, width: body.width / 2, height: split - body.minY)),
                       with: .color(held.contains(1) ? lit : idle))
            inner.fill(Path(CGRect(x: body.midX, y: body.minY, width: body.width / 2, height: split - body.minY)),
                       with: .color(held.contains(2) ? lit : idle))
            var seams = Path()
            seams.move(to: CGPoint(x: body.minX, y: split)); seams.addLine(to: CGPoint(x: body.maxX, y: split))
            seams.move(to: CGPoint(x: body.midX, y: body.minY)); seams.addLine(to: CGPoint(x: body.midX, y: split))
            inner.stroke(seams, with: .color(line), lineWidth: 1)
            ctx.stroke(shape, with: .color(line), lineWidth: 1.5)

            // Wheel, with an arrow while scrolling.
            let wheel = Path(roundedRect: CGRect(x: body.midX - 8, y: body.minY + body.height * 0.12, width: 16, height: body.height * 0.18), cornerRadius: 8)
            ctx.fill(wheel, with: .color(held.contains(3) ? lit : Color(nsColor: .windowBackgroundColor)))
            ctx.stroke(wheel, with: .color(line), lineWidth: 1)
            if scroll != 0 {
                ctx.draw(Text(Image(systemName: scroll > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")).foregroundStyle(held.contains(2) ? Color.white : lit),
                         at: CGPoint(x: body.midX + 22, y: body.minY + body.height * 0.21))
            }
        }
        .frame(width: 130, height: 190)
        .accessibilityElement()
        .accessibilityLabel("Mouse diagram")
        .accessibilityValue(held.isEmpty && heldSide.isEmpty ? "No buttons pressed" : "Buttons pressed: \(held.sorted().map(String.init).joined(separator: ", "))")
    }
}
