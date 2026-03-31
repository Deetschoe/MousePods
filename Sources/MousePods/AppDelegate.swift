import AppKit
import Combine

class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarController: MenuBarController!
    private var headTracker: HeadTrackingManager!
    private var cursorController: CursorController!
    private var gestureDetector: GestureDetector!
    private var window: NSWindow!
    private var cancellables = Set<AnyCancellable>()

    // Dynamic UI
    private var trackingBtn: NSButton!
    private var connectionStatusLabel: NSTextField!
    private var sensitivitySlider: NSSlider!
    private var sensitivityLabel: NSTextField!
    private var gesturesCheckbox: NSButton!
    private var shakeSlider: NSSlider!
    private var accessibilityWarning: NSTextField!
    private var shakeLabel: NSTextField!

    func applicationDidFinishLaunching(_ notification: Notification) {
        headTracker = HeadTrackingManager()
        cursorController = CursorController()
        gestureDetector = GestureDetector()

        menuBarController = MenuBarController(
            headTracker: headTracker,
            cursorController: cursorController,
            gestureDetector: gestureDetector
        )

        showControlWindow()

        // Wire: head motion → cursor
        headTracker.onCursorUpdate = { [weak self] yaw, pitch in
            guard let self, self.headTracker.isTracking else { return }
            self.cursorController.update(yawAngle: yaw, pitchAngle: pitch)
        }

        // Wire: head motion → gesture detector
        headTracker.onGestureInput = { [weak self] pitchVel, yawVel in
            guard let self, self.headTracker.isTracking else { return }
            self.gestureDetector.update(pitchVelocity: pitchVel, yawVelocity: yawVel)
        }

        // Case lid close → left click (primary method)
        headTracker.onClickPacket = { [weak self] in
            self?.cursorController.leftClick()
        }

        // Wire: gestures → clicks (fallback if enabled)
        gestureDetector.onShake = { [weak self] in
            self?.cursorController.leftClick()
        }

        // Check Accessibility on launch — clicks silently fail without it
        checkAndWarnAccessibility()

        // Update button title when tracking changes
        headTracker.$isTracking
            .receive(on: RunLoop.main)
            .sink { [weak self] tracking in
                self?.trackingBtn.title = tracking ? "Disable Tracking" : "Enable Tracking"
            }
            .store(in: &cancellables)

        // Update connection status label live
        headTracker.$connectionStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                self?.connectionStatusLabel.stringValue = status
            }
            .store(in: &cancellables)
    }

    private func showControlWindow() {
        let settings = SettingsManager.shared
        let ip = MotionReceiver.localIPAddress()
        let port = MotionReceiver.port

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 560),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "MousePods"
        window.center()
        window.isReleasedWhenClosed = false

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.alignment = .left

        // Accessibility warning — shown red if permission missing
        accessibilityWarning = NSTextField(labelWithString: "")
        accessibilityWarning.font = NSFont.boldSystemFont(ofSize: 12)
        accessibilityWarning.textColor = .systemRed
        accessibilityWarning.lineBreakMode = .byWordWrapping
        accessibilityWarning.isHidden = true
        stack.addArrangedSubview(accessibilityWarning)
        accessibilityWarning.widthAnchor.constraint(equalToConstant: 360).isActive = true

        // Title
        let titleLabel = NSTextField(labelWithString: "🎧 MousePods")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 18)
        stack.addArrangedSubview(titleLabel)

        // IP / port — so you know what to type in the iPhone app
        let ipLabel = NSTextField(labelWithString: "Mac IP: \(ip)  •  Port: \(port)")
        ipLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        ipLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(ipLabel)

        // Live connection status
        connectionStatusLabel = NSTextField(labelWithString: headTracker.connectionStatus)
        connectionStatusLabel.font = NSFont.systemFont(ofSize: 12)
        connectionStatusLabel.textColor = .secondaryLabelColor
        connectionStatusLabel.lineBreakMode = .byTruncatingTail
        stack.addArrangedSubview(connectionStatusLabel)

        stack.addArrangedSubview(makeSeparator())

        // Tracking toggle button
        trackingBtn = NSButton(title: "Enable Tracking", target: self, action: #selector(toggleTracking))
        trackingBtn.bezelStyle = .rounded
        stack.addArrangedSubview(trackingBtn)

        stack.addArrangedSubview(makeSeparator())

        // Sensitivity
        sensitivityLabel = NSTextField(labelWithString: "Sensitivity: \(Int(settings.sensitivity))")
        sensitivityLabel.font = NSFont.systemFont(ofSize: 13)
        stack.addArrangedSubview(sensitivityLabel)

        sensitivitySlider = NSSlider(value: settings.sensitivity, minValue: 1, maxValue: 100,
                                     target: self, action: #selector(sensitivityChanged))
        stack.addArrangedSubview(sensitivitySlider)
        sensitivitySlider.widthAnchor.constraint(equalToConstant: 360).isActive = true

        stack.addArrangedSubview(makeSeparator())

        // Gestures section
        gesturesCheckbox = NSButton(checkboxWithTitle: "Enable Gestures  (head shake = left click)",
                                    target: self, action: #selector(gesturesToggled))
        gesturesCheckbox.state = settings.gesturesEnabled ? .on : .off
        stack.addArrangedSubview(gesturesCheckbox)

        // Shake threshold
        shakeLabel = NSTextField(labelWithString: "Shake Threshold: \(String(format: "%.1f", settings.shakeThreshold)) rad/s  (lower = easier to trigger)")
        shakeLabel.font = NSFont.systemFont(ofSize: 12)
        shakeLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(shakeLabel)

        shakeSlider = NSSlider(value: settings.shakeThreshold, minValue: 0.5, maxValue: 4.0,
                               target: self, action: #selector(shakeThresholdChanged))
        stack.addArrangedSubview(shakeSlider)
        shakeSlider.widthAnchor.constraint(equalToConstant: 360).isActive = true

        stack.addArrangedSubview(makeSeparator())

        // Calibrate + Quit row
        let btnRow = NSStackView()
        btnRow.orientation = .horizontal
        btnRow.spacing = 10

        let calibrateBtn = NSButton(title: "Recalibrate Center", target: self, action: #selector(calibrate))
        calibrateBtn.bezelStyle = .rounded
        btnRow.addArrangedSubview(calibrateBtn)

        let quitBtn = NSButton(title: "Quit", target: NSApp, action: #selector(NSApplication.terminate(_:)))
        quitBtn.bezelStyle = .rounded
        btnRow.addArrangedSubview(quitBtn)

        let accessBtn = NSButton(title: "Fix Accessibility...", target: self, action: #selector(openAccessibilitySettings))
        accessBtn.bezelStyle = .rounded
        btnRow.addArrangedSubview(accessBtn)

        stack.addArrangedSubview(btnRow)

        window.contentView = stack
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeSeparator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    @objc private func toggleTracking() {
        if headTracker.isTracking { headTracker.stopTracking() } else { headTracker.startTracking() }
    }

    @objc private func calibrate() {
        headTracker.calibrate()
        cursorController.syncPositionFromSystem()
    }

    @objc private func sensitivityChanged() {
        let val = sensitivitySlider.doubleValue
        SettingsManager.shared.sensitivity = val
        sensitivityLabel.stringValue = "Sensitivity: \(Int(val))"
    }

    @objc private func gesturesToggled() {
        SettingsManager.shared.gesturesEnabled = gesturesCheckbox.state == .on
    }

    private func checkAndWarnAccessibility() {
        let trusted = AXIsProcessTrustedWithOptions(
            [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        )
        accessibilityWarning.isHidden = trusted
        if !trusted {
            accessibilityWarning.stringValue = "⚠️ Accessibility permission missing — clicks won't work. Click 'Fix Accessibility...' below, toggle MousePods ON, then relaunch the app."
        }
    }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func shakeThresholdChanged() {
        let val = shakeSlider.doubleValue
        SettingsManager.shared.shakeThreshold = val
        shakeLabel.stringValue = "Shake Threshold: \(String(format: "%.1f", val)) rad/s  (lower = easier to trigger)"
    }
}
