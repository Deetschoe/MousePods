import Foundation

class SettingsManager {
    static let shared = SettingsManager()

    // Cursor control
    var sensitivity: Double {
        get { UserDefaults.standard.double(forKey: "sensitivity").nonZero(default: 36.0) }
        set { UserDefaults.standard.set(newValue, forKey: "sensitivity") }
    }

    var exponent: Double {
        get { UserDefaults.standard.double(forKey: "exponent").nonZero(default: 1.1) }
        set { UserDefaults.standard.set(newValue, forKey: "exponent") }
    }

    var deadZone: Double {
        get { UserDefaults.standard.double(forKey: "deadZone").nonZero(default: 0.008) }
        set { UserDefaults.standard.set(newValue, forKey: "deadZone") }
    }

    var smoothingAlpha: Double {
        get { UserDefaults.standard.double(forKey: "smoothingAlpha").nonZero(default: 0.3) }
        set { UserDefaults.standard.set(newValue, forKey: "smoothingAlpha") }
    }

    // Gesture thresholds (rad/s)
    var nodThreshold: Double {
        get { UserDefaults.standard.double(forKey: "nodThreshold").nonZero(default: 1.8) }
        set { UserDefaults.standard.set(newValue, forKey: "nodThreshold") }
    }

    var shakeThreshold: Double {
        get { UserDefaults.standard.double(forKey: "shakeThreshold").nonZero(default: 2.2) }
        set { UserDefaults.standard.set(newValue, forKey: "shakeThreshold") }
    }

    var gesturesEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "gesturesEnabled") as? Bool ?? true  }
        set { UserDefaults.standard.set(newValue, forKey: "gesturesEnabled") }
    }

    private init() {}
}

private extension Double {
    func nonZero(default value: Double) -> Double {
        return self == 0 ? value : self
    }
}
