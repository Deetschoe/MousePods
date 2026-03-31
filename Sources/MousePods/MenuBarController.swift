import AppKit
import Combine

class MenuBarController {
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!

    private var connectionItem: NSMenuItem!
    private var trackingToggleItem: NSMenuItem!
    private var sensitivityValueItem: NSMenuItem!
    private var gestureToggleItem: NSMenuItem!
    private var debugItem: NSMenuItem!

    private let headTracker: HeadTrackingManager
    private let cursorController: CursorController
    private let gestureDetector: GestureDetector
    private let settings = SettingsManager.shared

    private var cancellables = Set<AnyCancellable>()
    private var debugUpdateTimer: Timer?

    init(headTracker: HeadTrackingManager, cursorController: CursorController, gestureDetector: GestureDetector) {
        self.headTracker = headTracker
        self.cursorController = cursorController
        self.gestureDetector = gestureDetector

        buildStatusItem()
        bindObservers()
    }

    // MARK: - Build

    private func log(_ msg: String) {
        let line = "[MousePods] \(msg)\n"
        if let data = line.data(using: .utf8) {
            let url = URL(fileURLWithPath: "/tmp/mousepods_debug.log")
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile(); handle.write(data); try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
        fputs(line, stderr)
    }

    private func buildStatusItem() {
        log("buildStatusItem called on main thread: \(Thread.isMainThread)")
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        log("statusItem created, button nil: \(statusItem.button == nil)")
        // Use a simple guaranteed-available symbol; fall back to text if nil
        if let button = statusItem.button {
            let img = NSImage(systemSymbolName: "headphones", accessibilityDescription: "MousePods")
                ?? NSImage(systemSymbolName: "ear", accessibilityDescription: "MousePods")
            log("image loaded: \(img != nil)")
            button.image = img
            if button.image == nil {
                button.title = "🎧"
                log("using emoji fallback")
            }
        }
        statusItem.menu = buildMenu()
        log("menu bar setup complete, statusItem visible: \(statusItem.isVisible)")
    }

    private func buildMenu() -> NSMenu {
        menu = NSMenu()
        menu.autoenablesItems = false

        // Header
        let header = NSMenuItem(title: "🎧 MousePods", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        // Connection status
        connectionItem = NSMenuItem(title: "⚪  Not Connected", action: nil, keyEquivalent: "")
        connectionItem.isEnabled = false
        menu.addItem(connectionItem)

        menu.addItem(.separator())

        // Tracking toggle
        trackingToggleItem = menuItem("Enable Tracking", action: #selector(toggleTracking), key: "m", modifiers: [.command, .shift])
        menu.addItem(trackingToggleItem)

        menu.addItem(.separator())

        // Sensitivity header
        sensitivityValueItem = NSMenuItem(title: "Sensitivity: \(Int(settings.sensitivity))", action: nil, keyEquivalent: "")
        sensitivityValueItem.isEnabled = false
        menu.addItem(sensitivityValueItem)

        menu.addItem(menuItem("  ▲ Increase", action: #selector(increaseSensitivity), key: "="))
        menu.addItem(menuItem("  ▼ Decrease", action: #selector(decreaseSensitivity), key: "-"))

        menu.addItem(.separator())

        // Gestures toggle
        gestureToggleItem = menuItem(
            settings.gesturesEnabled ? "Gestures: ON  (shake=click)" : "Gestures: OFF",
            action: #selector(toggleGestures), key: "g", modifiers: [.command, .shift]
        )
        gestureToggleItem.state = settings.gesturesEnabled ? .on : .off
        menu.addItem(gestureToggleItem)

        menu.addItem(.separator())

        // Calibrate
        menu.addItem(menuItem("Recalibrate Center", action: #selector(calibrate), key: "r", modifiers: [.command, .shift]))

        menu.addItem(.separator())

        // Debug
        debugItem = NSMenuItem(title: "Debug: yaw=0.000  pitch=0.000", action: nil, keyEquivalent: "")
        debugItem.isEnabled = false
        menu.addItem(debugItem)

        menu.addItem(.separator())

        // IP address hint
        let ipItem = NSMenuItem(title: "Mac IP: \(MotionReceiver.localIPAddress())  port \(MotionReceiver.port)", action: nil, keyEquivalent: "")
        ipItem.isEnabled = false
        menu.addItem(ipItem)

        menu.addItem(.separator())

        // Accessibility
        menu.addItem(menuItem("Grant Accessibility Access...", action: #selector(openAccessibility), key: ""))

        menu.addItem(.separator())

        // Quit
        menu.addItem(menuItem("Quit MousePods", action: #selector(NSApplication.terminate(_:)), key: "q"))

        return menu
    }

    private func menuItem(_ title: String, action: Selector, key: String, modifiers: NSEvent.ModifierFlags = []) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        item.target = self
        return item
    }

    // MARK: - Observers

    private func bindObservers() {
        headTracker.$isConnected
            .receive(on: RunLoop.main)
            .sink { [weak self] connected in
                self?.refreshConnection(connected: connected)
            }
            .store(in: &cancellables)

        headTracker.$isTracking
            .receive(on: RunLoop.main)
            .sink { [weak self] tracking in
                self?.refreshTrackingState(tracking)
            }
            .store(in: &cancellables)

        // Debug display: update at ~4Hz
        debugUpdateTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.refreshDebug()
        }
    }

    private func refreshConnection(connected: Bool) {
        connectionItem.title = connected
            ? "🟢  AirPods Pro Connected"
            : "⚪  Not Connected"
        updateStatusIcon(tracking: headTracker.isTracking, connected: connected)
    }

    private func refreshTrackingState(_ tracking: Bool) {
        trackingToggleItem.title = tracking ? "Disable Tracking" : "Enable Tracking"
        trackingToggleItem.state = tracking ? .on : .off
        updateStatusIcon(tracking: tracking, connected: headTracker.isConnected)
    }

    private func refreshDebug() {
        let y = String(format: "%.3f", headTracker.debugYaw)
        let p = String(format: "%.3f", headTracker.debugPitch)
        debugItem.title = "Debug: yaw=\(y)  pitch=\(p)"
    }

    private func updateStatusIcon(tracking: Bool, connected: Bool) {
        guard let button = statusItem.button else { return }
        let symbolName = tracking && connected ? "headphones.circle.fill" : "headphones"
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MousePods")
            ?? NSImage(systemSymbolName: "headphones", accessibilityDescription: "MousePods")
    }

    // MARK: - Actions

    @objc private func toggleTracking() {
        if headTracker.isTracking {
            headTracker.stopTracking()
        } else {
            headTracker.startTracking()
        }
    }

    @objc private func calibrate() {
        headTracker.calibrate()
        cursorController.syncPositionFromSystem()
        flashButton()
    }

    @objc private func toggleGestures() {
        settings.gesturesEnabled.toggle()
        gestureToggleItem.state = settings.gesturesEnabled ? .on : .off
        gestureToggleItem.title = settings.gesturesEnabled
            ? "Gestures: ON  (shake=click)"
            : "Gestures: OFF"
    }

    @objc private func increaseSensitivity() {
        settings.sensitivity = min(20, settings.sensitivity + 1)
        sensitivityValueItem.title = "Sensitivity: \(Int(settings.sensitivity))"
    }

    @objc private func decreaseSensitivity() {
        settings.sensitivity = max(1, settings.sensitivity - 1)
        sensitivityValueItem.title = "Sensitivity: \(Int(settings.sensitivity))"
    }

    @objc private func openAccessibility() {
        _ = CursorController.checkAccessibility(prompt: true)
    }

    // MARK: - Helpers

    private func flashButton() {
        guard let button = statusItem.button else { return }
        let original = button.image
        button.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Calibrated")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            button.image = original
        }
    }

    private func showAccessibilityAlert() {
        let alert = NSAlert()
        alert.messageText = "Accessibility Access Required"
        alert.informativeText = "MousePods needs Accessibility access to move the cursor.\n\nGo to System Settings → Privacy & Security → Accessibility and enable MousePods."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")

        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }
}
