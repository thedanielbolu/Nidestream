import AppKit
import Mercury
import NidestreamCore
import SwiftUI

enum SettingsTab: String, CaseIterable, Hashable {
    case general, fileTypes, browsers, speed, schedule, network

    var title: String {
        switch self {
        case .general: return "General"
        case .fileTypes: return "File Types"
        case .browsers: return "Browsers"
        case .speed: return "Speed"
        case .schedule: return "Schedule"
        case .network: return "Network"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .fileTypes: return "folder.fill"
        case .browsers: return "puzzlepiece.extension.fill"
        case .speed: return "bolt.fill"
        case .schedule: return "calendar"
        case .network: return "globe"
        }
    }

    var colour: Color {
        switch self {
        case .general: return Mercury.accent
        case .fileTypes: return Hue.yellow
        case .browsers: return Hue.purple
        case .speed: return Hue.orange
        case .schedule: return Hue.red
        case .network: return Hue.teal
        }
    }
}

extension SettingsTab {
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

/// Settings: coloured symbols on a bar of glass along the top, and one page at a time under it, which slides in from the side
/// its tab is on. Every change applies at once.
struct SettingsPage: View {
    @Bindable private var ui = UIState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .top) {
                ZStack {
                    page(ui.settingsTab).id(ui.settingsTab)
                        .transition(SettingsSlide(tab: ui.settingsTab, width: area.size.width, isMoving: !reduceMotion))
                }
                .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: ui.settingsTab)
                BubbleBar(label: "Settings", items: SettingsTab.allCases.map { BubbleBarItem(id: $0, title: $0.title, symbol: $0.symbol, colour: $0.colour) },
                          size: .tabs, selection: $ui.settingsTab)
                    .padding(.top, 2)
            }
        }
        .buttonStyle(GlassButtonStyle())
        .foregroundStyle(Mercury.label)
    }

    private func page(_ tab: SettingsTab) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                switch tab {
                case .general: GeneralSettings()
                case .fileTypes: FileTypeSettings()
                case .browsers: BrowserSettings()
                case .speed: SpeedSettings()
                case .schedule: ScheduleSettings()
                case .network: NetworkSettings()
                }
            }
            .frame(maxWidth: 660)
            .padding(.horizontal, 36).padding(.top, 90).padding(.bottom, Theme.foot + 16)   // it scrolls under both bars
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .modifier(EndsBelowToolbar())
    }
}

/// Before macOS 26 nothing softens what scrolls up behind the toolbar, and it would run through the title there.
private struct EndsBelowToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) { content } else { content.clipped() }
    }
}

/// A page of Settings leaves on one side while the next comes in from the other.
private struct SettingsSlide: Transition {
    let tab: SettingsTab
    let width: CGFloat
    let isMoving: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        // Asked now, as the page that leaves was drawn before anyone knew where the next one is. It goes by its own place, or
        // it would turn back when the next change goes the other way.
        let ui = UIState.shared
        let side: CGFloat = phase == .willAppear ? (ui.settingsMoveForward ? 1 : -1) : phase == .didDisappear ? (tab.index < ui.settingsTab.index ? -1 : 1) : 0
        content.offset(x: isMoving ? side * width : 0).opacity(isMoving || phase.isIdentity ? 1 : 0).allowsHitTesting(phase.isIdentity)
    }
}

private struct GeneralSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        ControlGroupBox(title: "Download folder", note: "Each kind of file can have its own folder: see File Types.") {
            FolderField(path: settings.prefs.downloadFolder) {
                if let folder = FolderField.ask(startingAt: URL(fileURLWithPath: settings.prefs.downloadFolder)) {
                    settings.prefs.downloadFolder = folder.path
                }
            }
        }
        OpenAtLogin()
        ControlGroupBox(title: "Downloads") {
            SwitchLine(title: "Tell me when a download finishes", isOn: $settings.prefs.notify)
            SwitchLine(title: "Offer to download links I copy", isOn: $settings.prefs.monitorClipboard)
            SwitchLine(title: "Keep the Mac awake while downloading", isOn: $settings.prefs.preventSleep)
            SwitchLine(title: "Resume unfinished downloads when Nidestream opens", isOn: $settings.prefs.resumeOnLaunch)
        }
        ControlGroupBox(title: "Video streams", note: FFmpeg.path == nil
                        ? "FFmpeg isn’t installed, so streams are saved as .ts files, which VLC and IINA play. Install it with “brew install ffmpeg” to get .mp4 files."
                        : "Uses FFmpeg at \(FFmpeg.path ?? "").") {
            SwitchLine(title: "Convert streams to MP4", isOn: $settings.prefs.remuxToMP4).disabled(FFmpeg.path == nil)
        }
    }
}

/// Mirrors System Settings → General → Login Items, where it can be changed too.
private struct OpenAtLogin: View {
    @State private var isOn = BackgroundApp.loginItem != .off
    @State private var needsApproval = BackgroundApp.loginItem == .waiting

    var body: some View {
        ControlGroupBox(title: "Startup", note: needsApproval ? "macOS is waiting for you to allow it in Login Items."
                        : "Nidestream stays in the menu bar and takes over browser downloads.") {
            SwitchLine(title: "Open at login", isOn: $isOn)
            if needsApproval { Button("Open Login Items…") { BackgroundApp.openLoginItemsSettings() } }
        }
        .onChange(of: isOn) { _, on in
            guard on != (BackgroundApp.loginItem != .off) else { return }
            BackgroundApp.setOpensAtLogin(on)
            Task { await refresh() }
        }
        .task { await refresh() }
        // It can change in System Settings while this page is open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await refresh() } }
    }

    private func refresh() async {
        await BackgroundApp.lookUpLoginItem()
        needsApproval = BackgroundApp.loginItem == .waiting
        isOn = BackgroundApp.loginItem != .off
    }
}

private struct FileTypeSettings: View {
    @Bindable private var settings = SettingsStore.shared
    @State private var picked = FileCategory.defaults[0].id
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ControlGroupBox(title: "Categories", note: "Downloads are sorted by file type, and each category can have its own folder.") {
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 2) {
                    ForEach(settings.prefs.categories) { category in
                        CategoryButton(category: category, isPicked: category.id == picked) { picked = category.id }
                    }
                }
                .background(alignment: .top) {
                    // One drop of glass, which moves to the kind that is picked.
                    let place = settings.prefs.categories.firstIndex { $0.id == picked } ?? 0
                    PickedGlass(shape: Capsule()).frame(height: CategoryButton.height).offset(y: CGFloat(place) * (CategoryButton.height + 2))
                        .animation(Mercury.Motion.bubble(reduceMotion: reduceMotion), value: place)
                }
                .frame(width: 168)
                if let index = settings.prefs.categories.firstIndex(where: { $0.id == picked }) {
                    details($settings.prefs.categories[index]).id(picked)
                }
            }
            .padding(.top, 2)
        }
    }

    @ViewBuilder private func details(_ category: Binding<FileCategory>) -> some View {
        let folder = category.wrappedValue.folder
        VStack(alignment: .leading, spacing: 8) {
            Text("File types").font(.system(size: 12, weight: .medium))
            if category.wrappedValue.id == FileCategory.generalID {
                Note("Everything that fits no other category.")
            } else {
                ExtensionField(title: "File types", extensions: category.extensions)
            }
            Text("Save to").font(.system(size: 12, weight: .medium)).padding(.top, 8)
            FolderField(path: folder ?? settings.prefs.downloadFolder, isPlaceholder: folder == nil) {
                if let chosen = FolderField.ask(startingAt: URL(fileURLWithPath: folder ?? settings.prefs.downloadFolder)) {
                    category.wrappedValue.folder = chosen.path
                }
            }
            if folder == nil {
                Note("Same as the download folder.")
            } else {
                Button("Use the Download Folder") { category.wrappedValue.folder = nil }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CategoryButton: View {
    static let height: CGFloat = 30
    let category: FileCategory
    let isPicked: Bool
    let pick: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 9) {
                Image(systemName: category.symbol).symbolVariant(.fill).foregroundStyle(FileCategory.colour(of: category.id))
                    .brightness(isPicked ? 0.14 : 0).frame(width: 20).accessibilityHidden(true)
                Text(category.name).foregroundStyle(isPicked ? Mercury.accent : Mercury.label)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12).frame(height: Self.height)
            .background { Capsule().fill(isHovered && !isPicked ? Mercury.rowPressed : .clear) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

private struct BrowserSettings: View {
    @Bindable private var settings = SettingsStore.shared
    private var bridge: BridgeStatus { .shared }

    var body: some View {
        let seen = ExtensionStatus.shared.lastSeen
        let browsers = KnownBrowser.installed
        let others = seen.keys.filter { name in !browsers.contains { $0.id == name } }.sorted()
        ControlGroupBox(title: "Connected browsers", note: bridge.listening ? "In Safari, copy a download link and Nidestream offers to take it." : bridge.message) {
            ForEach(browsers) { browser in
                HStack(spacing: 9) {
                    Image(nsImage: browser.appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()).resizable().frame(width: 20, height: 20)
                        .accessibilityHidden(true)
                    Text(browser.appName).font(.system(size: 13)).frame(width: 161, alignment: .leading)
                    connected(seen[browser.id])
                }
            }
            ForEach(others, id: \.self) { name in
                HStack(spacing: 9) {
                    Image(systemName: "globe").foregroundStyle(Mercury.caption).frame(width: 20).accessibilityHidden(true)
                    Text(name).font(.system(size: 13)).frame(width: 161, alignment: .leading)
                    connected(seen[name])
                }
            }
            Button("Connect Browsers…") { WindowPresenter.showBrowserSetup() }.padding(.top, 4)
        }
        ControlGroupBox(title: "Downloads from browsers") {
            SwitchLine(title: "Take over downloads", isOn: $settings.prefs.browserCapture)
            SwitchLine(title: "Ask before each download", isOn: $settings.prefs.askBeforeBrowserDownloads)
            SettingLine(title: "Skip files smaller than") {
                NumberField(title: "Skip files smaller than, in KB", value: $settings.prefs.minCaptureSizeKB, range: 0...Preferences.largestKB)
                Text("KB").font(.system(size: 13)).foregroundStyle(Mercury.caption)
            }
        }
        ControlGroupBox(title: "File types to take over", note: "Used for browser downloads and for links you copy.") {
            ExtensionField(title: "File types to take over", extensions: $settings.prefs.captureExtensions, lines: 8)
            if settings.prefs.captureExtensions != defaultCaptureExtensions {
                Button("Restore Defaults") { settings.prefs.captureExtensions = defaultCaptureExtensions }
            }
        }
    }
}

extension BrowserSettings {
    @ViewBuilder fileprivate func connected(_ date: Date?) -> some View {
        if date != nil { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true) }
        Text(date.map { "Connected \($0.formatted(.relative(presentation: .named)))" } ?? "Not connected").font(.system(size: 12)).foregroundStyle(Mercury.caption)
    }
}

private struct SpeedSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        ControlGroupBox(title: "Speed limit", note: "For all downloads together. You can also turn it on and off from the menu bar.") {
            SwitchLine(title: "Limit download speed", isOn: $settings.prefs.speedLimitEnabled)
            SettingLine(title: "Maximum") {
                NumberField(title: "Speed limit in KB per second", value: $settings.prefs.speedLimitKBps, range: 1...Preferences.largestKB)
                Text("KB/s").font(.system(size: 13)).foregroundStyle(Mercury.caption)
            }
            .disabled(!settings.prefs.speedLimitEnabled).foregroundStyle(settings.prefs.speedLimitEnabled ? Mercury.label : Mercury.caption)
        }
        ControlGroupBox(title: "Connections", note: "Nidestream starts with a few per download and adds more only while they make it faster.") {
            SettingLine(title: "Connections per download") {
                StepField(title: "Connections per download", value: $settings.prefs.connectionsPerDownload, range: 1...32)
            }
            SettingLine(title: "Downloads at a time") {
                StepField(title: "Downloads at a time", value: $settings.prefs.maxSimultaneous, range: 1...10)
            }
        }
    }
}

private struct ScheduleSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        let isScheduled = settings.prefs.schedule.startEnabled || settings.prefs.schedule.stopEnabled
        ControlGroupBox(title: "Queue times", note: "Choose Add to Queue when you add links, and they wait for these times. Nidestream has to be open.") {
            time("Start the queue at", isOn: $settings.prefs.schedule.startEnabled, \.startMinutes)
            time("Stop the queue at", isOn: $settings.prefs.schedule.stopEnabled, \.stopMinutes)
            SettingLine(title: "On these days") { WeekdayPicker(days: $settings.prefs.schedule.days) }
                .disabled(!isScheduled).foregroundStyle(isScheduled ? Mercury.label : Mercury.caption)
        }
        ControlGroupBox(title: "When the queue finishes", note: settings.prefs.schedule.whenDone == .shutDown ? "macOS asks once for permission to control System Events." : nil) {
            BubbleBar(label: "When the queue finishes", items: PostQueueAction.allCases.map { BubbleBarItem(id: $0, title: $0.shortTitle) },
                      size: .words(pitch: 100), selection: $settings.prefs.schedule.whenDone)
        }
    }

    private func time(_ title: String, isOn: Binding<Bool>, _ keyPath: WritableKeyPath<Schedule, Int>) -> some View {
        SettingLine(title: title) {
            DatePicker(title, selection: Binding(get: {
                let minutes = settings.prefs.schedule[keyPath: keyPath]
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
            }, set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings.prefs.schedule[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }), displayedComponents: .hourAndMinute)
            .labelsHidden().disabled(!isOn.wrappedValue)
            Toggle(title, isOn: isOn).toggleStyle(.switch).tint(.green).labelsHidden()
        }
    }
}

/// The days that are on are drops of glass, and days next to each other flow into one.
private struct WeekdayPicker: View {
    private static let size: CGFloat = 30
    @Binding var days: Set<Int>
    @Namespace private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let calendar = Calendar.current
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 4) {
            ForEach(order, id: \.self) { day in
                let isOn = days.contains(day)
                Button { if isOn { days.remove(day) } else { days.insert(day) } } label: {
                    Text(calendar.veryShortWeekdaySymbols[day - 1])
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isOn && isEnabled ? Mercury.accent : Mercury.caption)
                        .frame(width: Self.size, height: Self.size).contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.weekdaySymbols[day - 1]).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        // Under the letters, not around them: drops that flow together are drawn over what is inside them.
        .background {
            GlassGroup {
                HStack(spacing: 4) {
                    ForEach(order, id: \.self) { day in
                        ZStack {
                            Color.clear
                            if days.contains(day) { PickedGlass(shape: Circle()).glassPiece("day\(day)", in: glass) }
                        }
                        .frame(width: Self.size, height: Self.size)
                    }
                }
            }
        }
        .animation(Mercury.Motion.settle(reduceMotion: reduceMotion), value: days)
    }
}

private struct NetworkSettings: View {
    @Bindable private var settings = SettingsStore.shared

    var body: some View {
        ControlGroupBox(title: "When a connection fails") {
            SettingLine(title: "Retries per connection") {
                StepField(title: "Retries per connection", value: $settings.prefs.maxRetries, range: 0...50)
            }
            SettingLine(title: "Give up waiting after") {
                StepField(title: "Give up waiting after, in seconds", value: $settings.prefs.timeoutSeconds, range: 5...300, step: 5, unit: "seconds")
            }
        }
        ControlGroupBox(title: "Proxy") {
            SettingLine(title: "Use") {
                BubbleBar(label: "Proxy", items: [BubbleBarItem(id: ProxySettings.Mode.system, title: "System"), BubbleBarItem(id: .none, title: "None"),
                                                  BubbleBarItem(id: .http, title: "HTTP"), BubbleBarItem(id: .socks, title: "SOCKS")],
                          size: .words(pitch: 76), selection: $settings.prefs.proxy.mode)
            }
            if settings.prefs.proxy.mode == .http || settings.prefs.proxy.mode == .socks {
                SettingLine(title: "Host") {
                    BoxField(title: "Host", prompt: "proxy.example.com", text: $settings.prefs.proxy.host).frame(width: 240)
                }
                SettingLine(title: "Port") { NumberField(title: "Port", value: $settings.prefs.proxy.port, range: 0...65535) }
            }
        }
        ControlGroupBox(title: "User agent", note: "What Nidestream calls itself when it asks a server for a file.") {
            BoxField(title: "User agent", text: $settings.prefs.userAgent, lines: 4)
            if settings.prefs.userAgent != Preferences.safariUserAgent {
                Button("Use Safari’s") { settings.prefs.userAgent = Preferences.safariUserAgent }
            }
        }
        // They can't be added any more, but those of 1.0.6 and earlier are still used.
        if !settings.prefs.siteLogins.isEmpty {
            ControlGroupBox(title: "Saved website logins", note: "From an earlier version, and still used for these sites. Removing one deletes its password from your Keychain.") {
                ForEach(settings.prefs.siteLogins) { login in
                    SettingLine(title: "\(login.username) on \(login.host)") {
                        Button("Remove") {
                            Keychain.delete(account: login.keychainAccount)
                            settings.prefs.siteLogins.removeAll { $0.id == login.id }
                        }
                        .accessibilityLabel("Remove the login for \(login.host)")
                    }
                }
            }
        }
    }
}
