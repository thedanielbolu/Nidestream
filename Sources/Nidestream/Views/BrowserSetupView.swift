import AppKit
import Observation
import SwiftUI

/// Which browsers have the extension, and when each last checked in. The extension says hello
/// every time its background script starts, which happens whenever the browser does anything with it.
@MainActor @Observable
final class ExtensionStatus {
    static let shared = ExtensionStatus()
    private static let key = "extension.lastSeen"

    private(set) var lastSeen: [String: Date]

    private init() {
        lastSeen = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Date] ?? [:]
    }

    var isConnected: Bool { !lastSeen.isEmpty }

    func record(_ browser: String) {
        lastSeen[browser] = Date()
        UserDefaults.standard.set(lastSeen, forKey: Self.key)
    }
}

/// A browser the extension can be added to.
struct KnownBrowser: Identifiable {
    /// The name the extension reports for itself.
    let id: String
    let appName: String
    let extensionsPage: String

    var isFirefox: Bool { id == "Firefox" }

    static let all = [
        KnownBrowser(id: "Chrome", appName: "Google Chrome", extensionsPage: "chrome://extensions"),
        KnownBrowser(id: "Brave", appName: "Brave Browser", extensionsPage: "brave://extensions"),
        KnownBrowser(id: "Edge", appName: "Microsoft Edge", extensionsPage: "edge://extensions"),
        KnownBrowser(id: "Vivaldi", appName: "Vivaldi", extensionsPage: "vivaldi://extensions"),
        KnownBrowser(id: "Opera", appName: "Opera", extensionsPage: "opera://extensions"),
        KnownBrowser(id: "Firefox", appName: "Firefox", extensionsPage: "about:debugging#/runtime/this-firefox"),
    ]

    static var installed: [KnownBrowser] { all.filter { $0.appURL != nil } }

    var appURL: URL? {
        let fm = FileManager.default
        return ["/Applications", NSHomeDirectory() + "/Applications"]
            .map { URL(fileURLWithPath: "\($0)/\(appName).app") }
            .first { fm.fileExists(atPath: $0.path) }
    }

    /// Opens the browser's extensions page and returns whether that worked. Chromium browsers refuse
    /// their internal pages from other apps' links and command lines, but open them when asked
    /// through AppleScript (macOS asks the user once to allow that).
    @discardableResult
    func openExtensionsPage() -> Bool {
        guard let appURL else { return false }
        if isFirefox {
            guard let executable = Bundle(url: appURL)?.executableURL else { return false }
            let process = Process()
            process.executableURL = executable
            process.arguments = [extensionsPage]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            return (try? process.run()) != nil
        }
        let script = """
        tell application "\(appName)"
            activate
            if (count of windows) is 0 then make new window
            tell front window to make new tab with properties {URL:"\(extensionsPage)"}
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        return error == nil
    }
}

struct BrowserSetupView: View {
    let close: () -> Void
    @State private var notice: String?
    private var status: ExtensionStatus { .shared }

    var body: some View {
        let browsers = KnownBrowser.installed
        DialogPage(width: 560, scrolls: true) {
            CardSection(footer: notice ?? "Add the Nidestream extension once, and downloads you start in the browser come here by themselves.") {
                if browsers.isEmpty { NoteRow(text: "No supported browser found in Applications.") }
                ForEach(browsers) { browser in
                    row(browser)
                    if browser.id != browsers.last?.id { RowSeparator(leading: 58) }
                }
            }
            CardSection(title: "Chrome, Brave, Edge, Vivaldi, Opera") {
                step(1, "Click the arrow beside the browser. Its extensions page opens.")
                step(2, "Turn on **Developer mode** at the top right of that page.")
                step(3, "Drag the **BrowserExtension** folder from Finder onto the page, or click **Load unpacked** and choose it.")
            }
            CardSection(footer: "Arc and other Chromium browsers work too: paste this in the address bar, then follow steps 2 and 3.") {
                PlainRow(title: "Copy chrome://extensions") { copy("chrome://extensions") }
            }
            CardSection(title: "Firefox", footer: "Firefox removes temporary add-ons when it quits.") {
                step(1, "Click the arrow beside Firefox, then **Load Temporary Add-on…**")
                step(2, "Choose **manifest.json** in the BrowserExtension folder.")
            }
            CardSection(title: "Safari", footer: "Safari can’t use the extension yet. Copy a download link and Nidestream offers to take it, or save this bookmark and click it on a file’s page.") {
                PlainRow(title: "Copy the Safari Bookmark") { copy("javascript:location.href='nidestream://add?url='+encodeURIComponent(location.href)") }
            }
        } buttons: {
            Button("Show Folder") { revealFolder() }
            Button("Copy Folder Path") {
                ExtensionInstaller.sync()
                copy(ExtensionInstaller.installedFolder.path)
            }
            .help("In the Load unpacked window, press ⇧⌘G and paste")
            Spacer()
            Button("Done", action: close).buttonStyle(GlassButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
        }
    }

    private func row(_ browser: KnownBrowser) -> some View {
        let seen = status.lastSeen[browser.id]
        return ItemRow(icon: browser.appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(), title: browser.appName,
                       detail: seen.map { "Connected · \($0.formatted(.relative(presentation: .named)))" } ?? "Not connected yet",
                       status: seen == nil ? .waiting : .done,
                       actionTitle: "Open Extensions Page", actionSymbol: "arrow.up.forward.circle.fill") { open(browser) }
    }

    private func open(_ browser: KnownBrowser) {
        revealFolder()
        if browser.openExtensionsPage() {
            notice = nil
        } else {
            copy(browser.extensionsPage)
            notice = "Couldn’t open it. \(browser.extensionsPage) is copied: paste it into \(browser.appName)’s address bar."
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ClipboardMonitor.shared.ignoreChangeCount = NSPasteboard.general.changeCount
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.tint).frame(width: 16)
            Text(text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9).padding(.horizontal, 16)
    }

    private func revealFolder() {
        ExtensionInstaller.sync()
        NSWorkspace.shared.activateFileViewerSelecting([ExtensionInstaller.installedFolder])
    }
}
