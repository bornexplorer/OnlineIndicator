import AppKit

struct IconPreferences {

    // MARK: - Slot

    struct Slot {
        var symbolName: String
        var color: NSColor
        var menuLabel: String
        var menuLabelEnabled: Bool

        static let defaultConnected = Slot(symbolName: "wifi", color: .systemGreen,  menuLabel: "Wi-Fi", menuLabelEnabled: true)
        static let defaultBlocked   = Slot(symbolName: "wifi", color: .systemYellow, menuLabel: "Blocked", menuLabelEnabled: true)
        static let defaultNoNetwork = Slot(symbolName: "wifi.slash",       color: .systemRed,    menuLabel: "Offline", menuLabelEnabled: true)

        static let defaultEthernetConnected = Slot(symbolName: "cable.connector",       color: .systemGreen,  menuLabel: "Ethernet", menuLabelEnabled: true)
        static let defaultEthernetBlocked   = Slot(symbolName: "cable.connector",       color: .systemYellow, menuLabel: "Blocked", menuLabelEnabled: true)
        static let defaultEthernetNoNetwork = Slot(symbolName: "cable.connector.slash", color: .systemRed,    menuLabel: "Offline", menuLabelEnabled: true)
    }

    // MARK: - Menu bar label style

    /// Text weight of the menu bar label.
    enum LabelWeight: String, CaseIterable {
        case light, medium, bold

        var title: String { rawValue.capitalized }

        var fontWeight: NSFont.Weight {
            switch self {
            case .light:  return .light
            case .medium: return .medium
            case .bold:   return .bold
            }
        }
    }

    private static let labelWeightKey    = "menuBarLabelWeight"
    private static let labelUsesColorKey = "menuBarLabelUsesIconColor"

    static var labelWeight: LabelWeight {
        get { LabelWeight(rawValue: UserDefaults.standard.string(forKey: labelWeightKey) ?? "") ?? .medium }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: labelWeightKey)
            NotificationCenter.default.post(name: .iconPreferencesChanged, object: nil)
        }
    }

    /// When true the menu bar label takes the icon's color for the current state.
    static var labelUsesIconColor: Bool {
        get { UserDefaults.standard.bool(forKey: labelUsesColorKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: labelUsesColorKey)
            NotificationCenter.default.post(name: .iconPreferencesChanged, object: nil)
        }
    }

    // MARK: - Interface

    /// Which connection type a set of icon slots belongs to.
    enum Interface: CaseIterable {
        case wifi, ethernet
    }

    private static let allStatuses: [AppState.ConnectionStatus] = [.connected, .blocked, .noNetwork]

    // MARK: - Read

    static func slot(for status: AppState.ConnectionStatus, interface: Interface = .wifi) -> Slot {
        load(key: storageKey(for: status, interface: interface),
             fallback: defaultSlot(for: status, interface: interface))
    }

    static func defaultSlot(for status: AppState.ConnectionStatus, interface: Interface = .wifi) -> Slot {
        switch (interface, status) {
        case (.wifi, .connected):     return .defaultConnected
        case (.wifi, .blocked):       return .defaultBlocked
        case (.wifi, .noNetwork):     return .defaultNoNetwork
        case (.ethernet, .connected): return .defaultEthernetConnected
        case (.ethernet, .blocked):   return .defaultEthernetBlocked
        case (.ethernet, .noNetwork): return .defaultEthernetNoNetwork
        }
    }

    // MARK: - Write

    static func save(_ slot: Slot, for status: AppState.ConnectionStatus, interface: Interface = .wifi) {
        let key = storageKey(for: status, interface: interface)
        UserDefaults.standard.set(slot.symbolName,       forKey: "iconSymbol.\(key)")
        UserDefaults.standard.set(slot.menuLabel,        forKey: "iconLabel.\(key)")
        UserDefaults.standard.set(slot.menuLabelEnabled, forKey: "iconLabelEnabled.\(key)")
        saveColor(slot.color, forKey: "iconColor.\(key)")

        NotificationCenter.default.post(name: .iconPreferencesChanged, object: nil)
    }

    // MARK: - Reset

    /// Resets the icon slots of one interface to their defaults.
    static func resetAll(interface: Interface = .wifi) {
        for status in allStatuses {
            let key = storageKey(for: status, interface: interface)
            UserDefaults.standard.removeObject(forKey: "iconSymbol.\(key)")
            UserDefaults.standard.removeObject(forKey: "iconColor.\(key)")
            UserDefaults.standard.removeObject(forKey: "iconLabel.\(key)")
            UserDefaults.standard.removeObject(forKey: "iconLabelEnabled.\(key)")
        }
        NotificationCenter.default.post(name: .iconPreferencesChanged, object: nil)
    }

    // MARK: - Helpers

    /// Wi-Fi keeps the original keys ("connected") so existing settings carry over;
    /// Ethernet uses an "ethernet." prefix.
    private static func storageKey(for status: AppState.ConnectionStatus, interface: Interface) -> String {
        let base: String
        switch status {
        case .connected: base = "connected"
        case .blocked:   base = "blocked"
        case .noNetwork: base = "noNetwork"
        }
        return interface == .ethernet ? "ethernet.\(base)" : base
    }

    private static func load(key: String, fallback: Slot) -> Slot {
        let symbol  = UserDefaults.standard.string(forKey: "iconSymbol.\(key)") ?? fallback.symbolName
        let label   = UserDefaults.standard.string(forKey: "iconLabel.\(key)")  ?? fallback.menuLabel
        let color   = loadColor(forKey: "iconColor.\(key)") ?? fallback.color

        let enabled = UserDefaults.standard.object(forKey: "iconLabelEnabled.\(key)") != nil
                      ? UserDefaults.standard.bool(forKey: "iconLabelEnabled.\(key)")
                      : fallback.menuLabelEnabled
        return Slot(symbolName: symbol, color: color, menuLabel: label, menuLabelEnabled: enabled)
    }

    private static func saveColor(_ color: NSColor, forKey key: String) {
        let c = color.usingColorSpace(.sRGB) ?? color
        UserDefaults.standard.set(
            [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent],
            forKey: key
        )
    }

    private static func loadColor(forKey key: String) -> NSColor? {
        guard let arr = UserDefaults.standard.array(forKey: key) as? [Double],
              arr.count == 4 else { return nil }
        return NSColor(srgbRed: arr[0], green: arr[1], blue: arr[2], alpha: arr[3])
    }
}

// MARK: - Notification name

extension Notification.Name {
    static let ethernetAvailabilityChanged = Notification.Name("ethernetAvailabilityChanged")
    static let iconPreferencesChanged     = Notification.Name("iconPreferencesChanged")
    static let settingsWindowDidBecomeKey = Notification.Name("settingsWindowDidBecomeKey")
    static let locationAuthorizationChanged = Notification.Name("locationAuthorizationChanged")
}
