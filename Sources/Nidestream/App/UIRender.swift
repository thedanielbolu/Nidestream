import AppKit
import Mercury
import NidestreamCore
import SwiftUI

/// For design review and screenshots, with sample downloads. Neither touches the real download list or starts anything.
///
/// - `Nidestream --render-ui <folder>` draws the window, the menu bar panel, the pop-up, Settings and the dialogs into PNG
///   files. Floating controls are drawn frosted, as on macOS 15, and there is no toolbar: both only exist on screen.
/// - `Nidestream --show-ui` opens the app itself, so the toolbar and the Liquid Glass can be seen.
@MainActor
enum UIRender {
    static var showsSamples: Bool { CommandLine.arguments.contains("--show-ui") }
    /// Neither saves settings, touches the Keychain or changes the login item.
    nonisolated static var isPreview: Bool { CommandLine.arguments.contains("--show-ui") || CommandLine.arguments.contains("--render-ui") }

    static func showSamples() {
        BridgeStatus.shared.listening = true
        DownloadManager.shared.showPreview(samples())
        WindowPresenter.showMain()
    }

    static func run(_ arguments: [String]) -> Int32 {
        guard let index = arguments.firstIndex(of: "--render-ui"), index + 1 < arguments.count else {
            FileHandle.standardError.write(Data("usage: Nidestream --render-ui <folder>\n".utf8))
            return 64
        }
        let folder = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        Mercury.drawsFrosted = true
        BridgeStatus.shared.listening = true
        func file(_ name: String) -> URL { folder.appendingPathComponent(name + ".png") }

        let manager = DownloadManager.shared, ui = UIState.shared
        let window = CGSize(width: 1180, height: 628)   // less the toolbar
        manager.showPreview(samples())
        render(MainView(), size: window, to: file("downloads"))
        ui.go(to: .finished)
        render(MainView(), size: window, to: file("finished"))
        ui.go(to: .queue)
        render(MainView(), size: window, to: file("queue"))
        for (name, status) in [("details", DownloadStatus.downloading), ("details-failed", .failed), ("details-finished", .completed)] {
            if let item = manager.items.first(where: { $0.record.status == status }) { render(DetailsSheet(id: item.id) {}, to: file(name)) }
        }
        ui.go(to: .downloads)
        ui.selection = Set(manager.unfinishedItems.prefix(3).map(\.id))
        render(MainView(), size: window, to: file("several"))
        ui.selection = []
        render(MainView(), size: CGSize(width: 860, height: 408), to: file("smallest"))
        render(MenuBarView(page: .downloads), to: file("panel"))
        render(MenuBarView(page: .finished), to: file("panel-finished"))
        manager.showPreview([])
        render(MainView(), size: window, to: file("empty"))
        render(MenuBarView(page: .downloads), to: file("panel-empty"))
        ui.go(to: .settings)
        for tab in SettingsTab.allCases {
            ui.settingsTab = tab
            render(MainView(), size: window, to: file("settings-\(tab.rawValue)"))
        }

        let toast = ToastModel()
        toast.names = ["tfpdl-trnr2672wd.mkv"]
        toast.size = 876_727_979
        toast.visible = true
        render(ToastView(model: toast, open: {}), to: file("toast"))
        let links = "https://example.com/releases/app-2.4.dmg\nCheck these too: https://example.com/docs/manual.pdf and https://example.com/media/intro.mp4\n"
        render(AddLinksView(close: {}, initialText: links), to: file("add-links"))
        render(AddDownloadView(initial: NewDownload(url: URL(string: "https://example.com/releases/app-2.4.dmg")!, fileName: "app-2.4.dmg"), close: {}),
               to: file("new-download"))
        render(BatchDownloadView(close: {}), to: file("batch"))
        render(GrabberView(close: {}), to: file("grabber"))
        render(BrowserSetupView(close: {}), to: file("browser-setup"))
        render(LinkPickerView(links: LinkParsing.webLinks(in: links).map { FoundLink(url: $0) }, context: LinkContext(title: "3 pasted links"), close: {}),
               size: CGSize(width: 760, height: 480), to: file("link-picker"))
        render(CountdownView(action: .sleep, close: {}), to: file("countdown"), wait: 0.2)
        print("Rendered to \(folder.path)")
        return 0
    }

    private static func render<V: View>(_ view: V, size: CGSize? = nil, to url: URL, wait: TimeInterval = 0.6) {
        let host = NSHostingView(rootView: view.frame(width: size?.width, height: size?.height).background(Mercury.page).environment(\.colorScheme, .dark))
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(wait))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func samples() -> [(record: DownloadRecord, speed: Double)] {
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
        func record(_ name: String, _ status: DownloadStatus, total: Int64, done: Double, minutesAgo: Double = 0) -> DownloadRecord {
            var record = DownloadRecord(url: URL(string: "https://example.com/\(name.replacingOccurrences(of: " ", with: "-"))")!, fileName: name, directory: folder)
            record.status = status
            record.category = FileCategory.detect(fileName: name, in: FileCategory.defaults)
            record.totalBytes = total
            record.receivedBytes = Int64(Double(total) * done)
            record.resumable = true
            record.dateAdded = Date().addingTimeInterval(-minutesAgo * 60 - 60)
            if status == .completed { record.dateCompleted = Date().addingTimeInterval(-minutesAgo * 60) }
            record.startWhenPossible = status == .queued
            if status == .downloading {
                record.segments = SegmentPlanner.initialSegments(totalBytes: total, connections: 6, minSize: 1 << 20)
                for index in record.segments.indices {
                    let length = record.segments[index].length ?? 0
                    record.segments[index].received = Int64(Double(length) * min(1, done * [1.3, 0.8, 1.1, 0.9, 1.2, 0.7][index % 6]))
                }
            }
            return record
        }
        var failed = record("design-assets.zip", .failed, total: 860_000_000, done: 0.41)
        failed.lastError = "The server responded with HTTP 403 (Forbidden). The link has probably expired."
        return [
            (record("ubuntu-24.04-desktop-arm64.iso", .downloading, total: 3_100_000_000, done: 0.62), 8_400_000),
            (record("Sunrise Timelapse 4K.mp4", .downloading, total: 412_000_000, done: 0.27), 2_100_000),
            (record("Xcode_16.4.xip", .queued, total: 3_400_000_000, done: 0), 0),
            (record("Field recordings.flac", .queued, total: 640_000_000, done: 0), 0),
            (record("photo-library-backup.tar.gz", .paused, total: 2_300_000_000, done: 0.18), 0),
            (failed, 0),
            (record("Quarterly report.pdf", .completed, total: 4_200_000, done: 1, minutesAgo: 3), 0),
            (record("Blender-4.2-macos-arm64.dmg", .completed, total: 382_000_000, done: 1, minutesAgo: 26), 0),
            (record("podcast-episode-112.mp3", .completed, total: 58_000_000, done: 1, minutesAgo: 95), 0),
            (record("fonts-collection.7z", .completed, total: 120_000_000, done: 1, minutesAgo: 240), 0),
        ]
    }
}
