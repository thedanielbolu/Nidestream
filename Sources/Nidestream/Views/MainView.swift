import AppKit
import Mercury
import NidestreamCore
import SwiftUI
import UniformTypeIdentifiers

/// The main window: the downloads in a table under the title of their page, or the settings, with the bubble bar floating at
/// the foot of it.
struct MainView: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTarget = false
    @Bindable private var ui = UIState.shared

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                let isCompact = area.size.height < 480
                // The pages slide: glass can't be faded.
                ZStack {
                    if ui.page == .settings {
                        SettingsPage().transition(SlideIn(width: area.size.width, isMoving: !reduceMotion) { true })
                    } else {
                        Library(isCompact: isCompact).transition(SlideIn(width: area.size.width, isMoving: !reduceMotion) { false })
                    }
                }
                .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: ui.page == .settings)
                .frame(width: area.size.width, height: area.size.height)
                .background(alignment: .top) { PageGlow().frame(height: isCompact ? 150 : 240).ignoresSafeArea() }
            }
            .background { Mercury.page.ignoresSafeArea() }
            .overlay { Mercury.page.opacity(isDropTarget ? 0.6 : 0).ignoresSafeArea().allowsHitTesting(false) }
            .overlay { GlassMessage(text: "Release to add", symbol: "link", isShown: isDropTarget) }
            .animation(Mercury.Motion.hover, value: isDropTarget)
            .overlay(alignment: .bottom) { MainBar() }
            .toolbar { MainToolbar() }
            .modifier(QuietToolbar())
            .sheet(item: $ui.details) { details in DetailsSheet(id: details.id) { ui.details = nil } }
        }
        .navigationTitle("Nidestream")
        .background { WindowPreparer() }
        .windowEdge()
        .tint(Mercury.accent)
        .onDrop(of: LinkDrop.types, delegate: LinkDrop(isTargeted: $isDropTarget))
        .onAppear {
            let open = openWindow
            WindowPresenter.openMainWindowAction = { open(id: "main") }
        }
    }
}

/// One page giving way to the next, from the side it lies on. Which side that is is asked when it moves.
struct SlideIn: Transition {
    let width: CGFloat
    let isMoving: Bool
    /// Whether the page that moves lies to the right.
    let isRight: () -> Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.offset(x: phase.isIdentity ? 0 : isMoving ? (isRight() ? width : -width) : 0)
            .allowsHitTesting(phase.isIdentity)
    }
}

/// The bubble bar at the foot of the window. When rows are picked, a drop with what can be done with them splits off it.
private struct MainBar: View {
    private static let gap: CGFloat = 10
    /// When the drop comes out under the pointer it takes no clicks until a double-click on the row there is over, or the
    /// second one would land on one of its buttons.
    @State private var isDropReady = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var ui: UIState { .shared }

    var body: some View {
        let size = Theme.floatingBar, width = size.width(items: AppPage.allCases.count)
        let failed = DownloadManager.shared.items.filter { $0.record.status == .failed }.count
        let hasDrop = ui.page != .settings && !ui.selection.isEmpty
        let out = (width + SelectionDrop.width) / 2 + Self.gap
        let dropWidth = hasDrop ? SelectionDrop.width : 80, dropPlace = hasDrop ? out : width / 2 - 50
        ZStack {
            // The glass of the drop waits inside that of the bar, where it can't be seen. On its way out the two hang together.
            GlassGroup(reach: 9) {
                ZStack {
                    GlassPane(shape: Capsule()).frame(width: width, height: size.height)
                    GlassPane(shape: Capsule()).frame(width: dropWidth, height: 46).offset(x: dropPlace).opacity(hasDrop || Mercury.isLiquid ? 1 : 0)
                }
            }
            .allowsHitTesting(false)
            SelectionDrop().offset(x: out)
                .mask { Capsule().frame(width: dropWidth, height: 46).offset(x: dropPlace) }   // nothing shows before the glass is there
                .opacity(hasDrop ? 1 : 0).disabled(!hasDrop).allowsHitTesting(hasDrop && isDropReady).accessibilityHidden(!hasDrop)
            BubbleBar(label: "Pages", items: AppPage.allCases.map { BubbleBarItem(id: $0, title: $0.title, symbol: $0.symbol, badge: $0 == .downloads ? failed : 0, badgeMeaning: "need attention") },
                      size: size, hasGlass: false, selection: Binding(get: { ui.page }, set: { ui.go(to: $0) }))
        }
        .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: hasDrop)
        .task(id: hasDrop) {
            isDropReady = false
            guard hasDrop else { return }
            if Self.isPointer(over: out) { try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval)) }
            if !Task.isCancelled { isDropReady = true }
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) { FootGlow() }
    }
}

extension MainBar {
    /// Whether the mouse was last used where the drop comes out, so far from the middle of the window.
    private static func isPointer(over out: CGFloat) -> Bool {
        guard let event = NSApp.currentEvent, let window = event.window,
              [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .mouseMoved].contains(event.type) else { return false }
        return abs(event.locationInWindow.x - window.frame.width / 2 - out) <= SelectionDrop.width / 2 && event.locationInWindow.y < Theme.foot
    }
}

/// What can be done with the rows that are picked.
private struct SelectionDrop: View {
    static let width: CGFloat = 176
    private var ui: UIState { .shared }

    var body: some View {
        let picked = ui.selectedItems
        HStack(spacing: 2) {
            button("Resume", "play.fill", "Resume what is selected (⌘R)") { DownloadManager.shared.resume(picked) }
                .disabled(!picked.contains { [.paused, .failed, .queued].contains($0.record.status) })
            button("Pause", "pause.fill", "Pause what is selected (⌘.)") { DownloadManager.shared.pause(picked) }
                .disabled(!picked.contains { $0.record.status.isRunning || $0.record.status == .queued })
            button("Details", "info.circle", "Details of the selected download (⌘I)") { Actions.showDetails(ui.selection) }
                .disabled(picked.count != 1)
            button("Remove", "trash", "Remove what is selected (⌘⌫)") { Actions.remove(ui.selection) }
        }
        .frame(width: Self.width, height: 46)
        .contentShape(.capsule).onTapGesture {}   // a click beside a button isn't one on the row under the glass
    }

    private func button(_ title: String, _ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        DropButton(title: title, symbol: symbol, action: action).help(help)
    }

    private struct DropButton: View {
        let title: String
        let symbol: String
        let action: () -> Void
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(action: action) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(isEnabled ? Mercury.label : Mercury.label.opacity(0.3))
                    .frame(width: 38, height: 38)
                    .background { Circle().fill(isHovered && isEnabled ? Mercury.rowPressed : .clear) }
                    .contentShape(.circle)
            }
            .buttonStyle(.plain).onHover { isHovered = $0 }.accessibilityLabel(title)
        }
    }
}

/// The page runs all the way up, with no bar behind the buttons. The large title on the page is the only one.
private struct QuietToolbar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbarBackgroundVisibility(.hidden, for: .windowToolbar).toolbar(removing: .title)
        } else {
            content.toolbarBackground(.hidden, for: .windowToolbar)
        }
    }
}

private struct WindowPreparer: NSViewRepresentable {
    final class Probe: NSView {
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            window.backgroundColor = NSColor(Mercury.page)
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified   // without a title it would shrink
            TableFirstClick.start()
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didResizeNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                    MainActor.assumeIsolated { Self.update(window) }
                })
            }
            // In full screen macOS fills the strip behind the toolbar with the colour of the window, over the light on the page.
            for (name, color) in [(NSWindow.willEnterFullScreenNotification, NSColor.clear), (NSWindow.didExitFullScreenNotification, NSColor(Mercury.page))] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                    MainActor.assumeIsolated { window?.backgroundColor = color }
                })
            }
            // The next time it opens, it opens on the downloads.
            observers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { UIState.shared.go(to: UIState.shared.list) }
            })
            Self.update(window)
        }

        private static func update(_ window: NSWindow?) {
            guard let window else { return }
            let ui = UIState.shared
            let isNarrow = window.frame.width < 1000
            if ui.mainWindowIsKey != window.isKeyWindow { ui.mainWindowIsKey = window.isKeyWindow }
            if ui.isNarrow != isNarrow { ui.isNarrow = isNarrow }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

/// A click that brings the window forward picks the row under it too, as in Finder. On its own a table only takes clicks
/// once its window is in front.
@MainActor
private enum TableFirstClick {
    private static var monitor: Any?

    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            MainActor.assumeIsolated { pickRow(under: event) }
            return event
        }
    }

    private static func pickRow(under event: NSEvent) {
        guard let window = event.window, !window.isKeyWindow, window.identifier?.rawValue.hasPrefix("main") == true,
              window.attachedSheet == nil, NSApp.modalWindow == nil, event.modifierFlags.isDisjoint(with: [.command, .shift, .control]),
              let hit = window.contentView?.superview?.hitTest(event.locationInWindow),
              let table = sequence(first: hit, next: \.superview).first(where: { $0 is NSTableView }) as? NSTableView else { return }
        let row = table.row(at: table.convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return }
        // After the click has done what it does by itself.
        DispatchQueue.main.async {
            guard row < table.numberOfRows, !table.selectedRowIndexes.contains(row) else { return }
            window.makeFirstResponder(table)
            table.selectRowIndexes([row], byExtendingSelection: false)
        }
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

/// A thin bar that fills from the left.
struct ProgressLine: View {
    let value: Double
    var colour = Mercury.accent

    var body: some View {
        Capsule().fill(Mercury.control)
            .overlay(alignment: .leading) {
                GeometryReader { area in
                    Capsule().fill(colour).frame(width: max(value > 0 ? 4 : 0, area.size.width * min(max(value, 0), 1)))
                }
            }
            .clipShape(.capsule)
            .frame(height: 4)
            .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

// MARK: - Toolbar

private struct MainToolbar: ToolbarContent {
    private var ui: UIState { .shared }

    var body: some ToolbarContent {
        // Always something in the middle, or the search field drifts over to the left.
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .principal) { middle }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) { middle }
        }
    }

    @ViewBuilder private var middle: some View {
        if ui.page == .settings {
            Text("Settings").font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
        } else {
            Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
        }
    }

}

// MARK: - Downloads

/// The downloads of a page.
private struct Library: View {
    let isCompact: Bool
    @Bindable private var ui = UIState.shared
    private var manager: DownloadManager { .shared }

    var body: some View {
        let shown = ui.visibleItems
        VStack(spacing: 0) {
            PageHeader(page: ui.list, isCompact: isCompact)
            BrowserNotice(offersToConnect: !manager.items.isEmpty)   // the start cards do it by themselves
            Group {
                if !shown.isEmpty {
                    if ui.list == .queue {
                        QueueTable(items: shown, isNarrow: ui.isNarrow).id(ui.isNarrow)
                    } else {
                        DownloadTable(items: shown, isNarrow: ui.isNarrow).id(ui.isNarrow)
                    }
                } else if manager.items.isEmpty {
                    StartCards()
                } else {
                    EmptyLibrary()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $ui.search, isPresented: $ui.isSearching, placement: .toolbar, prompt: "Search")
        .onChange(of: shown.map(\.id)) { _, ids in
            // Nobody can see what is picked outside the list.
            ui.selection.formIntersection(ids)
        }
    }
}

/// The large title of a page, a line about it, what can be done with all of it, and the kinds of file to narrow it to.
private struct PageHeader: View {
    let page: AppPage
    let isCompact: Bool
    @Namespace private var glass
    /// As it was last measured, so that the line doesn't wait for it every time the page comes back.
    private static var lastFree: Int64?
    @State private var free = PageHeader.lastFree
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var manager: DownloadManager { .shared }
    private var ui: UIState { .shared }

    var body: some View {
        Group {
            if isCompact {
                HStack(spacing: 12) {
                    words
                    Spacer(minLength: 8)
                    buttons
                }
                .padding(.bottom, 10)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    words
                    buttons
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2).padding(.bottom, 16)
            }
        }
        .padding(.horizontal, 22)
        .task(id: folder) {
            while !Task.isCancelled {
                free = await Self.freeSpace(in: folder)
                Self.lastFree = free
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(page.title).font(.system(size: isCompact ? 22 : 30, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Text(line).font(.system(size: 13)).monospacedDigit().foregroundStyle(.white.opacity(0.78)).lineLimit(1).minimumScaleFactor(0.85)
        }
    }

    private var line: String {
        var parts: [String] = []
        if page == .downloads, ui.category == nil {
            parts = [manager.statusLine] + [manager.runningCount > 0 ? manager.overallProgress : nil].compactMap { $0 }
        } else {
            let items = manager.items.filter { page.contains($0) && (ui.category == nil || $0.record.category == ui.category) }
            let size = items.reduce(Int64(0)) { $0 + max(0, $1.record.totalBytes) }
            if !items.isEmpty { parts = ["\(items.count) download\(items.count == 1 ? "" : "s")"] + (size > 0 ? [Fmt.bytes(size)] : []) }
        }
        if page == .queue {
            let schedule = SettingsStore.shared.prefs.schedule
            if manager.queueRunning { parts.append("running") }
            if schedule.startEnabled, !manager.queueRunning { parts.append("starts at \(schedule.startText)") }
            if parts.isEmpty { parts.append("Downloads that wait their turn") }
        } else if let free {
            parts.append("\(Fmt.bytes(free)) free")
        }
        return parts.joined(separator: " · ")
    }

    /// Where the files of the page go.
    private var folder: String { ui.category.map { manager.folder(for: $0).path } ?? SettingsStore.shared.prefs.downloadFolder }

    /// The glass ones flow into each other as the page changes.
    private var buttons: some View {
        let bulk = BulkAction.current
        return HStack(spacing: 10) {
            mainButton.buttonStyle(PillButtonStyle(isMain: true, isLarge: true))
            GlassGroup {
                HStack(spacing: 10) {
                    if page == .downloads {
                        // In words: the toolbar has the same symbols for what is picked.
                        if bulk != .none {
                            Button(bulk.title, action: bulk.run).buttonStyle(GlassButtonStyle(size: 34)).help(bulk.help).glassPiece("bulk", in: glass)
                        }
                        MoreWaysMenu().glassPiece("more", in: glass)
                    } else {
                        round("Add Links…", "link") { WindowPresenter.showAddLinks() }.glassPiece("links", in: glass)
                    }
                    if page == .queue {
                        round("Schedule…", "calendar") { WindowPresenter.showScheduler() }.glassPiece("schedule", in: glass)
                    }
                    if page == .finished {
                        round("Clear this list…", "trash") { Actions.remove(Set(ui.visibleItems.map(\.id))) }
                            .disabled(ui.visibleItems.isEmpty).glassPiece("clear", in: glass)
                    }
                }
            }
            .animation(Mercury.Motion.settle(reduceMotion: reduceMotion), value: page)
            .animation(Mercury.Motion.settle(reduceMotion: reduceMotion), value: bulk)
            CategoryFilter(page: page, showsNames: !ui.isNarrow && !isCompact)
        }
    }

    @ViewBuilder private var mainButton: some View {
        switch page {
        case .downloads, .settings:
            Button { WindowPresenter.showAddLinks() } label: { Label("Add Links", systemImage: "link") }.help("Paste one or more links (⌘L)")
        case .finished:
            Button { NSWorkspace.shared.open(URL(fileURLWithPath: folder)) } label: { Label("Open Folder", systemImage: "folder.fill") }
                .help(folder.abbreviatingHome)
        case .queue:
            let running = manager.queueRunning
            Button { running ? manager.stopQueue() : manager.startQueue() } label: {
                Label(running ? "Stop Queue" : "Start Queue", systemImage: running ? "stop.fill" : "play.fill")
            }
            .disabled(!running && manager.queuedItems.isEmpty)
            .help(running ? "Stop the queue" : "Download everything in the queue, in order")
        }
    }

    private func round(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(GlassButtonStyle(isRound: true, size: 34)).help(title)
    }

    private nonisolated static func freeSpace(in folder: String) async -> Int64? {
        let values = try? URL(fileURLWithPath: folder).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // Only drives formatted for the Mac say how much could be freed up.
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }
}

/// One drop of glass that says which kind of file is shown. It flows out into all of them when it is clicked, and draws
/// together again around the one that is picked.
private struct CategoryFilter: View {
    let page: AppPage
    let showsNames: Bool
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var ui: UIState { .shared }

    var body: some View {
        let categories = SettingsStore.shared.prefs.categories
        let counts = DownloadManager.shared.counts(on: page)
        // The glass itself is never swapped for another: it is one piece that changes its size.
        HStack(spacing: 2) {
            if isOpen {
                choice(nil, name: "All", symbol: "square.grid.2x2", colour: Hue.gray, count: counts.values.reduce(0, +))
                ForEach(categories) { choice($0.id, name: $0.name, symbol: $0.symbol, colour: FileCategory.colour(of: $0.id), count: counts[$0.id] ?? 0) }
            } else {
                Button { isOpen = true } label: {
                    HStack(spacing: 7) {
                        let category = ui.fileCategory
                        IconTile(symbol: category?.symbol ?? "square.grid.2x2", colour: category.map { FileCategory.colour(of: $0.id) } ?? Hue.gray, size: 20)
                        Text(category?.name ?? "All Types").font(.system(size: 12.5, weight: .medium))
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 5).padding(.trailing, 9).frame(height: 28).contentShape(.capsule)
                }
                .help("Show one kind of file")
                .accessibilityLabel("Kind of file").accessibilityValue(ui.fileCategory?.name ?? "All types")
                .transition(Self.swap)
            }
        }
        .buttonStyle(.plain).fixedSize()
        .padding(3)
        .clipShape(.capsule)
        .background { GlassPane(shape: Capsule()) }
        .animation(Mercury.Motion.structure(reduceMotion: reduceMotion), value: isOpen)
        .onExitCommand { isOpen = false }
        .onChange(of: page) { isOpen = false }
    }

    private func choice(_ id: String?, name: String, symbol: String, colour: Color, count: Int) -> some View {
        let isPicked = ui.category == id
        return Button {
            ui.category = id
            isOpen = false
        } label: {
            HStack(spacing: 6) {
                IconTile(symbol: symbol, colour: colour, size: 20)
                if showsNames { Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(isPicked ? Mercury.accent : Mercury.label).lineLimit(1) }
            }
            .padding(.leading, 4).padding(.trailing, showsNames ? 10 : 4).frame(height: 28)
            .background { Capsule().fill(isPicked ? Mercury.bubble : .clear) }
            .opacity(count > 0 || isPicked ? 1 : 0.45)
            .contentShape(.capsule)
        }
        .help("\(name): \(count)").accessibilityLabel(name).accessibilityValue("\(count)").accessibilityAddTraits(isPicked ? .isSelected : [])
        .transition(Self.swap)
    }

    /// What was there is gone before its successor shows, or two names would be read through each other.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.07)),
                                                       removal: .opacity.animation(.easeOut(duration: 0.07)))
}

/// The other ways to add downloads.
private struct MoreWaysMenu: View {
    var body: some View {
        Menu("More Ways to Add", systemImage: "ellipsis") {
            Button("New Download…", systemImage: "plus") { WindowPresenter.showAdd() }
            Button("Batch Download…", systemImage: "square.stack.3d.down.right") { WindowPresenter.showBatch() }
            Button("Site Grabber…", systemImage: "globe") { WindowPresenter.showGrabber() }
            Button("Import Links from Text File…", systemImage: "doc.text") { Actions.importLinks() }
        }
        .labelStyle(.iconOnly).menuStyle(.button).buttonStyle(GlassButtonStyle(isRound: true, size: 34)).menuIndicator(.hidden).fixedSize()
        .help("More ways to add downloads")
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

    var title: String { self == .resume ? "Resume All" : "Pause All" }
    var help: String { self == .resume ? "Resume every paused or failed download" : "Pause every download" }

    func run() {
        switch self {
        case .pause: DownloadManager.shared.pauseAll()
        case .resume: DownloadManager.shared.resumeAll()
        case .none: break
        }
    }
}

/// Nothing to list, but there are downloads elsewhere.
private struct EmptyLibrary: View {
    private var ui: UIState { .shared }

    var body: some View {
        let query = ui.search.trimmingCharacters(in: .whitespaces)
        let elsewhere = query.isEmpty ? 0 : ui.matches(DownloadManager.shared.items).count
        VStack(spacing: 12) {
            Text(!query.isEmpty ? "Nothing here matches “\(query)”" : ui.fileCategory.map { "Nothing in \($0.name)" } ?? ui.list.emptyTitle)
                .font(.system(size: 15, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
            if elsewhere > 0 {
                Button("Show \(elsewhere) in Downloads") {
                    ui.category = nil
                    ui.go(to: .downloads)
                }
            } else if ui.category != nil {
                Button("Show All Types") { ui.category = nil }
            } else if query.isEmpty, let hint = ui.list.emptyHint {
                Text(hint).font(.system(size: 13)).foregroundStyle(Mercury.caption).multilineTextAlignment(.center).frame(maxWidth: 360)
                Button("Add Links…") { WindowPresenter.showAddLinks() }
            }
        }
        .buttonStyle(GlassButtonStyle())
        .padding(Theme.margin).padding(.bottom, Theme.foot)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Before the first download: every way to start one.
private struct StartCards: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ways to start").font(.system(size: 17, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text("Or drop a link anywhere in this window.").font(.system(size: 13)).foregroundStyle(Mercury.caption)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 14)], alignment: .leading, spacing: 14) {
                    StartCard(title: "Connect a Browser", detail: "Catch its downloads", symbol: "puzzlepiece.extension", colour: Hue.purple) { WindowPresenter.showBrowserSetup() }
                    StartCard(title: "Add Links", detail: "Paste one or more", symbol: "link", colour: Hue.blue) { WindowPresenter.showAddLinks() }
                    StartCard(title: "Batch Download", detail: "A numbered series", symbol: "square.stack.3d.down.right", colour: Hue.indigo) { WindowPresenter.showBatch() }
                    StartCard(title: "Site Grabber", detail: "Find files on a website", symbol: "globe", colour: Hue.teal) { WindowPresenter.showGrabber() }
                    StartCard(title: "Import Links", detail: "From a text file", symbol: "doc.text", colour: Hue.orange) { Actions.importLinks() }
                }
            }
            .padding(.horizontal, 22).padding(.top, 14).padding(.bottom, Theme.foot)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct StartCard: View {
    let title: String
    let detail: String
    let symbol: String
    let colour: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                IconTile(symbol: symbol, colour: colour, size: 32)
                Spacer(minLength: 10)
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundStyle(Mercury.caption)
            }
            .lineLimit(1).foregroundStyle(.white)
            .padding(14).frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(Mercury.card, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(isHovered ? Mercury.fieldEdge : Mercury.separator) }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// Shown while downloads can't come in from the browser.
struct BrowserNotice: View {
    private static let key = "browserNotice.dismissed"
    /// Someone who only uses Safari has nothing to connect.
    static var isDismissed: Bool { UserDefaults.standard.bool(forKey: key) }
    var offersToConnect = true
    @AppStorage(key) private var isDismissed = false
    private var bridge: BridgeStatus { .shared }

    var body: some View {
        if !bridge.listening {
            notice(bridge.message.isEmpty ? "Browser integration is off." : bridge.message)
        } else if offersToConnect, !ExtensionStatus.shared.isConnected, !isDismissed {
            notice("Your browser isn’t connected yet.", button: "Connect…")
        }
    }

    private func notice(_ text: String, button: String? = nil) -> some View {
        HStack(spacing: 10) {
            IconTile(symbol: "puzzlepiece.extension", colour: Hue.purple, size: 24)
            Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let button {
                Button(button) { WindowPresenter.showBrowserSetup() }.buttonStyle(PillButtonStyle())
                Button { isDismissed = true } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .buttonStyle(.borderless).foregroundStyle(Mercury.caption)
                    .help("Don’t show this again. You can connect a browser in Settings.").accessibilityLabel("Don’t show this again")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Mercury.card, in: .rect(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}
