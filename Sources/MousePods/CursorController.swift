import CoreGraphics
import AppKit
import ApplicationServices

class CursorController {
    private let settings = SettingsManager.shared

    // Cursor position tracked in CG coordinates (top-left origin, Y increases down)
    private var cursorX: Double = 0
    private var cursorY: Double = 0

    init() {
        syncPositionFromSystem()
    }

    // Sync our internal position to actual current cursor location
    func syncPositionFromSystem() {
        if let event = CGEvent(source: nil) {
            let loc = event.location
            cursorX = Double(loc.x)
            cursorY = Double(loc.y)
        }
    }

    // Called each motion frame with angle offsets from head center (radians)
    // yawAngle > 0 = head turned right  → cursor moves right
    // pitchAngle > 0 = head tilted up   → cursor moves up (CGY decreases)
    func update(yawAngle: Double, pitchAngle: Double) {
        let dx = -applyCurve(yawAngle) * settings.sensitivity  // negated: fix inverted X
        let dy = applyCurve(pitchAngle) * settings.sensitivity

        cursorX += dx
        cursorY -= dy  // CG Y is inverted: pitch up = Y decreases

        // Clamp to display bounds
        let displayBounds = CGDisplayBounds(CGMainDisplayID())
        cursorX = max(displayBounds.minX, min(displayBounds.maxX - 1, cursorX))
        cursorY = max(displayBounds.minY, min(displayBounds.maxY - 1, cursorY))

        postMouseMove()
    }

    func leftClick() {
        let pos = CGPoint(x: cursorX, y: cursorY)
        let src = CGEventSource(stateID: .combinedSessionState)
        CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: pos, mouseButton: .left)?.post(tap: .cgSessionEventTap)
        CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: pos, mouseButton: .left)?.post(tap: .cgSessionEventTap)
    }

    func rightClick() {
        let pos = CGPoint(x: cursorX, y: cursorY)
        let src = CGEventSource(stateID: .combinedSessionState)
        CGEvent(mouseEventSource: src, mouseType: .rightMouseDown, mouseCursorPosition: pos, mouseButton: .right)?.post(tap: .cgSessionEventTap)
        CGEvent(mouseEventSource: src, mouseType: .rightMouseUp, mouseCursorPosition: pos, mouseButton: .right)?.post(tap: .cgSessionEventTap)
    }

    // Check & request Accessibility permission (required for CGEvent.post)
    static func checkAccessibility(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private func postMouseMove() {
        // CGWarpMouseCursorPosition requires no Accessibility permission
        CGWarpMouseCursorPosition(CGPoint(x: cursorX, y: cursorY))
    }

    // Exponential acceleration curve: small movements = fine control, large = fast
    private func applyCurve(_ value: Double) -> Double {
        let sign = value >= 0 ? 1.0 : -1.0
        return sign * pow(abs(value), settings.exponent)
    }
}
