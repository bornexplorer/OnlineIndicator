import SwiftUI
import AppKit
import CoreWLAN
import CoreLocation

@main
struct OnlineIndicatorApp: App {

    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {

    private var statusItem: NSStatusItem!
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?

    private var wifiToggleView:       MenuWiFiToggleView?
    private var networkSectionHeader: NSMenuItem?
    private var networkSeparator:     NSMenuItem?
    private var wifiNameMenuItem:     NSMenuItem?
    private var connectionHeroItem:   NSMenuItem?
    private var connectionHeroView:   MenuHeroView?
    private var wifiToggleItem:       NSMenuItem?
    private var wifiSettingsItem:     NSMenuItem?
    private var networkSettingsItem:  NSMenuItem?
    private var ipv4MenuItem:         NSMenuItem?
    private var ipv6MenuItem:         NSMenuItem?
    private var mainMenu:             NSMenu?

    private var currentStatus: AppState.ConnectionStatus = .noNetwork
    private var lastIPv4: String?
    private var lastIPv6: String?

    private var launchTooltipFinished          = false
    private var receivedFirstStatus            = false
    private var suppressNextStatusPopover      = false
    private var suppressStatusUntilSSIDHandled = false

    private var lastKnownSSID: String?
    private var appInitiatedWiFiToggle  = false
    private var popoverManager: PopoverManager!
    private var pendingWifiNameInMenuEnable = false
    private var wifiPowerDebounce: Timer?
    private var ssidDebounce:      Timer?
    private var interfaceSwitchDebounce: Timer?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = SSIDManager.shared

        UserDefaults.standard.register(defaults: [
            "leftRightClickEnabled": true,
            "leftClickAction":       "wifi",
            "rightClickAction":      "menu",
            "leftRightClickSwapped": false,
            "hideIPv4":              false,
            "hideIPv6":              false,
            "useSSIDAsMenuBarLabel": false,
            "showWifiNameInMenu":    false
        ])

        if UserDefaults.standard.object(forKey: "refreshInterval") == nil {
            showOnboarding()
        } else {
            startApp()
        }
    }

    private func startApp() {
        setupStatusItem()

        if let ssid = SSIDManager.shared.currentSSID() {
            lastKnownSSID = ssid
        } else {
            fetchSSIDFromAirport { [weak self] ssid in
                self?.lastKnownSSID = ssid
            }
        }

        SSIDManager.shared.onAuthorizationChange = { [weak self] authorized in
            guard let self else { return }
            if authorized {
                self.lastKnownSSID = SSIDManager.shared.currentSSID() ?? self.lastKnownSSID
                if self.pendingWifiNameInMenuEnable {
                    self.pendingWifiNameInMenuEnable = false
                    UserDefaults.standard.set(true, forKey: "showWifiNameInMenu")
                }
            } else {
                UserDefaults.standard.set(false, forKey: "showWifiNameInMenu")
                NotificationCenter.default.post(name: .locationAuthorizationChanged, object: nil)

                self.fetchSSIDFromAirport { [weak self] ssid in
                    guard let self else { return }
                    self.lastKnownSSID = ssid
                    if UserDefaults.standard.bool(forKey: "useSSIDAsMenuBarLabel") {
                        self.updateIcon(for: self.currentStatus)
                    }
                }
                return
            }
            if UserDefaults.standard.bool(forKey: "useSSIDAsMenuBarLabel") {
                self.updateIcon(for: self.currentStatus)
            }
        }

        AppState.shared.statusUpdateHandler = { [weak self] status in
            guard let self else { return }

            let previous = self.currentStatus
            self.currentStatus = status
            self.updateIcon(for: status)

            self.receivedFirstStatus = true

            if UserDefaults.standard.bool(forKey: "useSSIDAsMenuBarLabel"),
               status == .connected || status == .blocked {
                if let ssid = SSIDManager.shared.currentSSID() {
                    if ssid != self.lastKnownSSID {
                        self.lastKnownSSID = ssid
                        self.updateIcon(for: self.currentStatus)
                    }
                } else {
                    self.fetchSSIDFromAirport { [weak self] ssid in
                        guard let self else { return }
                        if let ssid, ssid != self.lastKnownSSID {
                            self.lastKnownSSID = ssid
                            self.updateIcon(for: self.currentStatus)
                        }
                    }
                }
            }

            guard self.launchTooltipFinished else { return }
            if self.suppressStatusUntilSSIDHandled { return }
            if self.suppressNextStatusPopover {
                self.suppressNextStatusPopover = false
                return
            }
            guard status != previous else { return }
            self.popoverManager.showConnectionStatus(status, via: AppState.shared.activeInterface)
        }

        AppState.shared.checkNowResultHandler = { [weak self] status in
            guard let self else { return }
            self.popoverManager.showConnectionStatus(status, via: AppState.shared.activeInterface)
        }

        AppState.shared.interfaceSwitchHandler = { [weak self] old, new in
            guard let self else { return }
            self.updateIcon(for: self.currentStatus)

            // Only announce Wi-Fi <-> Ethernet switches, once the launch tooltip is done.
            guard self.launchTooltipFinished,
                  new == .wifi || new == .ethernet,
                  old == .wifi || old == .ethernet else { return }

            self.interfaceSwitchDebounce?.invalidate()
            self.interfaceSwitchDebounce = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
                guard let self else { return }
                let current = AppState.shared.activeInterface
                guard current == .wifi || current == .ethernet else { return }
                self.popoverManager.showInterfaceSwitched(to: current)
            }
        }

        AppState.shared.start()
        KeyboardShortcutManager.shared.start()

        KeyboardShortcutManager.shared.shortcutActionHandler = { [weak self] key in
            guard let self else { return }
            switch key {
            case KeyboardShortcutManager.wifiToggleKey:
                self.performWiFiToggle()
            case KeyboardShortcutManager.wifiSettingsKey:
                self.openWiFiSettingsWithNotice()
            case KeyboardShortcutManager.vpnSettingsKey:
                self.openNetworkSettingsWithNotice()
            default:
                break
            }
        }

        if wifiInterface != nil {
            CWWiFiClient.shared().delegate = self
            try? CWWiFiClient.shared().startMonitoringEvent(with: .powerDidChange)
            try? CWWiFiClient.shared().startMonitoringEvent(with: .ssidDidChange)
        }

        NotificationCenter.default.addObserver(
            forName: .iconPreferencesChanged, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if UserDefaults.standard.bool(forKey: "useSSIDAsMenuBarLabel") {
                let ssid = SSIDManager.shared.currentSSID()
                if let ssid {
                    self.lastKnownSSID = ssid
                    self.updateIcon(for: self.currentStatus)
                } else {
                    self.fetchSSIDFromAirport { [weak self] ssid in
                        guard let self else { return }
                        if let ssid { self.lastKnownSSID = ssid }
                        self.updateIcon(for: self.currentStatus)
                    }
                }
            } else {
                self.updateIcon(for: self.currentStatus)
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.popoverManager.showLaunchTooltip()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.7) { [weak self] in
            guard let self else { return }
            self.launchTooltipFinished = true
            if self.receivedFirstStatus {
                self.popoverManager.showConnectionStatus(self.currentStatus, via: AppState.shared.activeInterface)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow { settingsWindow = nil }
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        updateWiFiToggleView()

        let addresses = IPAddressProvider.current(activeInterfaceName: AppState.shared.activeInterfaceName)
        lastIPv4 = addresses.ipv4
        lastIPv6 = addresses.ipv6

        let hideIPv4     = UserDefaults.standard.bool(forKey: "hideIPv4")
        let hideIPv6     = UserDefaults.standard.bool(forKey: "hideIPv6")
        let showWifiName = UserDefaults.standard.bool(forKey: "showWifiNameInMenu")
        let onEthernet   = AppState.shared.activeInterface == .ethernet
            || (AppState.shared.activeInterface != .wifi && AppState.shared.lastActiveInterface == .ethernet)

        // Menu adapts to the connection type: Wi-Fi rows only apply to Wi-Fi.
        let hasWifi = wifiInterface != nil
        wifiToggleItem?.isHidden   = !hasWifi
        wifiSettingsItem?.isHidden = !hasWifi
        updateConnectionHero()

        let ssid = SSIDManager.shared.currentSSID() ?? lastKnownSSID

        // Show the Network section only if at least one row is enabled in Settings and has a value.
        let wifiNameAvailable = showWifiName && !onEthernet && ssid != nil
        let ipv4Available     = !hideIPv4 && addresses.ipv4 != nil
        let ipv6Available     = !hideIPv6 && addresses.ipv6 != nil
        let showNetworkSection = wifiNameAvailable || ipv4Available || ipv6Available
        networkSectionHeader?.isHidden = !showNetworkSection
        networkSeparator?.isHidden     = !showNetworkSection

        if showWifiName && !onEthernet && showNetworkSection {
            wifiNameMenuItem?.isHidden = false
            if let ssid {
                let view = MenuWifiNameView(frame: NSRect(x: 0, y: 0, width: 280, height: 22),
                                           attributedTitle: wifiNameAttributedString(ssid: ssid))
                wifiNameMenuItem?.view      = view
                wifiNameMenuItem?.action    = nil
                wifiNameMenuItem?.target    = nil
                wifiNameMenuItem?.isEnabled = false
            } else {
                wifiNameMenuItem?.view      = nil
                wifiNameMenuItem?.action    = #selector(enableWifiNameFromMenu)
                wifiNameMenuItem?.target    = self
                wifiNameMenuItem?.isEnabled = true
                wifiNameMenuItem?.attributedTitle = wifiNameUnavailableAttributedString()
            }
        } else {
            wifiNameMenuItem?.isHidden = true
        }

        ipv4MenuItem?.isHidden = hideIPv4 || !showNetworkSection
        ipv6MenuItem?.isHidden = hideIPv6 || !showNetworkSection

        if !hideIPv4 {
            ipv4MenuItem?.attributedTitle = ipAttributedString(
                label: "IPv4", value: addresses.ipv4 ?? "Unavailable", available: addresses.ipv4 != nil)
        }
        if !hideIPv6 {
            ipv6MenuItem?.attributedTitle = ipAttributedString(
                label: "IPv6", value: addresses.ipv6 ?? "Unavailable", available: addresses.ipv6 != nil)
        }
    }

    // MARK: - Menu Setup

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        popoverManager = PopoverManager { [weak self] in self?.statusItem.button }
        updateIcon(for: .noNetwork)

        let menu = NSMenu()
        menu.delegate = self
        menu.minimumWidth = 280

        // Hero section: how the Mac is connected right now.
        let heroView = MenuHeroView(frame: NSRect(x: 0, y: 0, width: 280, height: 62))
        connectionHeroView = heroView
        let heroItem = NSMenuItem()
        heroItem.view = heroView
        heroItem.isEnabled = false
        connectionHeroItem = heroItem
        menu.addItem(heroItem)

        menu.addItem(.separator())

        let toggleView = MenuWiFiToggleView(frame: NSRect(x: 0, y: 0, width: 280, height: 38))
        toggleView.toggleAction = { [weak self] in self?.performWiFiToggleFromMenu() }
        wifiToggleView = toggleView
        let toggleItem = NSMenuItem()
        toggleItem.view = toggleView
        wifiToggleItem = toggleItem
        menu.addItem(toggleItem)

        let networkSep = NSMenuItem.separator()
        networkSeparator = networkSep
        menu.addItem(networkSep)

        let networkHeader = sectionHeaderItem(title: "Network")
        networkSectionHeader = networkHeader
        menu.addItem(networkHeader)

        let wifiNameItem = NSMenuItem(title: "", action: #selector(enableWifiNameFromMenu), keyEquivalent: "")
        wifiNameItem.target = self
        wifiNameItem.isEnabled = true
        wifiNameMenuItem = wifiNameItem
        menu.addItem(wifiNameItem)

        let ipv4Item = NSMenuItem(title: "", action: #selector(copyIPv4), keyEquivalent: "")
        ipv4Item.target = self
        ipv4Item.toolTip = "Click to copy"
        ipv4Item.attributedTitle = ipAttributedString(label: "IPv4", value: "Loading…", available: false)
        ipv4MenuItem = ipv4Item
        menu.addItem(ipv4Item)

        let ipv6Item = NSMenuItem(title: "", action: #selector(copyIPv6), keyEquivalent: "")
        ipv6Item.target = self
        ipv6Item.toolTip = "Click to copy"
        ipv6Item.attributedTitle = ipAttributedString(label: "IPv6", value: "Loading…", available: false)
        ipv6MenuItem = ipv6Item
        menu.addItem(ipv6Item)

        menu.addItem(.separator())

        let wifiSettingsItem = NSMenuItem(title: "Wi-Fi Settings…",
                                          action: #selector(openWiFiSettingsFromMenu), keyEquivalent: "")
        wifiSettingsItem.target = self
        self.wifiSettingsItem = wifiSettingsItem
        menu.addItem(wifiSettingsItem)

        let networkSettings = NSMenuItem(title: "Network Settings…",
                                         action: #selector(openNetworkSettingsFromMenu), keyEquivalent: "")
        networkSettings.target = self
        networkSettingsItem = networkSettings
        menu.addItem(networkSettings)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings",
                                      action: #selector(openSettingsFromMenu), keyEquivalent: "")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gear", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "")
        quitItem.target = self
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quitItem)

        menu.addItem(.separator())

        let infoRow = MenuAppInfoView(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        let infoItem = NSMenuItem()
        infoItem.view      = infoRow
        infoItem.isEnabled = false
        menu.addItem(infoItem)

        mainMenu = menu

        statusItem.button?.target = self
        statusItem.button?.action = #selector(handleStatusItemClick)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    // MARK: - Connection row

    /// Refreshes the hero header: how the Mac is connected, in plain language.
    private func updateConnectionHero() {
        let active = AppState.shared.activeInterface
        let iconInterface = effectiveIconInterface
        let tint = IconPreferences.slot(for: currentStatus, interface: iconInterface).color

        let symbol: String
        let title: String
        var detail: String

        switch active {
        case .wifi:
            symbol = "wifi"
            title  = "Connected via Wi-Fi"
            detail = SSIDManager.shared.currentSSID() ?? lastKnownSSID ?? "Wireless network"
        case .ethernet:
            symbol = "cable.connector"
            title  = "Connected via Ethernet"
            detail = "Wired connection"
        case .other:
            symbol = "network"
            title  = "Connected"
            detail = "Network connection"
        case .none:
            symbol = iconInterface == .ethernet ? "cable.connector.slash" : "wifi.slash"
            title  = "No connection"
            detail = "Check your Wi-Fi or cable"
        }
        if active != .none && currentStatus == .blocked { detail = "Connected, but no internet" }

        connectionHeroView?.setState(symbol: symbol, tint: tint, title: title, detail: detail)
    }

    // MARK: - Section header helper

    private func sectionHeaderItem(title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.tertiaryLabelColor
        ])
        return item
    }

    // MARK: - Wi-Fi helpers

    private var wifiInterface: CWInterface? { CWWiFiClient.shared().interface() }

    private func fetchSSIDFromAirport(completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let airportPath = "/System/Library/PrivateFrameworks/Apple80211.framework" +
                              "/Versions/Current/Resources/airport"
            guard FileManager.default.isExecutableFile(atPath: airportPath) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: airportPath)
            process.arguments     = ["-I"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError  = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                                encoding: .utf8) ?? ""
            var parsed: String?
            for line in output.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("SSID: ") {
                    let value = String(trimmed.dropFirst("SSID: ".count))
                        .trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty { parsed = value }
                    break
                }
            }
            DispatchQueue.main.async { completion(parsed) }
        }
    }

    private func updateWiFiToggleView() {
        if let iface = wifiInterface {
            let isOn = iface.powerOn()
            // Plain-language status: is Wi-Fi actually carrying traffic?
            let detail: String
            if !isOn {
                detail = "Turned off"
            } else {
                switch AppState.shared.activeInterface {
                case .wifi:     detail = "Your Mac is using Wi-Fi"
                case .ethernet: detail = "On, but Ethernet is being used"
                default:        detail = "On and ready to use"
                }
            }
            wifiToggleView?.setState(isOn: isOn, isAvailable: true, detail: detail)
        } else {
            wifiToggleView?.setState(isOn: false, isAvailable: false, detail: "Not available on this Mac")
        }
    }

    private func performWiFiToggleFromMenu() {
        mainMenu?.cancelTracking()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.performWiFiToggle()
        }
    }

    private func performWiFiToggle() {
        guard let iface = wifiInterface else { return }
        let turningOn = !iface.powerOn()
        appInitiatedWiFiToggle = true
        popoverManager.showWiFiToggling(turningOn: turningOn)
        do { try iface.setPower(turningOn) }
        catch {
            appInitiatedWiFiToggle = false
            popoverManager.dismiss()
        }
    }

    // MARK: - Open-window helpers (popover and window appear together)

    /// Shows the notice popover and opens the window in the same moment.
    /// `fromMenu` adds a tiny delay so the status menu can finish closing first.
    private func openWithNotice(_ notice: String, fromMenu: Bool = false, open: @escaping () -> Void) {
        let work = { [weak self] in
            self?.popoverManager.showOpeningNotice(notice)
            open()
        }
        if fromMenu {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
        } else {
            work()
        }
    }

    private func openWiFiSettingsWithNotice(fromMenu: Bool = false) {
        openWithNotice("Opening Wi-Fi Settings", fromMenu: fromMenu) { [weak self] in self?.openWiFiSettings() }
    }

    private func openNetworkSettingsWithNotice(fromMenu: Bool = false) {
        openWithNotice("Opening Network Settings", fromMenu: fromMenu) { [weak self] in self?.openVPNSettings() }
    }

    private func openSettingsWithNotice(fromMenu: Bool = false) {
        openWithNotice("Opening Settings", fromMenu: fromMenu) { [weak self] in self?.openSettings() }
    }

    @objc private func openWiFiSettingsFromMenu()    { openWiFiSettingsWithNotice(fromMenu: true) }
    @objc private func openNetworkSettingsFromMenu() { openNetworkSettingsWithNotice(fromMenu: true) }
    @objc private func openSettingsFromMenu()        { openSettingsWithNotice(fromMenu: true) }

    // MARK: - Click Handling

    @objc private func handleStatusItemClick() {
        guard let event = NSApp.currentEvent else { return }

        let enabled  = UserDefaults.standard.bool(forKey: "leftRightClickEnabled")
        let swapped  = UserDefaults.standard.bool(forKey: "leftRightClickSwapped")
        let leftAct  = UserDefaults.standard.string(forKey: "leftClickAction")  ?? "wifi"
        let rightAct = UserDefaults.standard.string(forKey: "rightClickAction") ?? "menu"

        guard enabled else { showDropdownMenu(); return }

        let isLeft = event.type == .leftMouseUp
        let action = swapped
            ? (isLeft ? rightAct : leftAct)
            : (isLeft ? leftAct  : rightAct)

        performAction(action)
    }

    private func performAction(_ action: String) {
        switch action {
        case "none":
            break
        case "connectionSettings":
            // Opens the settings that match how the Mac is connected right now.
            if effectiveIconInterface == .ethernet {
                openNetworkSettingsWithNotice()
            } else {
                openWiFiSettingsWithNotice()
            }
        case "wifi":
            openWiFiSettingsWithNotice()
        case "vpnSettings":
            openNetworkSettingsWithNotice()
        case "checkNow":
            popoverManager.showChecking()
            AppState.shared.checkNow()
        case "wifiToggle":
            performWiFiToggle()
        case "settings":
            openSettingsWithNotice()
        default:
            showDropdownMenu()
        }
    }

    private func showDropdownMenu() {
        statusItem.menu = mainMenu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func openWiFiSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func openVPNSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - IP attributed string

    private func ipAttributedString(label: String, value: String, available: Bool) -> NSAttributedString {
        let result = NSMutableAttributedString()
        result.append(NSAttributedString(string: label, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]))
        result.append(NSAttributedString(string: "   ", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        ]))
        result.append(NSAttributedString(string: value, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: available ? NSColor.labelColor : NSColor.tertiaryLabelColor
        ]))
        return result
    }

    private func wifiNameAttributedString(ssid: String) -> NSAttributedString {
        let s = NSMutableAttributedString()
        s.append(NSAttributedString(string: "Wi-Fi  ", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]))
        s.append(NSAttributedString(string: ssid, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.labelColor
        ]))
        return s
    }

    private func wifiNameUnavailableAttributedString() -> NSAttributedString {
        let s = NSMutableAttributedString()
        s.append(NSAttributedString(string: "Wi-Fi  ", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]))
        s.append(NSAttributedString(string: "Requires Location Access", attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.controlAccentColor
        ]))
        return s
    }

    @objc private func enableWifiNameFromMenu() {
        mainMenu?.cancelTracking()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            switch SSIDManager.shared.authorizationStatus {
            case .authorizedAlways:
                UserDefaults.standard.set(true, forKey: "showWifiNameInMenu")
                self.lastKnownSSID = SSIDManager.shared.currentSSID() ?? self.lastKnownSSID
            case .notDetermined:
                let alert = NSAlert()
                alert.messageText     = "Location Access Needed"
                alert.informativeText = "To read your Wi-Fi network name, \(AppInfo.appName) needs Location Services access. Your location is never stored or shared — macOS requires it solely to identify which network you're connected to."
                alert.addButton(withTitle: "Allow Access")
                alert.addButton(withTitle: "Not Now")
                alert.alertStyle = .informational
                if alert.runModal() == .alertFirstButtonReturn {
                    self.pendingWifiNameInMenuEnable = true
                    SSIDManager.shared.requestAuthorization()
                }
            default:
                let alert = NSAlert()
                alert.messageText     = "Location Access Disabled"
                alert.informativeText = "Location Services are currently disabled for \(AppInfo.appName) or this Mac. macOS requires this to identify which Wi-Fi network you're connected to — your location is never stored or shared.\n\nEnable it in System Settings → Privacy & Security → Location Services."
                alert.addButton(withTitle: "Open Privacy Settings")
                alert.addButton(withTitle: "Not Now")
                if alert.runModal() == .alertFirstButtonReturn,
                   let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    // MARK: - Copy actions

    @objc private func copyIPv4() {
        guard let ip = lastIPv4 else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ip, forType: .string)
        popoverManager.showCopied("IPv4 Copied")
    }

    @objc private func copyIPv6() {
        guard let ip = lastIPv6 else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ip, forType: .string)
        popoverManager.showCopied("IPv6 Copied")
    }

    // MARK: - Onboarding

    private func showOnboarding() {
        let view = OnboardingView { [weak self] in
            self?.startApp()
            self?.onboardingWindow = nil
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 480),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.center()
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.makeKeyAndOrderFront(nil)
        onboardingWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Icon

    /// Which interface's icon slots apply: the active one, else the last active one.
    private var effectiveIconInterface: IconPreferences.Interface {
        switch AppState.shared.activeInterface {
        case .ethernet: return .ethernet
        case .wifi:     return .wifi
        case .other, .none:
            return AppState.shared.lastActiveInterface == .ethernet ? .ethernet : .wifi
        }
    }

    private func updateIcon(for status: AppState.ConnectionStatus) {
        guard let button = statusItem.button else { return }

        let iconInterface = effectiveIconInterface
        let pref = IconPreferences.slot(for: status, interface: iconInterface)

        let symbolName: String
        let color: NSColor

        if NSImage(systemSymbolName: pref.symbolName, accessibilityDescription: nil) != nil {
            symbolName = pref.symbolName
            color = pref.color
        } else {
            let fallback = IconPreferences.defaultSlot(for: status, interface: iconInterface)
            symbolName = fallback.symbolName
            color = fallback.color
        }

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        guard let baseImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }

        let tinted = baseImage.copy() as! NSImage
        tinted.lockFocus()
        color.set()
        NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
        tinted.unlockFocus()

        let useSSIDLabel = UserDefaults.standard.bool(forKey: "useSSIDAsMenuBarLabel")
        var rawLabel  = String(pref.menuLabel.prefix(15)).trimmingCharacters(in: .whitespaces)
        var showLabel = pref.menuLabelEnabled && !rawLabel.isEmpty

        if useSSIDLabel && iconInterface == .wifi && (status == .connected || status == .blocked) {
            let ssid = SSIDManager.shared.currentSSID() ?? lastKnownSSID ?? ""
            if !ssid.isEmpty {
                rawLabel  = String(ssid.prefix(15))
                showLabel = true
            }
        }

        let barHeight = NSStatusBar.system.thickness
        let iconSize  = tinted.size

        if showLabel {
            let font = NSFont.systemFont(ofSize: 12, weight: IconPreferences.labelWeight.fontWeight)
            let attachment = NSTextAttachment()
            attachment.image = tinted
            attachment.bounds = NSRect(
                x: 0, y: (font.capHeight - iconSize.height) / 2,
                width: iconSize.width, height: iconSize.height
            )
            let textAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: IconPreferences.labelUsesIconColor ? color : NSColor.labelColor,
                .baselineOffset: 0
            ]
            let full = NSMutableAttributedString()
            full.append(NSAttributedString(attachment: attachment))
            full.append(NSAttributedString(string: " " + rawLabel, attributes: textAttrs))
            button.image = nil
            button.imagePosition = .noImage
            button.attributedTitle = full
            return
        }

        let finalImage = NSImage(size: NSSize(width: barHeight, height: barHeight), flipped: false) { rect in
            let ox = (rect.width  - iconSize.width)  / 2
            let oy = (rect.height - iconSize.height) / 2
            tinted.draw(in: NSRect(x: ox, y: oy, width: iconSize.width, height: iconSize.height))
            return true
        }

        finalImage.isTemplate  = false
        button.image           = finalImage
        button.attributedTitle = NSAttributedString(string: "")
        button.imagePosition   = .imageOnly
    }

    // MARK: - Settings

    @objc func openSettings() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .settingsWindowDidBecomeKey, object: nil)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 670),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.center()
        window.title = AppInfo.appName
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.contentView = NSHostingView(rootView: SettingsView())
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - CWEventDelegate

extension AppDelegate: CWEventDelegate {

    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            self.wifiPowerDebounce?.invalidate()
            self.wifiPowerDebounce = Timer.scheduledTimer(
                withTimeInterval: 0.3, repeats: false
            ) { [weak self] _ in
                guard let self, let iface = self.wifiInterface else { return }
                let isOn = iface.powerOn()

                if !isOn { self.lastKnownSSID = nil }

                self.suppressNextStatusPopover = true

                if self.appInitiatedWiFiToggle {
                    self.appInitiatedWiFiToggle = false
                    self.popoverManager.dismiss()
                    self.popoverManager.showWiFiPowerChanged(isOn: isOn)
                } else {
                    self.popoverManager.showWiFiPowerChanged(isOn: isOn)
                }

                self.updateWiFiToggleView()
            }
        }
    }

    func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            self.suppressStatusUntilSSIDHandled = true
            self.ssidDebounce?.invalidate()

            self.ssidDebounce = Timer.scheduledTimer(
                withTimeInterval: 2.0, repeats: false
            ) { [weak self] _ in
                guard let self else { return }

                let statusSnapshot = self.currentStatus

                self.fetchSSIDFromAirport { [weak self] airportSSID in
                    guard let self else { return }

                    defer { self.suppressStatusUntilSSIDHandled = false }

                    let ssid = SSIDManager.shared.currentSSID() ?? airportSSID

                    if let ssid {
                        if let previous = self.lastKnownSSID, previous != ssid {
                            self.popoverManager.showNetworkSwitched(to: ssid)
                        }
                        self.lastKnownSSID = ssid
                        self.updateIcon(for: self.currentStatus)
                        return
                    }

                    guard let iface = self.wifiInterface, iface.powerOn() else { return }
                    guard self.lastKnownSSID != nil else { return }

                    guard case .noNetwork = statusSnapshot else {
                        self.lastKnownSSID = nil
                        self.updateIcon(for: self.currentStatus)
                        return
                    }

                    self.lastKnownSSID = nil
                    self.popoverManager.showNoNetwork()
                }
            }
        }
    }
}

// MARK: - Menu Wi-Fi Name View (non-interactive display row)

private class MenuWifiNameView: NSView {

    private let attributed: NSAttributedString

    init(frame: NSRect, attributedTitle: NSAttributedString) {
        self.attributed = attributedTitle
        super.init(frame: frame)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let size = attributed.size()
        let y = (bounds.height - size.height) / 2
        attributed.draw(at: NSPoint(x: 14, y: y))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Wi-Fi Toggle Menu Row

private class MenuWiFiToggleView: NSView {

    var toggleAction: (() -> Void)?

    private var isOn        = false
    private var isAvailable = true
    private var detail      = ""

    private let pillW: CGFloat = 38
    private let pillH: CGFloat = 22
    private let rpad:  CGFloat = 17

    func setState(isOn: Bool, isAvailable: Bool, detail: String) {
        self.isOn        = isOn
        self.isAvailable = isAvailable
        self.detail      = detail
        needsDisplay = true
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        autoresizingMask = [.width]
        updateTrackingAreas()
    }
    required init?(coder: NSCoder) { fatalError() }

    private var pillRect: NSRect {
        let pillX = bounds.width - rpad - pillW
        let pillY = (bounds.height - pillH) / 2
        return NSRect(x: pillX, y: pillY, width: pillW, height: pillH)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let lpad:     CGFloat = 17
        let iconSize: CGFloat = 13

        let iconColor  = isAvailable ? NSColor.labelColor : NSColor.disabledControlTextColor
        let iconSymbol = isOn ? "wifi" : "wifi.slash"
        if let iconImage = NSImage(systemSymbolName: iconSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: iconSize, weight: .regular)) {
            let tinted = iconImage.copy() as! NSImage
            tinted.lockFocus()
            iconColor.set()
            NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
            tinted.unlockFocus()
            let iconY = (bounds.height - tinted.size.height) / 2
            tinted.draw(in: NSRect(x: lpad, y: iconY, width: tinted.size.width, height: tinted.size.height))
        }

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuFont(ofSize: 13),
            .foregroundColor: isAvailable ? NSColor.labelColor : NSColor.disabledControlTextColor
        ]
        let titleStr  = NSAttributedString(string: "Wi-Fi", attributes: titleAttrs)
        let titleSize = titleStr.size()

        // Two lines: title above, plain-language status below.
        let detailStyle = NSMutableParagraphStyle()
        detailStyle.lineBreakMode = .byTruncatingTail
        let detailStr = NSAttributedString(string: detail, attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: isAvailable ? NSColor.secondaryLabelColor : NSColor.disabledControlTextColor,
            .paragraphStyle: detailStyle
        ])
        let detailSize = detailStr.size()
        let blockH     = titleSize.height + detailSize.height
        let blockY     = (bounds.height - blockH) / 2
        let textX      = lpad + iconSize + 6
        // Keep the subtitle clear of the toggle pill.
        let detailMaxW = max(0, pillRect.minX - 8 - textX)
        detailStr.draw(with: NSRect(x: textX, y: blockY, width: detailMaxW, height: detailSize.height),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        titleStr.draw(at: NSPoint(x: textX, y: blockY + detailSize.height))

        let pr = pillRect
        let pillColor: NSColor
        if !isAvailable {
            pillColor = NSColor(white: 0.5, alpha: 0.4)
        } else if isOn {
            pillColor = NSColor.controlAccentColor
        } else {
            pillColor = NSColor(white: 0.48, alpha: 1.0)
        }
        pillColor.setFill()
        NSBezierPath(roundedRect: pr, xRadius: pillH / 2, yRadius: pillH / 2).fill()

        let knobD: CGFloat = pillH - 4
        let knobX = isOn ? pr.minX + pillW - knobD - 2 : pr.minX + 2
        let knobY = pr.minY + 2
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: knobX, y: knobY, width: knobD, height: knobD)).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: pillRect,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self, userInfo: nil
        ))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        pillRect.contains(point) ? self : nil
    }

    override func mouseUp(with event: NSEvent) {
        guard isAvailable, pillRect.contains(convert(event.locationInWindow, from: nil)) else { return }
        toggleAction?()
    }
}

// MARK: - Menu App Info Row

private class MenuHeroView: NSView {

    private var symbol = "wifi"
    private var tint   = NSColor.systemGreen
    private var title  = ""
    private var detail = ""

    func setState(symbol: String, tint: NSColor, title: String, detail: String) {
        self.symbol = symbol
        self.tint   = tint
        self.title  = title
        self.detail = detail
        needsDisplay = true
    }

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let pad:  CGFloat = 14
        let tile: CGFloat = 40
        let tileRect = NSRect(x: pad, y: (bounds.height - tile) / 2, width: tile, height: tile)

        tint.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: tileRect, xRadius: 11, yRadius: 11).fill()

        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 20, weight: .medium)) {
            let tinted = image.copy() as! NSImage
            tinted.lockFocus()
            tint.set()
            NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
            tinted.unlockFocus()
            tinted.draw(in: NSRect(x: tileRect.midX - tinted.size.width / 2,
                                   y: tileRect.midY - tinted.size.height / 2,
                                   width: tinted.size.width, height: tinted.size.height))
        }

        let titleStr = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ])
        let detailStr = NSAttributedString(string: detail, attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor
        ])
        let blockH = titleStr.size().height + detailStr.size().height + 1
        let blockY = (bounds.height - blockH) / 2
        let textX  = tileRect.maxX + 12
        detailStr.draw(at: NSPoint(x: textX, y: blockY))
        titleStr.draw(at: NSPoint(x: textX, y: blockY + detailStr.size().height + 1))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - App Info Row

private class MenuAppInfoView: NSView {

    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let pad:  CGFloat = 14
        let midY: CGFloat = (bounds.height - 13) / 2

        let nameStr = NSAttributedString(string: AppInfo.appName, attributes: attrs)
        nameStr.draw(at: NSPoint(x: pad, y: midY))

        let versionStr = NSAttributedString(string: AppInfo.marketingVersion, attributes: attrs)
        let versionW = versionStr.size().width
        versionStr.draw(at: NSPoint(x: bounds.width - pad - versionW, y: midY))
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - SSID Manager

final class SSIDManager: NSObject, CLLocationManagerDelegate {

    static let shared = SSIDManager()

    private let locationManager = CLLocationManager()

    var onAuthorizationChange: ((Bool) -> Void)?

    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    var isAuthorized: Bool {
        authorizationStatus == .authorizedAlways
    }

    private override init() {
        super.init()
        locationManager.delegate = self
        authorizationStatus = locationManager.authorizationStatus
    }

    func requestAuthorization() {
        locationManager.requestAlwaysAuthorization()
    }

    func currentSSID() -> String? {
        guard isAuthorized else { return nil }
        return CWWiFiClient.shared().interface()?.ssid()
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        NotificationCenter.default.post(name: .locationAuthorizationChanged, object: nil)
        onAuthorizationChange?(isAuthorized)
    }
}
