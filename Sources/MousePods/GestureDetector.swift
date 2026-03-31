import Foundation

// Detects head gestures from angular velocity (rad/s):
//   Quick head shake → left click
//
// Uses a two-phase detection: velocity spike above threshold,
// followed by velocity returning below threshold (full gesture completes).
// Debounce prevents double-triggers.

class GestureDetector {
    private let settings = SettingsManager.shared

    enum GesturePhase {
        case idle
        case shakeActive(startTime: Date)
    }

    private var phase: GesturePhase = .idle
    private var lastShakeTime = Date.distantPast

    let debounceDuration: TimeInterval = 0.55
    let maxGestureDuration: TimeInterval = 0.4

    var onShake: (() -> Void)?

    // Called each motion frame with angular velocity from HeadTrackingManager
    func update(pitchVelocity: Double, yawVelocity: Double) {
        guard settings.gesturesEnabled else { return }

        let now = Date()
        let absYaw = abs(yawVelocity)

        switch phase {
        case .idle:
            if absYaw > settings.shakeThreshold {
                phase = .shakeActive(startTime: now)
            }

        case .shakeActive(let startTime):
            let elapsed = now.timeIntervalSince(startTime)
            if elapsed > maxGestureDuration {
                phase = .idle
            } else if absYaw < settings.shakeThreshold * 0.4 {
                phase = .idle
                if now.timeIntervalSince(lastShakeTime) > debounceDuration {
                    lastShakeTime = now
                    onShake?()
                }
            }
        }
    }
}
