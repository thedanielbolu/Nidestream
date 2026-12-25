import AppKit
import Mercury
import NidestreamCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The pages of the main window, in the order of the bar at its foot.
enum AppPage: CaseIterable, Hashable {
    case downloads, finished, queue, settings

    var title: String {
        switch self {
        case .downloads: return "Downloads"
        case .finished: return "Finished"
        case .queue: return "Queue"
        case .settings: return "Settings"
        }
    }

    /// On the bar.
    var symbol: String {
        switch self {
        case .downloads: return "arrow.down.circle.fill"
        case .finished: return "checkmark.circle.fill"
        case .queue: return "list.bullet"
        case .settings: return "gearshape.fill"
        }
    }

    @MainActor func contains(_ item: DownloadItem) -> Bool {
        let record = item.record
        switch self {
        case .downloads: return true
        case .finished: return record.status == .completed
        // With what the queue is downloading now.
        case .queue: return record.status == .queued || (record.status.isRunning && !record.startWhenPossible)
        case .settings: return false
        }
    }

    /// While there is nothing in it.
    var emptyTitle: String {
        switch self {
        case .downloads, .settings: return "No downloads yet"
        case .finished: return "Nothing finished yet"
        case .queue: return "The queue is empty"
        }
    }

    var emptyHint: String? { self == .queue ? "Choose Add to Queue when you add links, and they wait here." : nil }
}

extension FileCategory {
    /// Every kind of file has its colour, wherever it shows.
    static func colour(of id: String) -> Color {
        switch id {
        case "compressed": return Hue.brown
        case "documents": return Hue.blue
        case "music": return Hue.pink
        case "programs": return Hue.purple
        case "video": return Hue.teal
        default: return Hue.gray
        }
    }
}

struct DetailsID: Identifiable {
    let id: UUID
}

@MainActor @Observable
final class UIState {
    static let shared = UIState()
    private(set) var page = AppPage.downloads
    /// The page of downloads that shows, or that was left for the settings.
    private(set) var list = AppPage.downloads
    /// Only this kind of file, or everything.
    var category: String?
    /// The rows that are picked, which the toolbar and the Downloads menu act on.
    var selection = Set<UUID>()
    var search = ""
    var isSearching = false
    var sortOrder = [KeyPathComparator(\DownloadItem.date, order: .reverse)]
    /// Whether the main window has the keyboard, with nothing over it. What is picked can't be seen otherwise.
    var mainWindowIsKey = false
    /// Too narrow for every column.
    var isNarrow = false
    /// The download whose details show over the window.
    var details: DetailsID?
    /// A row the table should scroll to. The table clears it.
    var revealed: UUID?
    /// The first row in sight when a table went away that will be back, and how much of it was out of sight.
    @ObservationIgnored var place: (list: AppPage, row: Int, offset: CGFloat)?
    var settingsTab = SettingsTab.general {
        didSet { settingsMoveForward = settingsTab.index >= oldValue.index }
    }
    /// Which way the pages of Settings slide.
    private(set) var settingsMoveForward = true

    var selectedItems: [DownloadItem] { selection.isEmpty ? [] : DownloadManager.shared.items.filter { selection.contains($0.id) } }
    var isFiltering: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    var fileCategory: FileCategory? { category.flatMap { id in SettingsStore.shared.prefs.categories.first { $0.id == id } } }

    func go(to page: AppPage) {
        guard page != self.page else { return }
        self.page = page
        if page != .settings { list = page }
        selection = []
    }

    /// Every download, with nothing filtered out.
    func showEverything() {
        search = ""
        category = nil
        go(to: .downloads)
    }

    /// Picks a download where it can be seen, and shows its details.
    func show(_ item: DownloadItem) {
        search = ""
        if let category, category != item.record.category { self.category = nil }
        go(to: list.contains(item) ? list : .downloads)
        selection = [item.id]
        details = DetailsID(id: item.id)
        place = nil
        revealed = item.id
    }

    /// What the table lists: the page, narrowed by the kind of file and the search, in the order picked. The queue keeps its
    /// own order.
    var visibleItems: [DownloadItem] {
        let manager = DownloadManager.shared
        guard list != .queue else {
            return narrowed(manager.items.filter { $0.record.status.isRunning && list.contains($0) } + manager.queuedItems)
        }
        let sorted = narrowed(manager.items.filter { list.contains($0) }).sorted(using: sortOrder)
        guard list == .downloads, sortOrder.first?.keyPath == \DownloadItem.date else { return sorted }
        // By date, what isn't finished comes first: what is going on, what starts next, then what needs the user. A long
        // download would sink under everything that finishes meanwhile.
        let waiting = Set(sorted.filter { $0.record.status == .queued }.map(\.id))
        return sorted.filter { $0.record.status.isRunning } + manager.queuedItems.filter { waiting.contains($0.id) }
            + sorted.filter { $0.record.status == .paused || $0.record.status == .failed } + sorted.filter { $0.record.status == .completed }
    }

    private func narrowed(_ items: [DownloadItem]) -> [DownloadItem] {
        matches(category == nil ? items : items.filter { $0.record.category == category })
    }

    func matches(_ items: [DownloadItem]) -> [DownloadItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.record.fileName.localizedCaseInsensitiveContains(query) || $0.record.url.absoluteString.localizedCaseInsensitiveContains(query)
        }
    }
}

/// Shared by the toolbar, context menus, menu bar and keyboard shortcuts.
@MainActor
enum Actions {
    private static var manager: DownloadManager { .shared }

    static func items(_ ids: Set<UUID>) -> [DownloadItem] {
        manager.items.filter { ids.contains($0.id) }
    }

    static func open(_ ids: Set<UUID>) {
        let targets = items(ids)
        let finished = targets.filter { $0.record.status == .completed }
        if finished.isEmpty, ids.count == 1 { showDetails(ids) }
        for item in finished { NSWorkspace.shared.open(item.record.fileURL) }
    }

    /// Shows the details of a download over the main window, without disturbing a search or a page that lists it.
    static func showDetails(_ ids: Set<UUID>) {
        let ui = UIState.shared
        guard let item = items(ids).first else { return }
        if ui.visibleItems.contains(where: { $0.id == item.id }) {
            ui.go(to: ui.list)
            ui.details = DetailsID(id: item.id)
        } else {
            ui.show(item)
        }
        WindowPresenter.showMain()
    }

    static func reveal(_ ids: Set<UUID>) {
        let fm = FileManager.default
        let urls = items(ids).map { item -> URL in
            let record = item.record
            if fm.fileExists(atPath: record.fileURL.path) { return record.fileURL }
            if fm.fileExists(atPath: record.partURL.path) { return record.partURL }
            return record.directory
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    static func resume(_ ids: Set<UUID>) { manager.resume(items(ids)) }
    static func pause(_ ids: Set<UUID>) { manager.pause(items(ids)) }
    static func restart(_ ids: Set<UUID>) { manager.restart(items(ids)) }
    static func addToQueue(_ ids: Set<UUID>) { manager.addToQueue(items(ids)) }

    static func remove(_ ids: Set<UUID>) {
        let targets = items(ids)
        guard !targets.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = targets.count == 1 ? "Remove “\(targets[0].record.fileName)”?" : "Remove \(targets.count) downloads?"
        alert.informativeText = !targets.allSatisfy { $0.record.status == .completed } ? "Unfinished downloads lose their partial data."
            : targets.count == 1 ? "It leaves this list. The file stays on your Mac." : "They leave this list. The files stay on your Mac."
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        if targets.contains(where: { $0.record.status == .completed }) {
            alert.showsSuppressionButton = true
            alert.suppressionButton?.title = "Also move downloaded files to the Trash"
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        manager.remove(targets, deleteFiles: alert.suppressionButton?.state == .on)
        UIState.shared.selection.subtract(ids)
    }

    static func copyAddresses(_ ids: Set<UUID>) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(items(ids).map(\.record.url.absoluteString).joined(separator: "\n"), forType: .string)
        ClipboardMonitor.shared.ignoreChangeCount = pasteboard.changeCount
    }

    static func importLinks() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.message = "Choose a text file with one link per line."
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let links = text.components(separatedBy: .newlines).compactMap { line -> FoundLink? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let link = URL(string: trimmed), ["http", "https"].contains(link.scheme?.lowercased() ?? "") else { return nil }
            return FoundLink(url: link)
        }
        guard !links.isEmpty else { return }
        WindowPresenter.showLinkPicker(links, context: LinkContext(title: url.lastPathComponent))
    }

    static func exportLinks() {
        let selected = UIState.shared.selectedItems
        let targets = selected.isEmpty ? manager.items : selected
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Nidestream links.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? targets.map(\.record.url.absoluteString).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// URLs dropped on the main window.
    static func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let accepted = providers.filter { $0.canLoadObject(ofClass: URL.self) || $0.canLoadObject(ofClass: String.self) }
        guard !accepted.isEmpty else { return false }
        Task { @MainActor in
            var urls: [URL] = []
            for provider in accepted {
                if let url = await loadURL(provider) { urls.append(url) }
            }
            if urls.count == 1 {
                WindowPresenter.showAdd(NewDownload(url: urls[0]))
            } else if !urls.isEmpty {
                WindowPresenter.showLinkPicker(urls.map { FoundLink(url: $0) }, context: LinkContext(title: "Dropped links"))
            }
        }
        return true
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil })
                }
            } else {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    let url = text.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    continuation.resume(returning: url.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil })
                }
            }
        }
    }
}

/// Opens the auxiliary windows (dialogs) as plain AppKit windows, so they work even when the
/// main window is closed and the app lives in the menu bar.
@MainActor
enum WindowPresenter {
    private static var windows: [String: NSWindow] = [:]
    private static var observers: [String: NSObjectProtocol] = [:]
    private static var floatObservers: [ObjectIdentifier: NSObjectProtocol] = [:]

    static func showMain(page: AppPage? = nil) {
        if let page { UIState.shared.go(to: page) }
        BackgroundApp.prepareToShowWindow()
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.makeKeyAndOrderFront(nil)
        } else if let open = openMainWindowAction {
            open()
        } else {
            // Right after launch the menu bar icon, which provides the opener, may not be up yet.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MainActor.assumeIsolated { openMainWindowAction?() } }
        }
    }

    /// Captured from SwiftUI so AppKit code can reopen the main window.
    static var openMainWindowAction: (() -> Void)?

    static func showAdd(_ new: NewDownload? = nil) {
        present(key: "add-\(UUID().uuidString)", title: "New Download") { close in
            AddDownloadView(initial: new, close: close)
        }
    }

    static func showAddLinks() {
        present(key: "add-links", title: "Add Links") { close in AddLinksView(close: close) }
    }

    static func showBatch() {
        present(key: "batch", title: "Batch Download") { close in BatchDownloadView(close: close) }
    }

    static func showGrabber() {
        present(key: "grabber", title: "Site Grabber", resizable: true) { close in GrabberView(close: close) }
    }

    static func showSettings(tab: SettingsTab? = nil) {
        if let tab { UIState.shared.settingsTab = tab }
        showMain(page: .settings)
    }

    static func showScheduler() { showSettings(tab: .schedule) }

    static func showLinkPicker(_ links: [FoundLink], context: LinkContext) {
        let title = context.isMedia ? "Media Found" : "Select Links"
        present(key: "links-\(UUID().uuidString)", title: title, resizable: true) { close in
            LinkPickerView(links: links, context: context, close: close)
                .frame(minWidth: 760, minHeight: 460)
        }
    }

    static func showBrowserSetup() {
        present(key: "browser-setup", title: "Connect Your Browsers") { close in BrowserSetupView(close: close) }
    }

    static func showCountdown(_ action: PostQueueAction) {
        present(key: "countdown", title: "Queue Finished") { close in CountdownView(action: action, close: close) }
    }

    private static func present<Content: View>(key: String, title: String, resizable: Bool = false,
                                               @ViewBuilder content: (_ close: @escaping () -> Void) -> Content) {
        if let existing = windows[key] {
            bringForward(existing)
            return
        }
        var style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if resizable { style.formUnion([.resizable, .miniaturizable]) }
        let window = DialogWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 400), styleMask: style, backing: .buffered, defer: false)
        window.title = title
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(Mercury.page)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        let close: () -> Void = { [weak window] in window?.close() }
        let host = NSHostingController(rootView: content(close).windowEdge().tint(Mercury.accent))
        host.sizingOptions = [.preferredContentSize]
        window.contentViewController = host
        // It has no size until it's laid out, and centring it before that puts it low and to the right.
        host.view.layoutSubtreeIfNeeded()
        window.setContentSize(host.view.fittingSize)
        window.center()
        windows[key] = window
        observers[key] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated {
                windows[key] = nil
                if let observer = observers.removeValue(forKey: key) { NotificationCenter.default.removeObserver(observer) }
            }
        }
        bringForward(window)
    }

    /// macOS no longer lets an app in the background take focus, so a window opened while you're in
    /// the browser would land behind it. Float it above other apps until you click it.
    private static func bringForward(_ window: NSWindow) {
        if !NSApp.isActive, floatObservers[ObjectIdentifier(window)] == nil {
            window.level = .floating
            let id = ObjectIdentifier(window)
            floatObservers[id] = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { _ in
                MainActor.assumeIsolated {
                    window.level = .normal
                    if let observer = floatObservers.removeValue(forKey: id) { NotificationCenter.default.removeObserver(observer) }
                }
            }
        }
        BackgroundApp.prepareToShowWindow()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate()
    }
}

/// Escape closes it, also where there is no Cancel button.
private final class DialogWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}
