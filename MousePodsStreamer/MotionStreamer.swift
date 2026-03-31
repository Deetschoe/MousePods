// MotionStreamer.swift
// Reads AirPods Pro IMU via CMHeadphoneMotionManager (iOS 14+)
// and broadcasts motion packets over UDP to a Mac running MousePods.
//
// Also scans for the AirPods case Bluetooth advertisement to detect
// lid open/close. Closing the lid fires a {"click":true} UDP packet.
//
// Packet formats:
//   Motion: {"yaw":0.0,"pitch":0.0,"roll":0.0}  (~60 Hz)
//   Click:  {"click":true}

import CoreMotion
import Network
import Foundation
import Combine
import CoreBluetooth
import MediaPlayer
import AVFoundation

struct MotionPacket: Codable {
    let yaw: Double
    let pitch: Double
    let roll: Double
}

class MotionStreamer: NSObject, ObservableObject, CMHeadphoneMotionManagerDelegate, CBCentralManagerDelegate {

    private let manager = CMHeadphoneMotionManager()
    private var connection: NWConnection?
    private let encoder = JSONEncoder()

    // CoreBluetooth for case lid detection
    private var cbManager: CBCentralManager?
    private var consecutiveOpenCount = 0       // lid must be seen open N times before we accept it
    private let requiredOpenCount = 6          // ~0.5s of stable open readings at ~12Hz
    private var lastCaseClickTime: Date = .distantPast
    private let caseClickDebounce: TimeInterval = 1.5

    @Published var isConnected = false
    @Published var isStreaming = false
    @Published var targetIP = ""
    @Published var packetCount: Int = 0
    @Published var airPodsStatus = "No AirPods detected"
    @Published var caseDebug = "No case ad seen yet"
    @Published var clickDebug = "No click sent yet"

    static let port: UInt16 = 8765

    override init() {
        super.init()
        manager.delegate = self
        targetIP = UserDefaults.standard.string(forKey: "targetIP") ?? ""
    }

    // MARK: - Control

    func startStreaming() {
        guard !targetIP.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        UserDefaults.standard.set(targetIP, forKey: "targetIP")

        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(targetIP.trimmingCharacters(in: .whitespaces)),
            port: NWEndpoint.Port(rawValue: Self.port)!
        )
        connection = NWConnection(to: endpoint, using: .udp)
        connection?.start(queue: .main)

        guard manager.isDeviceMotionAvailable else {
            airPodsStatus = "CMHeadphoneMotionManager not available"
            return
        }

        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            guard let self, let motion else { return }
            isConnected = true
            sendMotion(motion)
        }

        // Intercept AirPods Pro stem single-press for clicking
        setupStemPressClick()

        // Start CoreBluetooth on background queue so it doesn't block motion updates
        consecutiveOpenCount = 0
        lastCaseClickTime = .distantPast
        cbManager = CBCentralManager(delegate: self,
                                     queue: DispatchQueue(label: "com.mousepods.bt", qos: .utility))

        isStreaming = true
        airPodsStatus = "Waiting for AirPods to connect..."
    }

    func stopStreaming() {
        manager.stopDeviceMotionUpdates()
        MPRemoteCommandCenter.shared().togglePlayPauseCommand.removeTarget(self)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        cbManager?.stopScan()
        cbManager = nil
        consecutiveOpenCount = 0
        connection?.cancel()
        connection = nil
        isStreaming = false
        isConnected = false
        airPodsStatus = "Stopped"
    }

    // MARK: - Stem Press Click

    private func setupStemPressClick() {
        // Activate audio session so we receive remote control events
        // .mixWithOthers means we don't interrupt music playing
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)

        // Single press on AirPods Pro stem fires togglePlayPause
        MPRemoteCommandCenter.shared().togglePlayPauseCommand.isEnabled = true
        MPRemoteCommandCenter.shared().togglePlayPauseCommand.addTarget { [weak self] _ in
            DispatchQueue.main.async { self?.clickDebug = "Stem press detected!" }
            self?.sendClick()
            return .success
        }
    }

    // MARK: - CMHeadphoneMotionManagerDelegate

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async {
            self.isConnected = true
            self.airPodsStatus = "AirPods Pro Connected — streaming"
        }
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async {
            self.isConnected = false
            self.airPodsStatus = "AirPods disconnected"
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        // AllowDuplicates = true so we get continuous advertisement updates
        central.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: true
        ])
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              mfgData.count >= 2,
              mfgData[0] == 0x4C, mfgData[1] == 0x00   // Apple company ID
        else { return }

        guard mfgData.count >= 13, mfgData[2] == 0x07, RSSI.intValue > -75 else { return }

        let hex = mfgData.map { String(format: "%02X", $0) }.joined(separator: " ")
        DispatchQueue.main.async { self.caseDebug = "RSSI:\(RSSI)\n\(hex)" }

        // Byte 12 bit 3 = lid open
        let lidOpen = (mfgData[12] & 0x08) != 0

        if lidOpen {
            // Count consecutive open readings — require stable open before accepting
            consecutiveOpenCount = min(consecutiveOpenCount + 1, requiredOpenCount)
        } else {
            // Lid is closed — fire click only if it was stably open before
            if consecutiveOpenCount >= requiredOpenCount {
                let now = Date()
                if now.timeIntervalSince(lastCaseClickTime) > caseClickDebounce {
                    lastCaseClickTime = now
                    DispatchQueue.main.async { self.sendClick() }
                }
            }
            consecutiveOpenCount = 0
        }
    }

    // MARK: - Private

    private func sendMotion(_ motion: CMDeviceMotion) {
        let packet = MotionPacket(
            yaw:   motion.attitude.yaw,
            pitch: motion.attitude.pitch,
            roll:  motion.attitude.roll
        )
        guard let data = try? encoder.encode(packet) else { return }
        connection?.send(content: data, completion: .idempotent)
        packetCount += 1
    }

    func sendClick() {
        guard let data = #"{"click":true}"#.data(using: .utf8) else { return }
        connection?.send(content: data, completion: .idempotent)
        DispatchQueue.main.async {
            self.clickDebug = "Click sent at \(Date().formatted(date: .omitted, time: .standard))"
        }
    }
}
