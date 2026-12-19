import AppKit
import NidestreamCore
import SwiftUI

struct SettingsPage: View {
    var body: some View {
        PlainPage(title: "Settings") {
            HStack(alignment: .top, spacing: Mercury.margin) {
                column {
                    GeneralSettings()
                    BrowserSettings()
                    SpeedSettings()
                    VideoSettings()
                }
                column {
                    FileTypeSettings()
                    LoginSettings()
                    ConnectionSettings()
                }
            }
            .frame(maxWidth: 1200).frame(maxWidth: .infinity)
        }
    }
}

private func column(@ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 26, content: content).frame(maxWidth: .infinity, alignment: .topLeading)
}

private struct GeneralSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        CardSection(title: "Downloads") {
            OpenRow(title: "Save to", value: settings.prefs.downloadFolder.abbreviatingHome, symbol: "folder.fill", colour: .blue) {
                if let path = chooseFolder() { settings.prefs.downloadFolder = path }
            }
            RowSeparator(leading: 56)
            SwitchRow(title: "Tell me when they finish", symbol: "bell.fill", colour: .red, isOn: $settings.prefs.notify)
            RowSeparator(leading: 56)
            SwitchRow(title: "Offer links I copy", symbol: "doc.on.clipboard.fill", colour: .orange, isOn: $settings.prefs.monitorClipboard)
            RowSeparator(leading: 56)
            SwitchRow(title: "Keep the Mac awake while downloading", symbol: "cup.and.saucer.fill", colour: .brown, isOn: $settings.prefs.preventSleep)
            RowSeparator(leading: 56)
            SwitchRow(title: "Resume when Nidestream opens", symbol: "play.fill", colour: .green, isOn: $settings.prefs.resumeOnLaunch)
        }
        OpenAtLogin()
    }
}

/// Mirrors System Settings → General → Login Items, where it can be changed too.
private struct OpenAtLogin: View {
    @State private var isOn = BackgroundApp.opensAtLogin || BackgroundApp.loginNeedsApproval
    @State private var needsApproval = BackgroundApp.loginNeedsApproval

    var body: some View {
        CardSection(footer: needsApproval ? "macOS is waiting for you to allow it in Login Items."
                    : "Nidestream stays in the menu bar and takes over browser downloads.") {
            SwitchRow(title: "Open at login", symbol: "menubar.arrow.up.rectangle", colour: .indigo, isOn: $isOn)
                .onChange(of: isOn) { _, on in
                    BackgroundApp.setOpensAtLogin(on)
                    refresh()
                }
                .onAppear(perform: refresh)
                // It can change in System Settings, and this page stays alive behind the others.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
                .onChange(of: UIState.shared.page) { refresh() }
            if needsApproval {
                RowSeparator(leading: 56)
                OpenRow(title: "Open Login Items…") { BackgroundApp.openLoginItemsSettings() }
            }
        }
    }

    private func refresh() {
        needsApproval = BackgroundApp.loginNeedsApproval
        isOn = BackgroundApp.opensAtLogin || needsApproval
    }
}

private struct BrowserSettings: View {
    @Bindable private var settings = SettingsStore.shared
    private var bridge: BridgeStatus { .shared }

    var body: some View {
        let seen = ExtensionStatus.shared.lastSeen.keys.sorted().joined(separator: ", ")
        CardSection(title: "Browsers", footer: bridge.listening ? "In Safari, copy a download link and Nidestream offers to take it." : bridge.message) {
            OpenRow(title: "Connected", value: seen.isEmpty ? "None yet" : seen, symbol: "puzzlepiece.extension.fill", colour: .purple) {
                WindowPresenter.showBrowserSetup()
            }
            RowSeparator(leading: 56)
            SwitchRow(title: "Take over downloads", symbol: "arrow.down.circle.fill", colour: .blue, isOn: $settings.prefs.browserCapture)
            RowSeparator(leading: 56)
            SwitchRow(title: "Ask before each download", symbol: "questionmark.circle.fill", colour: .gray, isOn: $settings.prefs.askBeforeBrowserDownloads)
            RowSeparator()
            NumberRow(title: "Skip files smaller than (KB)", value: $settings.prefs.minCaptureSizeKB)
        }
    }
}

private struct SpeedSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        CardSection(title: "Speed") {
            SwitchRow(title: "Limit download speed", symbol: "gauge.with.dots.needle.33percent", colour: .orange, isOn: $settings.prefs.speedLimitEnabled)
            if settings.prefs.speedLimitEnabled {
                RowSeparator(leading: 56)
                NumberRow(title: "Maximum (KB/s)", value: $settings.prefs.speedLimitKBps)
            }
            RowSeparator()
            StepperRow(title: "Connections per download", value: $settings.prefs.connectionsPerDownload, range: 1...32)
            RowSeparator()
            StepperRow(title: "Downloads at a time", value: $settings.prefs.maxSimultaneous, range: 1...10)
        }
    }
}

private struct FileTypeSettings: View {
    @Bindable private var settings = SettingsStore.shared
    @State private var open: String?

    var body: some View {
        CardSection(title: "Categories", footer: "Each kind of file can have its own folder.") {
            ForEach($settings.prefs.categories) { $category in
                Button { open = open == category.id ? nil : category.id } label: {
                    HStack(spacing: 12) {
                        Image(systemName: category.symbol).font(.system(size: 16)).foregroundStyle(Mercury.caption).frame(width: 28)
                        Text(category.name).font(.system(size: 16, weight: .medium))
                        Spacer(minLength: 12)
                        Text(category.folder?.abbreviatingHome ?? "").font(.system(size: 16)).foregroundStyle(Mercury.caption)
                            .lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Mercury.caption)
                            .rotationEffect(.degrees(open == category.id ? 90 : 0)).accessibilityHidden(true)
                    }
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityValue(open == category.id ? "Open" : "")
                if open == category.id {
                    Group {
                        if category.id != FileCategory.generalID {
                            RowSeparator()
                            TextBlockRow(title: "File types", text: Self.list($category.extensions))
                        }
                        RowSeparator()
                        OpenRow(title: "Save to", value: category.folder?.abbreviatingHome ?? "Download folder") {
                            if let path = chooseFolder() { category.folder = path }
                        }
                        if category.folder != nil {
                            RowSeparator()
                            ActionRow(title: "Use the Download Folder", symbol: "arrow.uturn.backward.circle") { category.folder = nil }
                        }
                    }
                    .padding(.leading, 40)
                }
                if category.id != settings.prefs.categories.last?.id { RowSeparator(leading: 56) }
            }
        }
        CardSection(title: "Take over these file types", footer: "Used by the browser extension and for links you copy.") {
            TextBlockRow(title: "File types", text: Self.list($settings.prefs.captureExtensions))
            if settings.prefs.captureExtensions != defaultCaptureExtensions {
                RowSeparator()
                ActionRow(title: "Restore Defaults", symbol: "arrow.uturn.backward.circle") { settings.prefs.captureExtensions = defaultCaptureExtensions }
            }
        }
    }

    private static func list(_ extensions: Binding<[String]>) -> Binding<String> {
        Binding(get: { extensions.wrappedValue.joined(separator: " ") }, set: { extensions.wrappedValue = parse($0) })
    }

    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

private struct VideoSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        CardSection(title: "Video streams", footer: FFmpeg.path == nil
                    ? "FFmpeg isn’t installed, so streams are saved as .ts files, which VLC and IINA play. Install it with “brew install ffmpeg” to get .mp4 files."
                    : "Uses FFmpeg at \(FFmpeg.path ?? "").") {
            SwitchRow(title: "Convert streams to MP4", symbol: "film.fill", colour: .pink, isOn: $settings.prefs.remuxToMP4)
        }
    }
}

private struct LoginSettings: View {
    @Bindable private var settings = SettingsStore.shared
    @State private var host = ""
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        if !settings.prefs.siteLogins.isEmpty {
            CardSection(title: "Site logins") {
                ForEach(settings.prefs.siteLogins) { login in
                    ValueLine(title: login.host, symbol: "key.fill", colour: .gray) {
                        HStack(spacing: 10) {
                            Text(login.username).lineLimit(1).truncationMode(.middle)
                            Button {
                                Keychain.delete(account: login.keychainAccount)
                                settings.prefs.siteLogins.removeAll { $0.id == login.id }
                            } label: { Image(systemName: "minus.circle.fill").imageScale(.large) }
                            .buttonStyle(.borderless).help("Remove this login").accessibilityLabel("Remove the login for \(login.host)")
                        }
                    }
                    if login.id != settings.prefs.siteLogins.last?.id { RowSeparator(leading: 56) }
                }
            }
        }
        CardSection(title: "Add a site login", footer: "Used when a server asks for a name and password. Passwords are kept in your Keychain.") {
            FieldRow(title: "Server", prompt: "files.example.com", text: $host)
            RowSeparator()
            FieldRow(title: "Username", text: $username)
            RowSeparator()
            FieldRow(title: "Password", text: $password, isSecure: true)
            if !host.isEmpty, !username.isEmpty, !password.isEmpty {
                RowSeparator()
                ActionRow(title: "Add Login") {
                    let login = SiteLogin(host: host.trimmingCharacters(in: .whitespaces).lowercased(), username: username)
                    Keychain.set(password, account: login.keychainAccount)
                    settings.prefs.siteLogins.append(login)
                    (host, username, password) = ("", "", "")
                }
            }
        }
    }
}

private struct ConnectionSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        CardSection(title: "Connection") {
            StepperRow(title: "Retries per connection", value: $settings.prefs.maxRetries, range: 0...50)
            RowSeparator()
            StepperRow(title: "Timeout", shown: "\(settings.prefs.timeoutSeconds) s", value: $settings.prefs.timeoutSeconds, range: 5...300, step: 5)
            RowSeparator()
            PickerRow(title: "Proxy", selection: $settings.prefs.proxy.mode) {
                Text("System settings").tag(ProxySettings.Mode.system)
                Text("None").tag(ProxySettings.Mode.none)
                Text("HTTP / HTTPS").tag(ProxySettings.Mode.http)
                Text("SOCKS").tag(ProxySettings.Mode.socks)
            }
            if settings.prefs.proxy.mode == .http || settings.prefs.proxy.mode == .socks {
                RowSeparator()
                FieldRow(title: "Host", prompt: "proxy.example.com", text: $settings.prefs.proxy.host)
                RowSeparator()
                NumberRow(title: "Port", value: $settings.prefs.proxy.port)
            }
        }
        CardSection(title: "Identity", footer: "What Nidestream calls itself when it asks a server for a file.") {
            TextBlockRow(title: "User agent", text: $settings.prefs.userAgent)
            if settings.prefs.userAgent != Preferences.safariUserAgent {
                RowSeparator()
                ActionRow(title: "Use Safari’s", symbol: "arrow.uturn.backward.circle") { settings.prefs.userAgent = Preferences.safariUserAgent }
            }
        }
    }
}

extension String {
    /// A path with the home folder written as ~.
    var abbreviatingHome: String { (self as NSString).abbreviatingWithTildeInPath }
}

@MainActor
private func chooseFolder() -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    return panel.runModal() == .OK ? panel.url?.path : nil
}
