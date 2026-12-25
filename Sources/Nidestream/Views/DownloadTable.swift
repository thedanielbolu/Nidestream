import AppKit
import CoreTransferable
import Mercury
import NidestreamCore
import SwiftUI

/// Downloads in columns that can be sorted, resized, moved and hidden (right-click the headings).
struct DownloadTable: View {
    let items: [DownloadItem]
    /// Smaller columns, and no dates, so that speed and time left stay in sight.
    let isNarrow: Bool
    @Bindable private var ui = UIState.shared
    // What the user changes is kept apart for each, as it includes the widths.
    @AppStorage("table.columns") private var columns = TableColumnCustomization<DownloadItem>()
    @AppStorage("table.columns.narrow") private var narrowColumns = TableColumnCustomization<DownloadItem>()

    var body: some View {
        Table(items, selection: $ui.selection, sortOrder: $ui.sortOrder, columnCustomization: isNarrow ? $narrowColumns : $columns) {
            TableColumn("Name", value: \.record.fileName, comparator: .localizedStandard) { NameCell(item: $0) }
                .width(min: 140, ideal: isNarrow ? 190 : 268).customizationID("name").disabledCustomizationBehavior(.visibility)
            TableColumn("Size", value: \.record.totalBytes) { QuietText(text: $0.sizeText) }
                .width(min: 56, ideal: isNarrow ? 62 : 76).customizationID("size")
            TableColumn("Status", value: \.statusRank) { StatusCell(item: $0) }
                .width(min: 96, ideal: isNarrow ? 120 : 180).customizationID("status")
            TableColumn("Speed", value: \.speed) { SpeedCell(item: $0) }
                .width(min: 56, ideal: isNarrow ? 66 : 78).customizationID("speed")
            TableColumn("Time Left", value: \.etaRank) { TimeLeftCell(item: $0) }
                .width(min: 56, ideal: isNarrow ? 62 : 76).customizationID("left")
            TableColumn("Date", value: \.date) { item in
                QuietText(text: item.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
            }
            .width(min: 80, ideal: 112).customizationID("date").defaultVisibility(isNarrow ? .hidden : .automatic)
            TableColumn("") { RowButton(item: $0) }
                .width(24).customizationID("button").disabledCustomizationBehavior(.all)
        }
        .modifier(LibraryTableStyle())
    }
}

/// The queue, in the order it will be downloaded. Drag rows to change it.
struct QueueTable: View {
    let items: [DownloadItem]
    let isNarrow: Bool
    @Bindable private var ui = UIState.shared
    private var manager: DownloadManager { .shared }

    var body: some View {
        let waiting = manager.queuedItems.map(\.id)
        Table(of: DownloadItem.self, selection: $ui.selection) {
            TableColumn("#") { item in
                if let place = waiting.firstIndex(of: item.id) {
                    QuietText(text: "\(place + 1)")
                } else {
                    Image(systemName: "arrow.down").accessibilityLabel("Downloading")
                }
            }
            .width(28)
            TableColumn("Name") { NameCell(item: $0) }.width(min: 140, ideal: isNarrow ? 170 : 340)
            TableColumn("Size") { QuietText(text: $0.sizeText) }.width(min: 56, ideal: isNarrow ? 62 : 80)
            TableColumn("Status") { StatusCell(item: $0) }.width(min: 96, ideal: isNarrow ? 110 : 180)
            TableColumn("Speed") { SpeedCell(item: $0) }.width(min: 56, ideal: isNarrow ? 62 : 78)
            TableColumn("Time Left") { TimeLeftCell(item: $0) }.width(min: 56, ideal: isNarrow ? 58 : 76)
            TableColumn("") { RowButton(item: $0) }.width(24)
        } rows: {
            ForEach(items) { item in
                TableRow(item).draggable(QueuedDownload(id: item.id))
            }
            .dropDestination(for: QueuedDownload.self) { index, dropped in
                // Places are counted in the whole queue: rows may be running, or hidden by a search.
                let below = items.dropFirst(index).lazy.compactMap { waiting.firstIndex(of: $0.id) }.first
                let above = items.prefix(index).last { waiting.contains($0.id) }.flatMap { waiting.firstIndex(of: $0.id) }
                move(dropped.map(\.id), to: below ?? above.map { $0 + 1 } ?? 0)
            }
        }
        .modifier(LibraryTableStyle(queue: waiting))
    }

    private func move(_ ids: [UUID], to place: Int) {
        let queue = manager.queuedItems
        let source = IndexSet(queue.indices.filter { ids.contains(queue[$0].id) })
        guard !source.isEmpty else { return }
        manager.moveQueue(from: source, to: min(max(place, 0), queue.count))
    }
}

/// What is dragged to reorder the queue. Not text or a link, which the window would offer to download.
private struct QueuedDownload: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .json) }
}

/// What both tables share: how they look, the menu, and the keyboard.
private struct LibraryTableStyle: ViewModifier {
    /// The ids in the queue, in order, where rows can be moved.
    var queue: [UUID] = []
    private var ui: UIState { .shared }

    func body(content: Content) -> some View {
        content
            .tableStyle(.inset)
            .alternatingRowBackgrounds(.disabled)
            .scrollContentBackground(.hidden)
            .font(.system(size: 13))
            // What every row turns out to be. A table guesses at those it hasn't shown yet, and would guess 24.
            .environment(\.defaultMinListRowHeight, 44)
            .overlay { TableTuner(revealed: ui.revealed) }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if ids.count == 1, let id = ids.first, let place = queue.firstIndex(of: id) {
                    Button("Move Up") { move(id) { $0 - 1 } }.disabled(place == 0)
                    Button("Move Down") { move(id) { $0 + 1 } }.disabled(place == queue.count - 1)
                    Button("Move to Top") { move(id) { _ in 0 } }.disabled(place == 0)
                    Button("Remove from Queue") { Actions.pause(ids) }
                    Divider()
                }
                ItemMenu(ids: ids)
            } primaryAction: { ids in
                Actions.open(ids)
            }
            .onDeleteCommand { Actions.remove(ui.selection) }
            .onKeyPress(.return) {
                guard !ui.selection.isEmpty else { return .ignored }
                Actions.open(ui.selection)
                return .handled
            }
            .onKeyPress(.escape) {
                guard !ui.selection.isEmpty else { return .ignored }
                ui.selection = []
                return .handled
            }
    }

    /// The queue may have got shorter since the menu opened, so places are looked up now.
    private func move(_ id: UUID, to place: (Int) -> Int) {
        let queue = DownloadManager.shared.queuedItems
        guard let from = queue.firstIndex(where: { $0.id == id }) else { return }
        let to = min(max(place(from), 0), queue.count - 1)
        if to != from { DownloadManager.shared.moveQueue(from: [from], to: to > from ? to + 1 : to) }
    }
}

/// What SwiftUI doesn't offer for a table. The last row can be scrolled clear of the bar at the foot of the window. Column
/// widths are remembered, perhaps from a wider window: then they are made to fit once, or the last columns would be out of
/// sight. Back from the settings, or with other columns for another width, the list is where it was.
private struct TableTuner: NSViewRepresentable {
    let revealed: UUID?

    final class Probe: NSView {
        private weak var table: NSTableView?
        private var isNarrow = false
        private var clip: NSClipView? { table?.enclosingScrollView?.contentView }

        override func viewDidMoveToWindow() {
            DispatchQueue.main.async { [weak self] in self?.tune() }
        }

        /// The table takes no clicks in the room kept free for the bar, though rows pass under it. They are handed on from here.
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let superview, let table, let clip else { return nil }
            let place = superview.convert(point, to: clip)
            guard clip.bounds.contains(place), place.y > clip.bounds.maxY - Theme.foot else { return nil }
            if let scroller = table.enclosingScrollView?.verticalScroller, !scroller.isHidden, scroller.bounds.contains(superview.convert(point, to: scroller)) { return nil }
            return table.hitTest(place) ?? table   // below the last row
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            let ui = UIState.shared
            guard window == nil, ui.page == .settings || ui.isNarrow != isNarrow, let table, let clip else { return }
            let row = table.row(at: NSPoint(x: 1, y: max(clip.bounds.minY, 0)))
            if row >= 0 { ui.place = (ui.list, row, clip.bounds.minY - table.rect(ofRow: row).minY) }
        }

        private func tune() {
            // The nearest one: while pages slide there can be two.
            guard window != nil, let table = sequence(first: self as NSView, next: \.superview).lazy.compactMap(Self.table(in:)).first,
                  let scroll = table.enclosingScrollView else { return }
            self.table = table
            scroll.automaticallyAdjustsContentInsets = false
            scroll.contentInsets.bottom = Theme.foot
            if table.frame.width > scroll.contentSize.width + 1 { table.sizeToFit() }
            let ui = UIState.shared
            isNarrow = ui.isNarrow
            if let place = ui.place, place.list == ui.list, ui.revealed == nil, place.row < table.numberOfRows {
                table.layoutSubtreeIfNeeded()
                let clip = scroll.contentView, y = table.rect(ofRow: place.row).minY + place.offset
                clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: NSPoint(x: clip.bounds.minX, y: y), size: clip.bounds.size)).origin)
                scroll.reflectScrolledClipView(clip)
            }
            ui.place = nil
            reveal()
        }

        /// Scrolls to the row that is asked for, if it is out of sight or under the bar.
        func reveal() {
            let ui = UIState.shared
            guard let table, let id = ui.revealed, let row = ui.visibleItems.firstIndex(where: { $0.id == id }), row < table.numberOfRows else { return }
            table.layoutSubtreeIfNeeded()
            table.scrollRowToVisible(row)
            ui.revealed = nil
        }

        private static func table(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            for child in view.subviews { if let table = table(in: child) { return table } }
            return nil
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ view: Probe, context: Context) {
        if revealed != nil { DispatchQueue.main.async { view.reveal() } }   // once the table has the row
    }
}

// MARK: - Cells
// `.secondary` rather than Mercury's grey: it turns light by itself on a picked row.

private struct QuietText: View {
    let text: String

    var body: some View { Text(text).monospacedDigit().foregroundStyle(.secondary).lineLimit(1) }
}

/// Cells of their own, so that a new speed draws one cell and not the table.
private struct SpeedCell: View {
    let item: DownloadItem

    var body: some View { Text(Fmt.speed(item.speed)).monospacedDigit().lineLimit(1) }
}

private struct TimeLeftCell: View {
    let item: DownloadItem

    var body: some View { QuietText(text: item.eta.map(Fmt.duration) ?? "") }
}

private struct NameCell: View {
    let item: DownloadItem

    var body: some View {
        let tile = item.tile
        HStack(spacing: 11) {
            IconTile(symbol: tile.symbol, colour: tile.colour, size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.record.fileName).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(item.record.url.host ?? "").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(.vertical, 3)
        .help(item.record.url.absoluteString)
    }
}

/// A bar while there is something to wait for, and a word otherwise.
struct StatusCell: View {
    let item: DownloadItem
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        let record = item.record
        // On the solid colour of a picked row, everything is white.
        let isPicked = prominence == .increased
        let danger = isPicked ? Color.white : Mercury.danger
        HStack(spacing: 8) {
            switch record.status {
            case .downloading where record.totalBytes > 0 || item.parts != nil:
                bar(isPicked ? .white : Mercury.accent)
                Text(percent).monospacedDigit().frame(width: 36, alignment: .trailing)
            case .downloading, .connecting, .processing:
                ProgressView().controlSize(.mini)
                Text(record.status == .downloading ? "\(Fmt.bytes(item.receivedBytes)) so far" : item.statusText).monospacedDigit()
            case .paused:
                if item.progress > 0 { bar(isPicked ? .white.opacity(0.7) : Mercury.caption) }
                Text(item.progress > 0 ? "Paused \(percent)" : "Paused").monospacedDigit().foregroundStyle(.secondary).layoutPriority(1)
            case .queued:
                Text(item.statusText).foregroundStyle(.secondary)
            case .completed:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(isPicked ? .white : .green).accessibilityHidden(true)
                Text("Finished").foregroundStyle(.secondary)
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(danger).accessibilityHidden(true)
                Text(item.progress > 0 ? "Failed at \(percent)" : "Failed").monospacedDigit().foregroundStyle(danger)
            }
            if !hasBar { Spacer(minLength: 0) }
        }
        .lineLimit(1)
        .help(record.lastError ?? item.detailText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.statusText, hasBar ? percent : ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func bar(_ colour: Color) -> some View { ProgressLine(value: item.progress, colour: colour).frame(minWidth: 24) }

    private var percent: String { "\(Int((item.progress * 100).rounded(.down)))%" }

    private var hasBar: Bool {
        switch item.record.status {
        case .downloading: return item.record.totalBytes > 0 || item.parts != nil
        case .paused: return item.progress > 0
        default: return false
        }
    }
}

/// The one thing to do with a row: pause, resume, try again, or show the file.
private struct RowButton: View {
    let item: DownloadItem

    var body: some View {
        let next = item.nextStep
        Button(action: next.action) { Image(systemName: next.symbol) }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
            .help(next.title).accessibilityLabel("\(next.title) \(item.record.fileName)")
    }
}

extension DownloadItem {
    /// When it finished, or when it was added.
    var date: Date { record.dateCompleted ?? record.dateAdded }

    var nextStep: (title: String, symbol: String, action: () -> Void) {
        switch record.status {
        case .completed: return ("Show in Finder", "magnifyingglass.circle.fill", { Actions.reveal([self.id]) })
        case .paused: return ("Resume", "play.circle.fill", { DownloadManager.shared.resume([self]) })
        case .failed: return ("Try Again", "arrow.clockwise.circle.fill", { DownloadManager.shared.resume([self]) })
        case .queued where !record.startWhenPossible: return ("Download Now", "play.circle.fill", { DownloadManager.shared.resume([self]) })
        default: return ("Pause", "pause.circle.fill", { DownloadManager.shared.pause([self]) })
        }
    }

    /// How far it is, or what happened, in one line.
    var detailText: String {
        switch record.status {
        case .downloading:
            var parts = record.totalBytes > 0 || self.parts != nil ? ["\(Int((progress * 100).rounded(.down)))%"] : [Fmt.bytes(receivedBytes)]
            if speed >= 1 { parts.append(Fmt.speed(speed)) }
            if let eta { parts.append("\(Fmt.duration(eta)) left") }
            return parts.joined(separator: " · ")
        case .connecting: return preparingSpace ? "Reserving space on the drive…" : "Connecting…"
        case .processing: return record.kind == .hls ? "Merging video…" : "Saving…"
        case .queued: return record.startWhenPossible ? "Waiting…" : "In the queue"
        case .paused:
            return record.totalBytes > 0 ? "Paused · \(Fmt.bytes(receivedBytes)) of \(Fmt.bytes(record.totalBytes))" : "Paused"
        case .failed: return record.lastError ?? "The download stopped."
        case .completed:
            let when = record.dateCompleted.map { " · " + $0.formatted(.relative(presentation: .named)) } ?? ""
            return Fmt.bytes(record.totalBytes) + when
        }
    }
}

extension DownloadManager {
    /// What's going first, then what waits in the order it will start, then what needs the user.
    var unfinishedItems: [DownloadItem] {
        let newestFirst = items.sorted { $0.record.dateAdded > $1.record.dateAdded }
        return newestFirst.filter { $0.record.status.isRunning } + queuedItems
            + newestFirst.filter { $0.record.status == .paused } + newestFirst.filter { $0.record.status == .failed }
    }

    var finishedItems: [DownloadItem] {
        items.filter { $0.record.status == .completed }
            .sorted { ($0.record.dateCompleted ?? .distantPast) > ($1.record.dateCompleted ?? .distantPast) }
    }

    /// How many downloads of each kind a page has.
    func counts(on page: AppPage) -> [String: Int] {
        var counts: [String: Int] = [:]
        for item in items where page.contains(item) { counts[item.record.category, default: 0] += 1 }
        return counts
    }

    /// “2 downloading · 10.5 MB/s”. What only waits is said when nothing else is going on.
    var statusLine: String {
        let prefs = SettingsStore.shared.prefs
        var parts: [String] = []
        if runningCount > 0 {
            parts.append("\(runningCount) downloading")
            if totalSpeed >= 1 { parts.append(Fmt.speed(totalSpeed)) }
            if prefs.speedLimitEnabled { parts.append("limited to \(Fmt.bytes(Int64(prefs.speedLimitBytes)))/s") }
        } else {
            let waiting = items.filter { $0.record.status == .queued }.count
            parts.append(waiting > 0 ? "\(waiting) waiting" : "Nothing downloading")
        }
        if queueRunning { parts.append("queue running") }
        return parts.joined(separator: " · ")
    }

    /// “26% of 10.71 GB”, over everything unfinished whose size is known.
    var overallProgress: String? {
        let known = items.filter { $0.record.status != .completed && $0.record.totalBytes > 0 }
        let total = known.reduce(Int64(0)) { $0 + $1.record.totalBytes }
        let received = known.reduce(Int64(0)) { $0 + min($1.receivedBytes, $1.record.totalBytes) }
        return total > 0 ? "\(Int((Double(received) / Double(total) * 100).rounded(.down)))% of \(Fmt.bytes(total))" : nil
    }

    var failedLine: String? {
        let failed = items.filter { $0.record.status == .failed }.count
        return failed > 0 ? "\(failed) failed" : nil
    }
}

struct ItemMenu: View {
    let ids: Set<UUID>

    var body: some View {
        let items = Actions.items(ids)
        let finished = items.contains { $0.record.status == .completed }
        if items.isEmpty {
            Button("New Download…") { WindowPresenter.showAdd() }
            Button("Add Links…") { WindowPresenter.showAddLinks() }
        } else {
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
            if items.count == 1 { Button("Details") { Actions.showDetails(ids) } }
            Divider()
            Button("Remove…", role: .destructive) { Actions.remove(ids) }
        }
    }
}

/// The tile for the kind of file a name belongs to.
struct KindTile: View {
    let fileName: String

    var body: some View {
        let categories = SettingsStore.shared.prefs.categories
        let id = FileCategory.detect(fileName: fileName, in: categories)
        IconTile(symbol: categories.first { $0.id == id }?.symbol ?? "doc", colour: FileCategory.colour(of: id), size: 18)
    }
}
