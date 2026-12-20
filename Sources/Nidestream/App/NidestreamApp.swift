import AppKit
import NidestreamCore
import SwiftUI
import UserNotifications

struct NidestreamApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        AppScenes.all(main: AppScenes.mainWindow)
    }
}

/// The same app for macOS 15 and later, where SwiftUI can be told not to open the main window by
/// itself: the app delegate opens it when the user opened the app, and not at login or when a
/// browser started it. (Scenes can't be chosen with `if`, hence a second app.)
@available(macOS 15.0, *)
struct NidestreamAppWithQuietLaunch: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        AppScenes.all(main: AppScenes.mainWindow
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled))
    }
}

@MainActor
enum AppScenes {
    static var mainWindow: some Scene {
        Window("Nidestream", id: "main") {
            MainView()
                .frame(minWidth: 860, minHeight: 460)
        }
        .defaultSize(width: 1180, height: 680)
        .commands { AppCommands() }
    }

    @SceneBuilder static func all(main: some Scene) -> some Scene {
        main

        // Always there: it's how a menu bar app is reached.
        MenuBarExtra {
            MenuBarView()
        } label: {
            MenuBarLabel()
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            if UIRender.showsSamples {
                BackgroundApp.start()
                DispatchQueue.main.async { MainActor.assumeIsolated { UIRender.showSamples() } }
                return
            }
            SettingsStore.shared.onChange = { _ in DownloadManager.shared.applySettings() }
            DownloadManager.shared.load()
            BrowserBridge.shared.start()
            ClipboardMonitor.shared.start()
            Scheduler.shared.start()
            Notifier.setUp(delegate: self)
            ExtensionInstaller.sync()
            NativeHost.register()
            BackgroundApp.start()
            BackgroundApp.offerOpenAtLoginOnce()
            // Opened at login, or by a browser to hand it a download: stay in the menu bar.
            if CommandLine.arguments.contains(NativeHost.backgroundArgument) || BackgroundApp.launchedAtLogin { return }
            // Opened by the user: show the main window (on macOS 15 and later SwiftUI leaves that to us).
            DispatchQueue.main.async { MainActor.assumeIsolated { WindowPresenter.showMain() } }
            // Like IDM's installer, make sure the browser hookup isn't missed: until some browser
            // has connected, offer the setup assistant once per launch.
            if !ExtensionStatus.shared.isConnected {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    MainActor.assumeIsolated {
                        if !ExtensionStatus.shared.isConnected, !BrowserNotice.isDismissed { WindowPresenter.showBrowserSetup() }
                    }
                }
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let running = DownloadManager.shared.runningCount
            if running > 0 {
                let alert = NSAlert()
                alert.messageText = running == 1 ? "A download is in progress" : "\(running) downloads are in progress"
                alert.informativeText = "They'll be paused. You can resume them the next time you open Nidestream."
                alert.addButton(withTitle: "Quit")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
            }
            DownloadManager.shared.prepareForQuit()
            return .terminateNow
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again while it runs (Finder, Spotlight, Launchpad) shows the main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { WindowPresenter.showMain() }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls { URLSchemeHandler.handle(url) }
        }
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "New Download…", action: #selector(dockAdd), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Add Links…", action: #selector(dockAddLinks), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Resume All", action: #selector(dockResumeAll), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Pause All", action: #selector(dockPauseAll), keyEquivalent: "").target = self
        return menu
    }

    @objc private func dockAdd() { MainActor.assumeIsolated { WindowPresenter.showAdd() } }
    @objc private func dockAddLinks() { MainActor.assumeIsolated { WindowPresenter.showAddLinks() } }
    @objc private func dockResumeAll() { MainActor.assumeIsolated { DownloadManager.shared.resumeAll() } }
    @objc private func dockPauseAll() { MainActor.assumeIsolated { DownloadManager.shared.pauseAll() } }

    // MARK: Notifications

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let path = response.notification.request.content.userInfo["path"] as? String {
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
        completionHandler()
    }
}

struct AppCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { WindowPresenter.showSettings() }
                .keyboardShortcut(",")
        }
        CommandGroup(after: .textEditing) {
            Button("Find…") {
                WindowPresenter.showMain(page: UIState.shared.page == .settings ? .downloads : nil)
                DispatchQueue.main.async { UIState.shared.isSearching = true }   // once there is a field
            }
            .keyboardShortcut("f")
        }
        CommandGroup(replacing: .sidebar) {
            ForEach(Array([AppPage.downloads, .finished, .queue].enumerated()), id: \.element) { index, page in
                Button(page.title) { WindowPresenter.showMain(page: page) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Divider()
        }
        CommandGroup(replacing: .newItem) {
            Button("New Download…") { WindowPresenter.showAdd() }
                .keyboardShortcut("n")
            Button("Add Links…") { WindowPresenter.showAddLinks() }
                .keyboardShortcut("l")
            Button("Batch Download…") { WindowPresenter.showBatch() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Site Grabber…") { WindowPresenter.showGrabber() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Button("Import Links from Text File…") { Actions.importLinks() }
            Button("Export Links…") { Actions.exportLinks() }
        }
        CommandMenu("Downloads") {
            DownloadCommands()
        }
    }
}

private struct DownloadCommands: View {
    @Bindable private var settings = SettingsStore.shared
    private var ui: UIState { .shared }
    private var manager: DownloadManager { .shared }

    var body: some View {
        // For what is picked, which can only be seen in the main window.
        let nothingPicked = ui.selection.isEmpty || !ui.mainWindowIsKey
        Button("Details") { Actions.showDetails(ui.selection) }
            .keyboardShortcut("i")
            .disabled(nothingPicked || ui.selection.count != 1)
        Divider()
        Button("Resume") { Actions.resume(ui.selection) }
            .keyboardShortcut("r")
            .disabled(nothingPicked)
        Button("Pause") { Actions.pause(ui.selection) }
            .keyboardShortcut(".")
            .disabled(nothingPicked)
        Button("Restart") { Actions.restart(ui.selection) }
            .disabled(nothingPicked)
        Button("Remove…") {
            // In a text field the same keys delete to the start of the line.
            if let text = NSApp.keyWindow?.firstResponder as? NSTextView { text.deleteToBeginningOfLine(nil) } else { Actions.remove(ui.selection) }
        }
            .keyboardShortcut(.delete)
            .disabled(nothingPicked)
        Divider()
        Button("Resume All") { manager.resumeAll() }
            .keyboardShortcut("r", modifiers: [.command, .option])
        Button("Pause All") { manager.pauseAll() }
            .keyboardShortcut(".", modifiers: [.command, .option])
        Button("Remove Finished…") { Actions.remove(Set(manager.finishedItems.map(\.id))) }
            .disabled(manager.finishedItems.isEmpty)
        Divider()
        Button("Start Queue") { manager.startQueue() }
            .disabled(manager.queueRunning)
        Button("Stop Queue") { manager.stopQueue() }
            .disabled(!manager.queueRunning)
        Button("Schedule…") { WindowPresenter.showScheduler() }
            .keyboardShortcut("s", modifiers: [.command, .option])
        Divider()
        Toggle("Speed Limiter", isOn: $settings.prefs.speedLimitEnabled)
            .keyboardShortcut("l", modifiers: [.command, .option])
    }
}
