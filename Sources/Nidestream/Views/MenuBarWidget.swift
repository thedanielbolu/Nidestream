import AppKit
import NidestreamCore
import SwiftUI

struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow
    private var manager: DownloadManager { .shared }

    var body: some View {
        let speed = Fmt.speed(manager.totalSpeed)
        HStack(spacing: 3) {
            Image(systemName: manager.runningCount > 0 ? "arrow.down.circle.fill" : "arrow.down.circle")
            if manager.runningCount > 0, !speed.isEmpty { Text(speed).monospacedDigit() }
        }
        .onAppear {
            // The icon exists from launch, unlike the main window when a browser started the app,
            // so this is how "Open Nidestream" can open that window.
            if WindowPresenter.openMainWindowAction == nil {
                let open = openWindow
                WindowPresenter.openMainWindowAction = { open(id: "main") }
            }
        }
    }
}

/// The menu bar panel: the main window's first two pages in small, with everything else in its menu.
struct MenuBarView: View {
    enum Page { case downloads, finished }

    @State private var page: Page
    private var manager: DownloadManager { .shared }

    init(page: Page = .downloads) {
        _page = State(initialValue: page)
    }

    var body: some View {
        ZStack {
            PlainPage(title: "Nidestream") { downloads }.mercuryPage(isShown: page == .downloads)
            PlainPage(title: "Finished") { finished }.mercuryPage(isShown: page == .finished)
        }
        .frame(width: 380, height: 540)
        .mercuryChrome(
            bar: BubbleBar(label: "Pages", items: [
                BubbleBarItem(id: .downloads, title: "Downloads", symbol: "arrow.down.circle.fill", badge: failed, badgeMeaning: "need attention"),
                BubbleBarItem(id: .finished, title: "Finished", symbol: "checkmark.circle.fill"),
            ], selection: $page),
            leading: HStack(spacing: 8) {
                PanelMenu()
                Button("Open Nidestream", systemImage: "macwindow") { WindowPresenter.showMain() }
                    .labelStyle(.iconOnly).buttonStyle(GlassButtonStyle(isRound: true)).help("Open Nidestream")
            },
            actions: GlassActions(title: "Add Links…", action: { WindowPresenter.showAddLinks() }, second: bulk.title, secondHelp: bulk.help,
                                  secondShown: page == .downloads && bulk != .none, secondAction: bulk.run))
        // An edge, or the panel can't be told from a dark window behind it.
        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Mercury.glassEdge).allowsHitTesting(false) }
        .tint(Mercury.accent)
    }

    private var bulk: BulkAction { .current }
    private var failed: Int { manager.items.filter { $0.record.status == .failed }.count }

    @ViewBuilder private var downloads: some View {
        let items = manager.unfinishedItems
        BrowserNotice()
        if items.isEmpty {
            CardSection(footer: "Or start a download in your browser.") {
                ActionRow(title: "Add Links…") { WindowPresenter.showAddLinks() }
            }
        } else {
            VStack(alignment: .leading, spacing: 7) {
                Text([manager.statusLine, manager.overallProgress].compactMap { $0 }.joined(separator: "\n"))
                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(Mercury.caption)
                    .padding(.horizontal, 16)
                DownloadCard(items: items) { item in
                    UIState.shared.show(item)
                    WindowPresenter.showMain()
                }
            }
        }
    }

    @ViewBuilder private var finished: some View {
        let items = Array(manager.finishedItems.prefix(30))
        if items.isEmpty {
            CardSection { NoteRow(text: "Files you download show up here.") }
        } else {
            TimelineView(.everyMinute) { now in
                DownloadCard(items: items, now: now.date) { NSWorkspace.shared.open($0.record.fileURL) }
            }
        }
    }
}

private struct PanelMenu: View {
    @Bindable private var settings = SettingsStore.shared
    private var manager: DownloadManager { .shared }

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("New Download…") { WindowPresenter.showAdd() }
            Button("Add Links…") { WindowPresenter.showAddLinks() }
            Button("Batch Download…") { WindowPresenter.showBatch() }
            Divider()
            Button("Resume All") { manager.resumeAll() }
            Button("Pause All") { manager.pauseAll() }
            Toggle("Limit Speed to \(Fmt.bytes(Int64(settings.prefs.speedLimitKBps) * 1024))/s", isOn: $settings.prefs.speedLimitEnabled)
            Button("Queue & Schedule…") { WindowPresenter.showScheduler() }
            Divider()
            Button("Connect Browsers…") { WindowPresenter.showBrowserSetup() }
            Button("Settings…") { WindowPresenter.showSettings() }
            Divider()
            Button("Quit Nidestream") { NSApp.terminate(nil) }
        }
        .labelStyle(.iconOnly).menuStyle(.button).buttonStyle(GlassButtonStyle(isRound: true)).menuIndicator(.hidden).fixedSize()
        .help("More")
    }
}
