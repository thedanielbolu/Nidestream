import AppKit
import NidestreamCore
import SwiftUI
import UniformTypeIdentifiers

/// The main window under Mercury's floating controls: the two download lists with categories and details beside
/// them, the queue, and the settings.
struct MainView: View {
    @Environment(\.openWindow) private var openWindow
    @State private var isDropTarget = false
    private var ui: UIState { .shared }
    private var manager: DownloadManager { .shared }

    var body: some View {
        ZStack {
            LibraryPages().mercuryPage(isShown: ui.page == .downloads || ui.page == .finished)
            QueuePage().mercuryPage(isShown: ui.page == .queue)
            SettingsPage().mercuryPage(isShown: ui.page == .settings)
        }
        .opacity(isDropTarget ? 0.4 : 1)
        .overlay { GlassMessage(text: "Release to add", symbol: "link", isShown: isDropTarget) }
        .animation(Mercury.Motion.hover, value: isDropTarget)
        .mercuryWindow(
            bar: BubbleBar(label: "Pages", items: [
                BubbleBarItem(id: .downloads, title: "Downloads", symbol: "arrow.down.circle.fill", badge: failed, badgeMeaning: "need attention"),
                BubbleBarItem(id: .finished, title: "Finished", symbol: "checkmark.circle.fill"),
                BubbleBarItem(id: .queue, title: "Queue", symbol: "list.bullet"),
                BubbleBarItem(id: .settings, title: "Settings", symbol: "gearshape.fill"),
            ], selection: Binding(get: { ui.page }, set: { ui.go(to: $0) })),
            actions: actions)
        .tint(Mercury.accent)
        .onDrop(of: LinkDrop.types, delegate: LinkDrop(isTargeted: $isDropTarget))
        .onAppear {
            let open = openWindow
            WindowPresenter.openMainWindowAction = { open(id: "main") }
        }
    }

    private var failed: Int { manager.items.filter { $0.record.status == .failed }.count }

    /// The glass buttons at the top right: adding links, with the page's one other action beside it.
    private var actions: GlassActions {
        var actions = GlassActions(title: "Add Links…", action: { WindowPresenter.showAddLinks() })
        switch ui.page {
        case .downloads:
            let bulk = BulkAction.current
            (actions.second, actions.secondShown, actions.secondAction) = (bulk.title + " All", bulk != .none, bulk.run)
            actions.secondHelp = bulk.help
        case .finished:
            let shown = ui.filtered(manager.finishedItems, sorted: false)
            (actions.second, actions.secondShown) = ("Clear", !shown.isEmpty)
            actions.secondAction = { Actions.remove(Set(shown.map(\.id))) }
            actions.secondHelp = "Take \(ui.isFiltering ? "the downloads shown" : "finished downloads") off this list"
        case .queue:
            let running = manager.queueRunning
            (actions.second, actions.secondShown) = (running ? "Stop" : "Start", running || !manager.queuedItems.isEmpty)
            actions.secondAction = { running ? manager.stopQueue() : manager.startQueue() }
            actions.secondHelp = running ? "Stop the queue" : "Start the queue"
        case .settings:
            actions.isShown = false
        }
        return actions
    }
}

/// Links dropped on the window. Files are left alone, so the window doesn't offer to add what it can't.
private struct LinkDrop: DropDelegate {
    static let types: [UTType] = [.url, .plainText]
    @Binding var isTargeted: Bool

    func validateDrop(info: DropInfo) -> Bool { !info.hasItemsConforming(to: [.fileURL]) && info.hasItemsConforming(to: Self.types) }
    func dropEntered(info: DropInfo) { isTargeted = true }
    func dropExited(info: DropInfo) { isTargeted = false }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        return Actions.handleDrop(info.itemProviders(for: Self.types))
    }
}

/// Pausing while anything is going, resuming when something is paused or failed, otherwise nothing.
@MainActor
enum BulkAction {
    case pause, resume, none

    static var current: BulkAction {
        let items = DownloadManager.shared.items
        if items.contains(where: { $0.record.status.isRunning || ($0.record.status == .queued && $0.record.startWhenPossible) }) { return .pause }
        if items.contains(where: { $0.record.status == .paused || $0.record.status == .failed }) { return .resume }
        return .none
    }

    var title: String { self == .resume ? "Resume" : "Pause" }
    var help: String { self == .resume ? "Resume every paused or failed download" : "Pause every download" }

    func run() {
        switch self {
        case .pause: DownloadManager.shared.pauseAll()
        case .resume: DownloadManager.shared.resumeAll()
        case .none: break
        }
    }
}

// MARK: - The two lists

/// Downloads and Finished in the middle column, with categories on the left when there is room, and the details of
/// what is picked on the right.
private struct LibraryPages: View {
    private static let side: CGFloat = 244, details: CGFloat = 384, gap: CGFloat = 9
    private var ui: UIState { .shared }

    var body: some View {
        GeometryReader { area in
            let side = area.size.width >= 1120 ? Self.side : 0
            // With room, titles stand in the middle of the window, over the bar; otherwise over their own list.
            let column = side > 0 ? PageColumn(leading: Self.gap, trailing: Self.gap, titleShift: (Self.details - side) / 2)
                : PageColumn(trailing: Self.gap)
            HStack(spacing: 0) {
                if side > 0 {
                    PlainPage(column: PageColumn(trailing: Self.gap)) { CategoryCard() }.frame(width: side)
                }
                ZStack {
                    DownloadsList(column: column).mercuryPage(isShown: ui.page == .downloads)
                    FinishedList(column: column).mercuryPage(isShown: ui.page == .finished)
                }
                PlainPage(column: PageColumn(leading: Self.gap)) { DetailsColumn() }.frame(width: Self.details)
            }
        }
    }
}

private struct DownloadsList: View {
    let column: PageColumn
    /// Once the search has been needed it stays, or it could vanish while someone types in it.
    @State private var keepsSearch = false
    private var ui: UIState { .shared }
    private var manager: DownloadManager { .shared }

    var body: some View {
        let all = manager.unfinishedItems
        let needsSearch = all.count > 5 || ui.isFiltering || ui.searchRequests > 0
        ScrollViewReader { scroller in
            HeaderPage(icon: NSApplication.shared.applicationIconImage, title: "Nidestream", status: manager.statusLine, column: column) {
                BrowserNotice()
                if all.isEmpty {
                    CardSection(footer: "Or start a download in your browser, or drop a link in this window.") {
                        ActionRow(title: "Add Links…") { WindowPresenter.showAddLinks() }
                    }
                } else {
                    SearchableList(page: .downloads, all: all, showsSearch: needsSearch || keepsSearch, scroller: scroller)
                }
            }
        }
        .onChange(of: needsSearch, initial: true) { _, needed in if needed { keepsSearch = true } }
    }
}

/// Shown while downloads can't come in from the browser.
struct BrowserNotice: View {
    private var bridge: BridgeStatus { .shared }

    var body: some View {
        if !bridge.listening {
            CardSection(footer: bridge.message) { NoteRow(text: "Browser integration is off.") }
        } else if !ExtensionStatus.shared.isConnected {
            CardSection(footer: "Downloads stay in the browser until the extension is added.") {
                ActionRow(title: "Connect Your Browsers…", symbol: "puzzlepiece.extension") { WindowPresenter.showBrowserSetup() }
            }
        }
    }
}

private struct FinishedList: View {
    let column: PageColumn
    private var manager: DownloadManager { .shared }

    var body: some View {
        let all = manager.finishedItems
        ScrollViewReader { scroller in
            PlainPage(title: "Finished", column: column) {
                if all.isEmpty {
                    CardSection { NoteRow(text: "Files you download show up here.") }
                } else {
                    TimelineView(.everyMinute) { now in   // “3 minutes ago” goes on counting
                        VStack(alignment: .leading, spacing: 26) {
                            SearchableList(page: .finished, all: all, showsSearch: true, scroller: scroller, now: now.date)
                        }
                    }
                }
            }
        }
    }
}

/// The search row over a card of downloads that can be picked with the mouse or the arrow keys.
private struct SearchableList: View {
    let page: AppPage
    let all: [DownloadItem]
    let showsSearch: Bool
    let scroller: ScrollViewProxy
    var now = Date.distantPast
    @Bindable private var ui = UIState.shared
    @FocusState private var searching: Bool
    @FocusState private var listFocused: Bool
    /// Where a range starts, and the row the arrow keys are on.
    @State private var anchor: UUID?
    @State private var cursor: UUID?

    var body: some View {
        let shown = ui.filtered(all, sorted: page == .finished)
        if showsSearch {
            CardSection { searchRow }
                .onChange(of: ui.searchRequests, initial: true) { _, requests in if requests > 0, ui.page == page { searching = true } }
        }
        if shown.isEmpty {
            elsewhere
        } else {
            DownloadCard(items: shown, selection: ui.selection, reach: (shown.firstIndex { $0.id == cursor } ?? -1) + 1, now: now) { pick($0, in: shown) }
                .focusable().focused($listFocused).focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { key in
                    move(by: key.key == .downArrow ? 1 : -1, extending: key.modifiers.contains(.shift), in: shown)
                    return .handled
                }
                .onKeyPress(.return) {
                    // The details of an unfinished one show already.
                    guard ui.selectedItems.contains(where: { $0.record.status == .completed }) else { return .ignored }
                    Actions.open(ui.selection)
                    return .handled
                }
                .onKeyPress(.escape) { ui.selection = []; return .handled }
                .onCommand(#selector(NSResponder.selectAll(_:))) { ui.selection = Set(shown.map(\.id)) }
                .onChange(of: shown.map(\.id)) { _, ids in
                    // What a search hides is no longer picked. One download whose details show stays when it finishes.
                    if ui.page == page, ui.isFiltering || ui.selection.count > 1 { ui.selection.formIntersection(ids) }
                }
        }
    }

    /// Nothing here: say so, and point to the other list when the search finds something there.
    private var elsewhere: some View {
        let other: AppPage = page == .finished ? .downloads : .finished
        let manager = DownloadManager.shared
        let found = ui.filtered(other == .finished ? manager.finishedItems : manager.unfinishedItems, sorted: false).count
        return CardSection {
            NoteRow(text: ui.search.isEmpty ? "Nothing in this category." : "Nothing here matches “\(ui.search)”.")
            if found > 0 {
                RowSeparator()
                ActionRow(title: "Show \(found) in \(other == .finished ? "Finished" : "Downloads")", symbol: "arrow.right.circle") { ui.go(to: other) }
            }
        }
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .medium)).foregroundStyle(Mercury.caption)
                .accessibilityHidden(true)
            TextField("Search", text: $ui.search, prompt: Text("Search"))
                .textFieldStyle(.plain).font(.system(size: 16)).focused($searching)
            Menu {
                Picker("Category", selection: $ui.category) {
                    Text("All Categories").tag(String?.none)
                    ForEach(SettingsStore.shared.prefs.categories) { Text($0.name).tag(Optional($0.id)) }
                }
                if page == .finished {
                    Picker("Sort By", selection: $ui.order) {
                        ForEach(FinishedOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease.circle" + (ui.category == nil ? "" : ".fill")).font(.system(size: 17))
                    .foregroundStyle(ui.category == nil ? AnyShapeStyle(Mercury.caption) : AnyShapeStyle(.tint))
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Category and order").accessibilityLabel("Category and order")
        }
        .pickerStyle(.inline)
        .padding(.horizontal, 16).frame(minHeight: Mercury.rowHeight)
    }

    /// A click picks one, ⌘ adds or takes away, shift picks everything between, and a double-click opens.
    private func pick(_ item: DownloadItem, in shown: [DownloadItem]) {
        listFocused = true
        let keys = NSEvent.modifierFlags
        cursor = item.id
        if keys.contains(.shift), let range = range(to: item.id, in: shown) {
            ui.selection = range
            return
        }
        anchor = item.id
        if keys.contains(.command) {
            ui.selection = ui.selection.intersection(shown.map(\.id)).symmetricDifference([item.id])
        } else {
            ui.selection = [item.id]
            if NSApp.currentEvent?.clickCount == 2, item.record.status == .completed { Actions.open([item.id]) }
        }
    }

    private func move(by step: Int, extending: Bool, in shown: [DownloadItem]) {
        let current = shown.firstIndex { $0.id == cursor && ui.selection.contains($0.id) } ?? shown.firstIndex { ui.selection.contains($0.id) }
        let next = current.map { $0 + step } ?? (step > 0 ? 0 : shown.count - 1)
        guard shown.indices.contains(next) else { return }
        let id = shown[next].id
        cursor = id
        if extending, let range = range(to: id, in: shown) {
            ui.selection = range
        } else {
            anchor = id
            ui.selection = [id]
        }
        // Once the row has been drawn, and clear of the title and the bar.
        DispatchQueue.main.async { scroller.scrollTo(id, anchor: .center) }
    }

    private func range(to id: UUID, in shown: [DownloadItem]) -> Set<UUID>? {
        guard let from = shown.firstIndex(where: { $0.id == anchor }), let to = shown.firstIndex(where: { $0.id == id }) else { return nil }
        return Set(shown[min(from, to)...max(from, to)].map(\.id))
    }
}

/// The kinds of file, with how many the page has of each.
private struct CategoryCard: View {
    private var ui: UIState { .shared }

    var body: some View {
        let items = ui.page == .finished ? DownloadManager.shared.finishedItems : DownloadManager.shared.unfinishedItems
        let counts = Dictionary(grouping: items, by: \.record.category).mapValues(\.count)
        CardSection(title: "Categories") {
            row("All", symbol: "tray.full", id: nil, count: items.count)
            ForEach(SettingsStore.shared.prefs.categories) { category in
                RowSeparator(leading: 52)
                row(category.name, symbol: category.symbol, id: category.id, count: counts[category.id] ?? 0)
            }
        }
    }

    private func row(_ title: String, symbol: String, id: String?, count: Int) -> some View {
        let isSelected = ui.category == id
        return Button { ui.category = id } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 24)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Mercury.caption))
                Text(title).font(.system(size: 16, weight: .medium)).lineLimit(1)
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Mercury.label))
                Spacer(minLength: 6)
                if count > 0 { Text(count.formatted()).font(.system(size: 15)).monospacedDigit().foregroundStyle(Mercury.caption) }
            }
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Downloads in a card

/// Downloads as rows. Long lists start with the first 100, so a page with thousands opens at once.
struct DownloadCard: View {
    let items: [DownloadItem]
    var selection = Set<UUID>()
    /// How many rows the keyboard needs drawn.
    var reach = 0
    var now = Date.distantPast
    let click: (DownloadItem) -> Void
    @State private var drawn = 100
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let limit = max(drawn, reach)
        let shown = Array(items.prefix(limit))
        CardSection {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                DownloadRow(item: item, isSelected: selection.contains(item.id), now: now) { click(item) }
                    .overlay(alignment: .bottom) { if index < shown.count - 1 || items.count > limit { RowSeparator(leading: 58) } }
                    .contextMenu { ItemMenu(ids: selection.contains(item.id) ? selection : [item.id]) }
                    .transition(ItemRow.transition(index: index, reduceMotion: reduceMotion))
                    .id(item.id)
            }
            if items.count > limit {
                ActionRow(title: "Show \(min(100, items.count - limit)) More", symbol: "ellipsis.circle") { drawn = limit + 100 }
            }
        }
        .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: shown.map(\.id))
        .onChange(of: reach) { drawn = max(drawn, reach) }
    }
}

struct DownloadRow: View {
    let item: DownloadItem
    var isSelected = false
    /// Changes every minute where rows say how long ago something was.
    var now = Date.distantPast
    let click: () -> Void

    var body: some View {
        let record = item.record
        let button = trailing
        ItemRow(icon: IconCache.icon(for: record.fileName), title: record.fileName, detail: item.detailText, status: status,
                actionTitle: button.title, actionSymbol: button.symbol, action: button.action)
            .background { isSelected ? Mercury.rowPressed : Color.clear }
            .contentShape(.rect)
            .onTapGesture(perform: click).modifier(FirstClick())
            .accessibilityElement(children: .contain).accessibilityLabel(record.fileName)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityAction(.default, click)
            .help(record.lastError ?? record.url.absoluteString)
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

    private var trailing: (title: String, symbol: String, action: () -> Void) {
        switch item.record.status {
        case .completed: return ("Show in Finder", "magnifyingglass.circle.fill", { Actions.reveal([item.id]) })
        case .paused: return ("Resume", "play.circle.fill", { DownloadManager.shared.resume([item]) })
        case .failed: return ("Try Again", "arrow.clockwise.circle.fill", { DownloadManager.shared.resume([item]) })
        default: return ("Pause", "pause.circle.fill", { DownloadManager.shared.pause([item]) })
        }
    }
}

extension DownloadItem {
    /// The second line of a row: how far it is, or what happened.
    var detailText: String {
        switch record.status {
        case .downloading:
            var parts = record.totalBytes > 0 || self.parts != nil ? ["\(Int((progress * 100).rounded(.down)))%"] : [Fmt.bytes(record.receivedBytes)]
            if speed >= 1 { parts.append(Fmt.speed(speed)) }
            if let eta { parts.append("\(Fmt.duration(eta)) left") }
            return parts.joined(separator: " · ")
        case .connecting: return preparingSpace ? "Reserving space on the drive…" : "Connecting…"
        case .processing: return record.kind == .hls ? "Merging video…" : "Saving…"
        case .queued: return record.startWhenPossible ? "Waiting…" : "In the queue"
        case .paused:
            return record.totalBytes > 0 ? "Paused · \(Fmt.bytes(record.receivedBytes)) of \(Fmt.bytes(record.totalBytes))" : "Paused"
        case .failed: return record.lastError ?? "The download stopped."
        case .completed:
            let when = record.dateCompleted.map { " · " + $0.formatted(.relative(presentation: .named)) } ?? ""
            return Fmt.bytes(record.totalBytes) + when
        }
    }
}

extension DownloadManager {
    /// What's going first, then what waits, then what needs the user.
    var unfinishedItems: [DownloadItem] {
        func order(_ status: DownloadStatus) -> Int {
            switch status {
            case .downloading, .connecting, .processing: return 0
            case .queued: return 1
            case .paused: return 2
            case .failed: return 3
            case .completed: return 4
            }
        }
        return items.filter { $0.record.status != .completed }.sorted {
            (order($0.record.status), $1.record.dateAdded) < (order($1.record.status), $0.record.dateAdded)
        }
    }

    var finishedItems: [DownloadItem] {
        items.filter { $0.record.status == .completed }
            .sorted { ($0.record.dateCompleted ?? .distantPast) > ($1.record.dateCompleted ?? .distantPast) }
    }

    /// “2 downloading · 10.5 MB/s”
    var statusLine: String {
        var parts: [String] = []
        let waiting = items.filter { $0.record.status == .queued }.count
        if runningCount > 0 { parts.append("\(runningCount) downloading") }
        if waiting > 0 { parts.append("\(waiting) waiting") }
        if totalSpeed >= 1 { parts.append(Fmt.speed(totalSpeed)) }
        if parts.isEmpty, !queueRunning { return "Nothing downloading" }
        let prefs = SettingsStore.shared.prefs
        if runningCount > 0, prefs.speedLimitEnabled { parts.append("limited to \(Fmt.bytes(Int64(prefs.speedLimitKBps) * 1024))/s") }
        if queueRunning { parts.append(parts.isEmpty ? "Queue running" : "queue running") }
        return parts.joined(separator: " · ")
    }

    /// “30% · 2.39 GB of 7.77 GB”, over everything unfinished whose size is known.
    var overallProgress: String? {
        let known = items.filter { $0.record.status != .completed && $0.record.totalBytes > 0 }
        let total = known.reduce(Int64(0)) { $0 + $1.record.totalBytes }
        let received = known.reduce(Int64(0)) { $0 + min($1.record.receivedBytes, $1.record.totalBytes) }
        return total > 0 ? "\(Int((Double(received) / Double(total) * 100).rounded(.down)))% · \(Fmt.bytes(received)) of \(Fmt.bytes(total))" : nil
    }
}

struct ItemMenu: View {
    let ids: Set<UUID>

    var body: some View {
        let items = Actions.items(ids)
        let finished = items.contains { $0.record.status == .completed }
        if !items.isEmpty {
            if finished {
                Button("Open") { Actions.open(ids) }
            }
            Button("Show in Finder") { Actions.reveal(ids) }
            Divider()
            if items.contains(where: { [.paused, .failed, .queued].contains($0.record.status) }) {
                Button("Resume") { Actions.resume(ids) }
            }
            if items.contains(where: { $0.record.status.isRunning || $0.record.status == .queued }) {
                Button("Pause") { Actions.pause(ids) }
            }
            if items.contains(where: { $0.record.status == .paused || $0.record.status == .failed }) {
                Button("Add to Queue") { Actions.addToQueue(ids) }
            }
            Button(finished ? "Download Again" : "Restart") { Actions.restart(ids) }
            Divider()
            Button("Copy Address") { Actions.copyAddresses(ids) }
            Divider()
            Button("Remove…", role: .destructive) { Actions.remove(ids) }
        }
    }
}

struct FileIcon: View {
    let fileName: String
    var size: CGFloat = 16

    var body: some View {
        Image(nsImage: IconCache.icon(for: fileName))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for fileName: String) -> NSImage {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if let cached = cache[ext] { return cached }
        let type = UTType(filenameExtension: ext) ?? .data
        let image = NSWorkspace.shared.icon(for: type)
        cache[ext] = image
        return image
    }
}
