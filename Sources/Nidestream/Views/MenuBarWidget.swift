import AppKit
import Mercury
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

/// The menu bar panel: what is downloading and what has finished, with everything else in its menu.
struct MenuBarView: View {
    enum Page { case downloads, finished }

    @State private var page: Page
    private var manager: DownloadManager { .shared }

    init(page: Page = .downloads) {
        _page = State(initialValue: page)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                BubbleBar(label: "Pages", items: [
                    BubbleBarItem(id: .downloads, title: "Downloads", symbol: "arrow.down.circle"),
                    BubbleBarItem(id: .finished, title: "Finished", symbol: "checkmark.circle"),
                ], size: .words(pitch: 82), selection: $page)
                Spacer(minLength: 0)
                round("Add Links…", "plus") { WindowPresenter.showAddLinks() }
                round("Open Nidestream", "macwindow") { WindowPresenter.showMain() }
                PanelMenu()
            }
            .padding(12)
            BrowserNotice()
            ZStack {
                downloads.mercuryPage(isShown: page == .downloads)
                finished.mercuryPage(isShown: page == .finished)
            }
            .frame(maxHeight: .infinity)
            if manager.items.contains(where: { $0.record.status != .completed }) {
                Mercury.separator.frame(height: 1)
                footer
            }
        }
        .frame(width: 360, height: 440)
        .foregroundStyle(Mercury.label)
        .background(alignment: .top) { PageGlow().frame(height: 130) }
        .background { Mercury.page }
        // An edge, or the panel can't be told from a dark window behind it.
        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Mercury.glassEdge).allowsHitTesting(false) }
        .tint(Mercury.accent)
    }

    private func round(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(GlassButtonStyle(isRound: true)).help(title)
    }

    /// What's going on, and the one button for all of it.
    private var footer: some View {
        let bulk = BulkAction.current
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(manager.statusLine).font(.system(size: 12, weight: .medium))
                let more = [manager.runningCount > 0 ? manager.overallProgress : nil, manager.failedLine].compactMap { $0 }
                if !more.isEmpty { Text(more.joined(separator: " · ")).font(.system(size: 11)).foregroundStyle(Mercury.caption) }
            }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            if bulk != .none { Button(bulk.title, action: bulk.run).buttonStyle(PillButtonStyle()).help(bulk.help) }
        }
        .padding(.horizontal, 14).frame(height: 46)
    }

    @ViewBuilder private var downloads: some View {
        let items = manager.unfinishedItems
        if items.isEmpty {
            empty("arrow.down.circle", "Nothing downloading")
        } else {
            PanelList(items: items) { item in
                UIState.shared.show(item)
                WindowPresenter.showMain()
            }
        }
    }

    @ViewBuilder private var finished: some View {
        let items = Array(manager.finishedItems.prefix(30))
        if items.isEmpty {
            empty("checkmark.circle", "Nothing finished yet")
        } else {
            TimelineView(.everyMinute) { now in   // “3 minutes ago” goes on counting
                PanelList(items: items, now: now.date) { NSWorkspace.shared.open($0.record.fileURL) }
            }
        }
    }

    private func empty(_ symbol: String, _ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 36, weight: .light)).accessibilityHidden(true)
            Text(text).font(.system(size: 13))
        }
        .foregroundStyle(Mercury.caption)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Downloads as rows. A list with thousands draws only what is in sight.
private struct PanelList: View {
    let items: [DownloadItem]
    var now = Date.distantPast
    let click: (DownloadItem) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    PanelRow(item: item, now: now) { click(item) }
                        .contextMenu { ItemMenu(ids: [item.id]) }
                        .transition(ItemRow.transition(index: index, reduceMotion: reduceMotion))
                }
            }
            .padding(.horizontal, 6).padding(.bottom, 6)
            .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: items.map(\.id))
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct PanelRow: View {
    let item: DownloadItem
    /// Changes every minute where rows say how long ago something was.
    let now: Date
    let click: () -> Void
    @State private var isHovered = false

    var body: some View {
        let next = item.nextStep
        ItemRow(symbol: item.tile.symbol, colour: item.tile.colour, title: item.record.fileName, detail: item.detailText, status: status, density: .compact,
                actionTitle: next.title, actionSymbol: next.symbol, action: next.action)
            .background { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isHovered ? Mercury.rowPressed : .clear) }
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .onTapGesture(perform: click).modifier(FirstClick())
            .accessibilityElement(children: .contain).accessibilityLabel(item.record.fileName)
            .accessibilityAction(.default, click)
            .help(item.record.lastError ?? item.record.fileName)
    }

    private var status: ItemStatus {
        switch item.record.status {
        case .queued: return .waiting
        case .connecting, .processing: return .working(nil)
        case .downloading: return .working(item.record.totalBytes < 0 && item.parts == nil ? nil : item.progress)
        case .paused: return .paused
        case .completed: return .done
        case .failed: return .failed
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
            Toggle("Limit Speed to \(Fmt.bytes(Int64(settings.prefs.speedLimitBytes)))/s", isOn: $settings.prefs.speedLimitEnabled)
            Button("Schedule…") { WindowPresenter.showScheduler() }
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
