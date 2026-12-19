import AppKit
import ServiceManagement

/// Nidestream runs as a menu bar app (LSUIElement): no Dock icon until a window is open, and it
/// opens at login, so browser downloads are always taken over.
@MainActor
enum BackgroundApp {
    /// Shows the Dock icon, the app's menus and its place in ⌘-Tab while a window is open.
    static func start() {
        let names = [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification,
                     NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                // A closing window is still listed until this turn of the run loop is over.
                DispatchQueue.main.async { MainActor.assumeIsolated { updateDockIcon() } }
            }
        }
    }

    static func updateDockIcon() {
        // Panels (the menu bar panel, the download pop-up) don't count; dialogs and Settings do.
        let hasWindow = NSApp.windows.contains { window in
            !(window is NSPanel) && window.styleMask.contains(.titled) && (window.isVisible || window.isMiniaturized)
        }
        let wanted: NSApplication.ActivationPolicy = hasWindow ? .regular : .accessory
        if NSApp.activationPolicy() != wanted { NSApp.setActivationPolicy(wanted) }
    }

    /// Call just before showing a window, so it comes up with the Dock icon and menus in place.
    static func prepareToShowWindow() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    /// Whether macOS opened the app at login, rather than the user or a browser.
    static let launchedAtLogin: Bool = {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }()

    // MARK: - Open at login

    static var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    static var loginNeedsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Nidestream: couldn't change the login item: \(error.localizedDescription)")
        }
    }

    static func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Turns opening at login on the first time an installed copy runs. Never again after that, so
    /// turning it off (in Settings or System Settings) sticks.
    static func offerOpenAtLoginOnce() {
        let key = "loginItem.offered"
        guard !UserDefaults.standard.bool(forKey: key), Bundle.main.isAtStableLocation else { return }
        UserDefaults.standard.set(true, forKey: key)
        setOpensAtLogin(true)
    }
}

extension Bundle {
    /// False for a copy opened straight from the disk image, or one macOS moved to a temporary
    /// place (App Translocation): paths to those soon stop existing.
    var isAtStableLocation: Bool {
        bundleURL.pathExtension == "app"
            && !bundleURL.path.contains("/AppTranslocation/")
            && (try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly != true
    }
}
