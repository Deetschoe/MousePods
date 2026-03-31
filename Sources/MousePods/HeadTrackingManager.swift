// HeadTrackingManager.swift
//
// NOTE: CMHeadphoneMotionManager is @available(macOS, unavailable) — iOS/Catalyst only.
// On native macOS we receive motion data over UDP from the MousePodsStreamer iOS companion app.
// Architecture: AirPods Pro → iPhone (MousePodsStreamer) → UDP → this Mac → cursor.
//
// The pipeline is identical to what CMHeadphoneMotionManager would produce:
//   raw yaw/pitch → EMA smoothing → dead zone → exponential curve → CGEvent

import Foundation
import Combine

class HeadTrackingManager: ObservableObject {

    private let receiver = MotionReceiver()
    private let settings = SettingsManager.shared

    @Published var isTracking = false
    @Published var isConnected = false
    @Published var connectionStatus = "Waiting for iOS streamer..."
    @Published var debugYaw: Double = 0
    @Published var debugPitch: Double = 0

    // Calibration reference
    private var refYaw: Double = 0
    private var refPitch: Double = 0
    private var pendingCalibration = false

    // EMA state
    private var smoothedYaw: Double = 0
    private var smoothedPitch: Double = 0

    // For gesture velocity
    private var prevYaw: Double = 0
    private var prevPitch: Double = 0
    private var lastPacketTime: Date = .distantPast  // distantPast signals "no packet yet"

    // Stale connection detection (no packet in 2s = disconnected)
    private var watchdogTimer: Timer?

    var onCursorUpdate: ((_ yaw: Double, _ pitch: Double) -> Void)?
    var onGestureInput: ((_ pitchVelocity: Double, _ yawVelocity: Double) -> Void)?
    var onClickPacket: (() -> Void)?

    init() {
        receiver.onMotionPacket = { [weak self] packet in
            self?.processPacket(packet)
        }
        receiver.onClickPacket = { [weak self] in
            self?.onClickPacket?()
        }
        receiver.onClientConnected = { [weak self] endpoint in
            DispatchQueue.main.async {
                self?.isConnected = true
                self?.connectionStatus = "Streaming from \(endpoint)"
                self?.pendingCalibration = true
            }
        }
        receiver.onClientDisconnected = { [weak self] in
            DispatchQueue.main.async {
                self?.isConnected = false
                self?.connectionStatus = "Streamer disconnected"
            }
        }
        // Always listen so clicks work even before tracking is enabled
        receiver.start()
        let ip = MotionReceiver.localIPAddress()
        connectionStatus = "Ready — listening on \(ip):\(MotionReceiver.port)"
    }

    func startTracking() {
        DispatchQueue.main.async {
            self.isTracking = true
            let ip = MotionReceiver.localIPAddress()
            self.connectionStatus = "Listening on \(ip):\(MotionReceiver.port) — open MousePodsStreamer on iPhone"
        }
        startWatchdog()
    }

    func stopTracking() {
        // Keep receiver running so clicks still work when tracking is paused
        stopWatchdog()
        DispatchQueue.main.async {
            self.isTracking = false
            self.connectionStatus = "Tracking paused (clicks still active)"
        }
    }

    func calibrate() {
        pendingCalibration = true
    }

    // MARK: - Private

    private func processPacket(_ packet: MotionPacket) {
        let now = Date()

        // Compute dt before updating lastPacketTime
        let dt = lastPacketTime > Date.distantPast ? now.timeIntervalSince(lastPacketTime) : 0.016

        // Feed watchdog
        lastPacketTime = now
        if !isConnected {
            DispatchQueue.main.async { self.isConnected = true }
        }

        if pendingCalibration {
            refYaw = packet.yaw
            refPitch = packet.pitch
            smoothedYaw = 0
            smoothedPitch = 0
            prevYaw = 0
            prevPitch = 0
            pendingCalibration = false
            return
        }

        let relYaw = normalizeAngle(packet.yaw - refYaw)
        let relPitch = normalizeAngle(packet.pitch - refPitch)

        // EMA smoothing
        let alpha = settings.smoothingAlpha
        smoothedYaw = alpha * relYaw + (1 - alpha) * smoothedYaw
        smoothedPitch = alpha * relPitch + (1 - alpha) * smoothedPitch

        // Dead zone
        let yawForCursor = applyDeadZone(smoothedYaw, threshold: settings.deadZone)
        let pitchForCursor = applyDeadZone(smoothedPitch, threshold: settings.deadZone)

        // Velocity for gesture detection (rad/s)
        let pitchVelocity = dt > 0 ? (relPitch - prevPitch) / dt : 0
        let yawVelocity   = dt > 0 ? (relYaw   - prevYaw)   / dt : 0

        prevYaw = relYaw
        prevPitch = relPitch

        DispatchQueue.main.async {
            self.debugYaw = relYaw
            self.debugPitch = relPitch
        }

        onCursorUpdate?(yawForCursor, pitchForCursor)
        onGestureInput?(pitchVelocity, yawVelocity)
    }

    private func startWatchdog() {
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self, self.isTracking else { return }
            if self.isConnected && Date().timeIntervalSince(self.lastPacketTime) > 2.0 {
                DispatchQueue.main.async {
                    self.isConnected = false
                    self.connectionStatus = "No data — check iPhone app"
                }
            }
        }
    }

    private func stopWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    private func applyDeadZone(_ value: Double, threshold: Double) -> Double {
        guard abs(value) > threshold else { return 0 }
        let sign = value > 0 ? 1.0 : -1.0
        return sign * (abs(value) - threshold)
    }

    private func normalizeAngle(_ angle: Double) -> Double {
        var a = angle
        while a >  .pi { a -= 2 * .pi }
        while a < -.pi { a += 2 * .pi }
        return a
    }
}
