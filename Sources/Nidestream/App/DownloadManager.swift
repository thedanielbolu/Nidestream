import AppKit
import Observation
import NidestreamCore

/// What a new download starts from: the dialog, the browser extension, the clipboard, a batch…
struct NewDownload {
    var url: URL
    var fileName: String?
    var directory: URL?
    var category: String?
    var referrer: String?
    var cookies: String?
    var userAgent: String?
    var connections: Int?
    var username: String?
    var password: String?
    var speedLimitKBps: Int?
    var kind: DownloadKind = .http
    var hlsVariantURL: URL?
    var hlsAudioURL: URL?
    var note: String?
    var totalBytes: Int64?
    var mimeType: String?
    /// When the link turns out to serve a file that's already partly downloaded, continue that download.
    var continueExisting = true

    /// Points it at another address. The cookies came with the first one, so they stay only on the same website.
    mutating func move(to url: URL) {
        if !CookieScope(self.url).covers(url) { cookies = nil }
        self.url = url
    }
}

@MainActor @Observable
final class DownloadManager {
    static let shared = DownloadManager()

    private(set) var items: [DownloadItem] = []
    private(set) var queueRunning = false

    @ObservationIgnored let limiter = RateLimiter()
    @ObservationIgnored var onQueueFinished: (() -> Void)?
    @ObservationIgnored private var runners: [UUID: DownloadRunner] = [:]
    @ObservationIgnored private var runIDs: [UUID: UUID] = [:]
    @ObservationIgnored private var launches: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var queueDidWork = false
    /// New downloads the user asked to fetch again rather than continue an existing copy.
    @ObservationIgnored private var keepSeparate: Set<UUID> = []
    /// Finished downloads whose file is being moved into place.
    @ObservationIgnored private var finalizing: Set<UUID> = []

    private var prefs: Preferences { SettingsStore.shared.prefs }

    var totalSpeed: Double { items.reduce(0) { $0 + $1.speed } }
    var runningCount: Int { items.filter { $0.record.status.isRunning }.count }

    func item(_ id: UUID) -> DownloadItem? { items.first { $0.id == id } }

    // MARK: - Lifecycle

    func load() {
        let resume = prefs.resumeOnLaunch
        let stored = Persistence.loadDownloads()
        items = stored.map { DownloadItem(record: $0.restored(resumeOnLaunch: resume)) }
        // Cookies dropped here should leave the file too, not only once something else changes.
        if items.map(\.record) != stored { save() }
        limiter.bytesPerSecond = prefs.speedLimitEnabled ? prefs.speedLimitBytes : 0
        pump()
    }

    func applySettings() {
        // A moment later, for while a number is being typed: at the “1” of “1500” a connection would be told to wait a minute.
        limitChange?.cancel()
        let change = DispatchWorkItem { [limiter, prefs] in limiter.bytesPerSecond = prefs.speedLimitEnabled ? prefs.speedLimitBytes : 0 }
        limitChange = change
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: change)
        pump()
    }

    @ObservationIgnored private var limitChange: DispatchWorkItem?

    /// Called on quit: running downloads become paused (or queued) and the list is written synchronously.
    func prepareForQuit() {
        guard !isPreview else { return }
        // A download being saved into place stays "processing", for load() to check next time.
        for item in items where item.record.status.isRunning && !finalizing.contains(item.id) {
            runners[item.id]?.stop()
            item.record.status = prefs.resumeOnLaunch ? .queued : .paused
        }
        Persistence.saveDownloads(items.map(\.record), synchronously: true)
    }

    /// With sample downloads, nothing is loaded, saved or run.
    private(set) var isPreview = false

    /// Shows sample downloads. Only for `--render-ui` and `--show-ui`.
    func showPreview(_ samples: [(record: DownloadRecord, speed: Double)]) {
        isPreview = true
        items = samples.map { sample in
            let item = DownloadItem(record: sample.record)
            item.speed = sample.speed
            return item
        }
    }

    // MARK: - Adding

    @discardableResult
    func add(_ new: NewDownload, start: Bool) -> DownloadItem {
        var name = new.fileName.map(HTTPHeaderParsing.sanitizeFileName)
            ?? HTTPHeaderParsing.suggestedFileName(url: new.url, contentDisposition: nil, mimeType: new.mimeType)
        if new.kind == .hls, ["m3u8", ""].contains((name as NSString).pathExtension.lowercased()) {
            name = (name as NSString).deletingPathExtension + ".mp4"
        }
        let category = new.category ?? FileCategory.detect(fileName: name, in: prefs.categories)
        let directory = new.directory ?? folder(for: category)
        // Files already in the folder are checked when the download starts, off the main thread.
        name = FileUtils.uniqueName(name, in: directory, taken: reservedNames(in: directory), checkDisk: false)

        var record = DownloadRecord(url: new.url, fileName: name, directory: directory)
        record.autoName = new.fileName == nil
        record.kind = new.kind
        record.category = category
        record.referrer = new.referrer
        record.cookies = new.cookies
        record.userAgent = new.userAgent
        record.maxConnections = min(32, max(1, new.connections ?? prefs.connectionsPerDownload))
        record.username = new.username?.isEmpty == false ? new.username : nil
        record.speedLimitKBps = new.speedLimitKBps
        record.hlsVariantURL = new.hlsVariantURL
        record.hlsAudioURL = new.hlsAudioURL
        record.note = new.note
        record.totalBytes = new.totalBytes ?? -1
        record.mimeType = new.mimeType
        record.status = .queued
        record.startWhenPossible = start
        record.queuePosition = (items.map(\.record.queuePosition).max() ?? 0) + 1
        if record.username != nil, let password = new.password, !password.isEmpty {
            Keychain.set(password, account: Keychain.downloadAccount(record.id))
        }

        if !new.continueExisting { keepSeparate.insert(record.id) }
        let item = DownloadItem(record: record)
        items.append(item)
        pump()
        save()
        return item
    }

    func folder(for categoryID: String) -> URL {
        if let custom = prefs.categories.first(where: { $0.id == categoryID })?.folder, !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return URL(fileURLWithPath: (prefs.downloadFolder as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// Names claimed by unfinished downloads in `directory`, lowercased.
    private func reservedNames(in directory: URL, excluding id: UUID? = nil) -> Set<String> {
        let target = directory.standardizedFileURL.path
        return Set(items.filter {
            $0.id != id && $0.record.status != .completed && $0.record.directory.standardizedFileURL.path == target
        }.map { $0.record.fileName.lowercased() })
    }

    func existingDownload(for url: URL) -> DownloadItem? {
        items.first { $0.record.url == url }
    }

    // MARK: - Controls

    func resume(_ targets: [DownloadItem]) {
        for item in targets where [.paused, .failed, .queued].contains(item.record.status) {
            item.record.status = .queued
            item.record.startWhenPossible = true
            item.record.lastError = nil
        }
        pump()
        save()
    }

    func pause(_ targets: [DownloadItem]) {
        for item in targets where item.record.status != .completed && item.record.status != .paused && !finalizing.contains(item.id) {
            let wasRunning = item.record.status.isRunning
            item.record.status = .paused
            item.record.startWhenPossible = false
            if wasRunning { stopRunner(item) }
        }
        pump()
        save()
    }

    func pauseAll() {
        queueRunning = false
        pause(items.filter { $0.record.status.isRunning || ($0.record.status == .queued && $0.record.startWhenPossible) })
    }

    func resumeAll() {
        resume(items.filter { $0.record.status == .paused || $0.record.status == .failed })
    }

    func restart(_ targets: [DownloadItem]) {
        for item in targets {
            stopRunner(item)
            runIDs[item.id] = nil
            removePartialData(item.record)
            if item.record.status == .completed {
                item.record.fileName = FileUtils.uniqueName(item.record.fileName, in: item.record.directory,
                                                            taken: reservedNames(in: item.record.directory, excluding: item.id))
            }
            item.record.segments = []
            item.record.receivedBytes = 0
            item.record.resumable = false
            item.record.etag = nil
            item.record.lastModified = nil
            item.record.lastError = nil
            item.record.dateCompleted = nil
            item.record.status = .queued
            item.record.startWhenPossible = true
            item.speed = 0
            item.parts = nil
        }
        pump()
        save()
    }

    func remove(_ targets: [DownloadItem], deleteFiles: Bool) {
        let ids = Set(targets.map(\.id))
        for item in targets {
            stopRunner(item)
            runIDs[item.id] = nil
            if item.record.status == .completed {
                if deleteFiles, !isPreview { try? FileManager.default.trashItem(at: item.record.fileURL, resultingItemURL: nil) }
            } else {
                removePartialData(item.record)
            }
            Keychain.delete(account: Keychain.downloadAccount(item.id))
        }
        items.removeAll { ids.contains($0.id) }
        pump()
        save()
    }

    // MARK: - Newer links

    /// A paused or failed download with progress that `probe` shows to be the same file.
    func unfinishedMatch(for probe: ProbeResult, excluding id: UUID? = nil) -> DownloadItem? {
        items.first {
            $0.id != id && $0.record.receivedBytes > 0 && !$0.record.status.isRunning && LinkRefresh.isSameFile($0.record, as: probe)
        }
    }

    /// Points an unfinished download at a newer link and continues it from where it stopped.
    func continueDownload(_ item: DownloadItem, with url: URL, probe: ProbeResult, from new: NewDownload? = nil) {
        guard self.item(item.id) != nil else { return }   // removed meanwhile: nothing to save a login for
        if item.record.status.isRunning { stopRunner(item) }
        runIDs[item.id] = nil
        var record = LinkRefresh.refreshed(item.record, with: probe, url: url)
        if let new {
            record.referrer = new.referrer ?? record.referrer
            record.cookies = new.cookies ?? record.cookies
            record.userAgent = new.userAgent ?? record.userAgent
            if let username = new.username, !username.isEmpty, let password = new.password, !password.isEmpty {
                record.username = username
                Keychain.set(password, account: Keychain.downloadAccount(item.id))
            }
        }
        forgetDroppedLogin(of: record)
        record.status = .queued
        record.startWhenPossible = true
        item.record = record
        let percent = Int(item.progress * 100)
        Notifier.post(title: "Continuing download", body: "\(record.fileName) picks up at \(percent)% with the new link.", file: nil)
        pump()
        save()
    }

    enum AddressChange {
        case continued
        case replaced
        case rejected(String)
    }

    /// "Change Address": checks the new link and, if it serves the same file, continues from it.
    func changeAddress(_ item: DownloadItem, to url: URL) async -> AddressChange {
        guard item.record.receivedBytes > 0, item.record.kind == .http else {
            // Nothing downloaded yet, so there's no progress to protect.
            let wasRunning = item.record.status.isRunning
            if wasRunning { stopRunner(item) }
            item.record.move(to: url)
            forgetDroppedLogin(of: item.record)
            item.record.lastError = nil
            if item.record.kind == .hls {
                // The quality chosen before is an address at the old link, and parts of another quality don't fit the new one.
                item.record.hlsVariantURL = nil
                item.record.hlsAudioURL = nil
                item.record.receivedBytes = 0
                item.parts = nil
                try? FileManager.default.removeItem(at: item.record.hlsWorkDirectory)
            }
            if wasRunning || item.record.status == .failed {
                item.record.status = .queued
                item.record.startWhenPossible = true
            }
            pump()
            save()
            return .replaced
        }
        // Checked the way it would continue: on another website, without the cookies and login of the old one.
        var moved = item.record
        moved.move(to: url)
        let isSameSite = CookieScope(item.record.url).covers(url)
        do {
            let probe = try await Prober.probe(url: url, headers: requestHeaders(for: moved), credential: credential(for: moved),
                                               proxy: prefs.proxy, timeout: TimeInterval(prefs.timeoutSeconds))
            // The user vouches for this link, so only the size and resume support have to match, not the name.
            var named = probe
            named.fileName = item.record.fileName
            guard LinkRefresh.isSameFile(item.record, as: named) else {
                if !probe.acceptsRanges { return .rejected("That server can't resume downloads, so the file would have to start over.") }
                let size = probe.totalBytes >= 0 ? Fmt.bytes(probe.totalBytes) : "unknown size"
                return .rejected("That link serves a different file (“\(probe.fileName)”, \(size)). Use Restart to download it from scratch.")
            }
            continueDownload(item, with: url, probe: probe)
            return .continued
        } catch DownloadError.http(401) where !isSameSite {
            // “Login…” belongs to the address the download still has, so that's no way to enter one for the new website.
            return .rejected("That website asks for a login. Add the link in New Download, with the login under More Options, "
                + "and it continues from what’s already saved.")
        } catch {
            return .rejected((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private static func explainFailure(_ message: String, record: DownloadRecord) -> String {
        if let drive = FileUtils.disconnectedVolume(for: record.directory) {
            // Pulled out mid-download: what's saved is kept, so plugging it back in and resuming continues.
            return DownloadError.driveNotConnected(drive).errorDescription ?? message
        }
        let onDrive = record.directory.standardizedFileURL.path.hasPrefix("/Volumes/")
        if onDrive, message.contains("Operation not permitted") || message.contains("permission") {
            return message + " macOS hasn't let Nidestream use this drive. Turn on Removable Volumes (or Network Volumes) for Nidestream "
                + "in System Settings → Privacy & Security → Files & Folders, then resume."
        }
        if message.contains("File too large") {
            return message + " This drive can't hold a file this big: FAT32-formatted drives stop at 4 GB. "
                + "Choose a folder on another drive, or reformat this one as ExFAT in Disk Utility (that erases it)."
        }
        guard record.receivedBytes > 0, ["HTTP 401", "HTTP 403", "HTTP 404", "HTTP 410"].contains(where: message.contains) else { return message }
        return message + " The link has probably expired. Get a fresh one (click it again in your browser) and Nidestream will continue from where it stopped."
    }

    func setPassword(_ password: String?, username: String?, for item: DownloadItem) {
        item.record.username = username?.isEmpty == false ? username : nil
        if let password, !password.isEmpty, item.record.username != nil {
            Keychain.set(password, account: Keychain.downloadAccount(item.id))
        } else {
            Keychain.delete(account: Keychain.downloadAccount(item.id))
        }
        save()
    }

    /// A login that didn't go along to another website leaves no password behind.
    private func forgetDroppedLogin(of record: DownloadRecord) {
        if record.username == nil { Keychain.delete(account: Keychain.downloadAccount(record.id)) }
    }

    private func stopRunner(_ item: DownloadItem) {
        launches.removeValue(forKey: item.id)?.cancel()
        runners[item.id]?.stop()
        item.speed = 0
        item.activeSegments = []
    }

    private func removePartialData(_ record: DownloadRecord) {
        guard !isPreview else { return }
        try? FileManager.default.removeItem(at: record.partURL)
        try? FileManager.default.removeItem(at: record.hlsWorkDirectory)
    }

    // MARK: - Queue

    /// Downloads that only wait for a free place start before the queue.
    private static func startsSooner(_ one: DownloadItem, _ other: DownloadItem) -> Bool {
        (one.record.startWhenPossible ? 0 : 1, one.record.queuePosition) < (other.record.startWhenPossible ? 0 : 1, other.record.queuePosition)
    }

    var queuedItems: [DownloadItem] {
        items.filter { $0.record.status == .queued }.sorted(by: Self.startsSooner)
    }

    func startQueue() {
        queueRunning = true
        queueDidWork = false
        pump()
    }

    func stopQueue() {
        queueRunning = false
        for item in items where item.record.status.isRunning && !item.record.startWhenPossible {
            item.record.status = .queued
            stopRunner(item)
        }
        pump()
        save()
    }

    func addToQueue(_ targets: [DownloadItem]) {
        var position = (items.map(\.record.queuePosition).max() ?? 0) + 1
        for item in targets where item.record.status == .paused || item.record.status == .failed {
            item.record.status = .queued
            item.record.startWhenPossible = false
            item.record.queuePosition = position
            position += 1
        }
        pump()
        save()
    }

    func moveQueue(from source: IndexSet, to destination: Int) {
        var ordered = queuedItems
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, item) in ordered.enumerated() { item.record.queuePosition = index + 1 }
        save()
    }

    /// Starts waiting downloads while there are free slots.
    func pump() {
        guard !isPreview else { return }
        var free = prefs.maxSimultaneous - runningCount
        if free > 0 {
            let waiting = items.filter { $0.record.status == .queued && ($0.record.startWhenPossible || queueRunning) }
                .sorted(by: Self.startsSooner)
            for item in waiting where free > 0 {
                if !item.record.startWhenPossible { queueDidWork = true }
                launch(item)
                free -= 1
            }
        }
        updateActivity()
        if queueRunning, !items.contains(where: { $0.record.status == .queued || $0.record.status.isRunning }) {
            queueRunning = false
            if queueDidWork { onQueueFinished?() }
        }
    }

    // MARK: - Running

    private func requestHeaders(for record: DownloadRecord) -> [String: String] {
        var headers = ["User-Agent": record.userAgent ?? prefs.userAgent, "Accept": "*/*"]
        if let referrer = record.referrer, !referrer.isEmpty { headers["Referer"] = referrer }
        if let cookies = record.cookies, !cookies.isEmpty { headers["Cookie"] = cookies }
        return headers
    }

    func credential(for record: DownloadRecord) -> URLCredential? {
        if let username = record.username, let password = Keychain.get(account: Keychain.downloadAccount(record.id)) {
            return URLCredential(user: username, password: password, persistence: .forSession)
        }
        let host = record.url.host?.lowercased() ?? ""
        if let login = prefs.siteLogins.first(where: { host == $0.host.lowercased() || host.hasSuffix("." + $0.host.lowercased()) }),
           let password = Keychain.get(account: login.keychainAccount) {
            return URLCredential(user: login.username, password: password, persistence: .forSession)
        }
        return nil
    }

    private func launch(_ item: DownloadItem) {
        let id = item.id
        let runID = UUID()
        runIDs[id] = runID
        item.record.status = .connecting
        item.record.lastError = nil
        item.lastTick = nil
        item.parts = nil
        item.preparingSpace = false
        item.liveSegments = nil

        let record = item.record
        let headers = requestHeaders(for: record)
        let credential = credential(for: record)
        let proxy = prefs.proxy
        let timeout = TimeInterval(prefs.timeoutSeconds)

        launches[id] = Task { [weak self] in
            do {
                var probe: ProbeResult?
                if record.kind == .http && record.receivedBytes == 0 {
                    probe = try await Prober.probe(url: record.url, headers: headers, credential: credential, proxy: proxy, timeout: timeout)
                }
                try Task.checkCancellation()
                guard let self, self.runIDs[id] == runID, let item = self.item(id) else { return }
                if let probe, !self.keepSeparate.contains(id), let existing = self.unfinishedMatch(for: probe, excluding: id) {
                    // This file is already partly downloaded: continue that download with the new link instead.
                    self.launches[id] = nil
                    self.runIDs[id] = nil
                    self.items.removeAll { $0.id == id }
                    var source = NewDownload(url: record.url)
                    source.referrer = record.referrer
                    source.cookies = record.cookies
                    source.userAgent = record.userAgent
                    // The login that opened the new link goes along with it; this entry's copy would stay in the Keychain for good.
                    // Both as they are now: it may have been changed while the link was checked.
                    source.username = item.record.username
                    source.password = Keychain.get(account: Keychain.downloadAccount(id))
                    Keychain.delete(account: Keychain.downloadAccount(id))
                    self.continueDownload(existing, with: record.url, probe: probe, from: source)
                    return
                }
                if let probe, !self.keepSeparate.contains(id), probe.totalBytes > 0,
                   let twin = self.items.first(where: { other in
                       other.id != id && (other.record.status.isRunning || other.record.status == .queued)
                           && other.record.totalBytes == probe.totalBytes
                           && LinkRefresh.sameFileName(other.record.fileName, probe.fileName)
                   }) {
                    // The same file is already on its way (often the same link sent twice): don't fetch it again.
                    self.launches[id] = nil
                    self.runIDs[id] = nil
                    self.items.removeAll { $0.id == id }
                    Keychain.delete(account: Keychain.downloadAccount(id))
                    DownloadToast.show(fileName: twin.record.fileName, size: twin.record.totalBytes, title: "Already downloading in Nidestream")
                    self.pump()
                    self.save()
                    return
                }
                if let probe { self.apply(probe, to: item) }
                // Off the main thread: a USB drive can take seconds to answer. Pausing meanwhile cancels this task.
                let target = item.record
                let taken = self.reservedNames(in: target.directory, excluding: id)
                let name = try await Task.detached(priority: .userInitiated) { try Self.prepareDestination(target, taken: taken) }.value
                try Task.checkCancellation()
                guard self.runIDs[id] == runID, self.item(id) != nil else { return }
                self.launches[id] = nil
                item.record.fileName = name
                let runner = self.makeRunner(for: item, runID: runID, headers: headers, credential: credential)
                self.runners[id] = runner
                runner.start()
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                // Paused or removed while the folder was being checked: that wins over the error.
                guard !Task.isCancelled, let self, self.runIDs[id] == runID, let item = self.item(id) else { return }
                self.launches[id] = nil
                self.runIDs[id] = nil
                item.record.status = .failed
                item.record.lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                Notifier.downloadFailed(item)
                self.pump()
                self.save()
            }
        }
    }

    private func apply(_ probe: ProbeResult, to item: DownloadItem) {
        if probe.isHLS {
            item.record.kind = .hls
            if item.record.autoName || (item.record.fileName as NSString).pathExtension.lowercased() == "m3u8" {
                rename(item, to: (item.record.fileName as NSString).deletingPathExtension + ".mp4")
            }
            return
        }
        item.record.totalBytes = probe.totalBytes
        item.record.resumable = probe.acceptsRanges && probe.totalBytes > 0
        item.record.etag = probe.etag
        item.record.lastModified = probe.lastModified
        item.record.mimeType = probe.mimeType
        item.record.segments = []
        if item.record.autoName, probe.fileName != item.record.fileName {
            let oldCategory = item.record.category
            let category = FileCategory.detect(fileName: probe.fileName, in: prefs.categories)
            if item.record.directory.standardizedFileURL == folder(for: oldCategory).standardizedFileURL {
                item.record.directory = folder(for: category)
            }
            item.record.category = category
            rename(item, to: probe.fileName)
        }
        item.record.autoName = false
    }

    private func rename(_ item: DownloadItem, to name: String) {
        item.record.fileName = FileUtils.uniqueName(HTTPHeaderParsing.sanitizeFileName(name), in: item.record.directory,
                                                    taken: reservedNames(in: item.record.directory, excluding: item.id), checkDisk: false)
    }

    /// Gets the folder ready before a download starts, failing early with the reason when the file
    /// can't be saved there, and returns the name to save under: a new download whose name is
    /// taken by a file already in the folder gets a " (1)" name. Runs off the main thread.
    nonisolated private static func prepareDestination(_ record: DownloadRecord, taken: Set<String>) throws -> String {
        if let drive = FileUtils.disconnectedVolume(for: record.directory) { throw DownloadError.driveNotConnected(drive) }
        // The drive may have been plugged in after the download was added, or the folder deleted since.
        try? FileManager.default.createDirectory(at: record.directory, withIntermediateDirectories: true)
        if (try? record.directory.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true {
            throw DownloadError.driveReadOnly
        }
        if record.totalBytes > 0 {
            // A stream's size is only an estimate until it's done, so the format limit is checked for plain files.
            if record.kind == .http, let limit = FileUtils.maximumFileSize(at: record.directory), record.totalBytes > limit {
                throw DownloadError.tooLargeForDrive(limit)
            }
            let needed = FileUtils.spaceNeeded(totalBytes: record.totalBytes, receivedBytes: record.receivedBytes, partFile: record.partURL)
            if let free = FileUtils.availableCapacity(at: record.directory), needed > free { throw DownloadError.notEnoughSpace }
        }
        // A download with progress keeps its name, which its part file is named after.
        guard record.receivedBytes == 0, FileManager.default.fileExists(atPath: record.fileURL.path) else { return record.fileName }
        return FileUtils.uniqueName(record.fileName, in: record.directory, taken: taken)
    }

    private func makeRunner(for item: DownloadItem, runID: UUID, headers: [String: String], credential: URLCredential?) -> DownloadRunner {
        let record = item.record
        let id = item.id
        var limiters = [limiter]
        if let perFile = record.speedLimitKBps, perFile > 0 { limiters.append(RateLimiter(bytesPerSecond: min(perFile, Preferences.largestKB) * 1024)) }
        let sink: @Sendable (RunnerEvent) -> Void = { [weak self] event in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(event, id: id, runID: runID) }
            }
        }
        switch record.kind {
        case .http:
            let job = HTTPJob(url: record.url, headers: headers, partURL: record.partURL, totalBytes: record.totalBytes,
                              resumable: record.resumable, segments: record.segments, maxConnections: record.maxConnections,
                              validator: record.validator, credential: credential, maxRetries: prefs.maxRetries,
                              timeout: TimeInterval(prefs.timeoutSeconds), proxy: prefs.proxy)
            return SegmentedDownloader(job: job, limiters: limiters, onEvent: sink)
        case .hls:
            let job = HLSJob(playlistURL: record.url, variantURL: record.hlsVariantURL, audioURL: record.hlsAudioURL,
                             headers: headers, workDirectory: record.hlsWorkDirectory, concurrency: min(16, record.maxConnections),
                             maxRetries: prefs.maxRetries, timeout: TimeInterval(prefs.timeoutSeconds), proxy: prefs.proxy,
                             ffmpegPath: prefs.remuxToMP4 ? FFmpeg.path : nil)
            return HLSDownloader(job: job, limiters: limiters, onEvent: sink)
        }
    }

    private func handle(_ event: RunnerEvent, id: UUID, runID: UUID) {
        guard runIDs[id] == runID, let item = item(id) else { return }
        switch event {
        case .progress(let progress):
            apply(progress, to: item)
            if item.record.status == .connecting { item.record.status = .downloading }
            if Date().timeIntervalSince(lastSave) > 5 { save() }
        case .preparing(let active):
            item.preparingSpace = active
        case .processing:
            item.record.status = .processing
            item.speed = 0
        case .finished(let result, let progress):
            apply(progress, to: item)
            runners[id] = nil
            runIDs[id] = nil
            item.speed = 0
            item.activeSegments = []
            item.preparingSpace = false
            item.liveSegments = nil
            switch result {
            case .completed(let outputs):
                finalize(item, outputs: outputs)
            case .stopped:
                keepSavedProgress(progress, in: item)
                if item.record.status.isRunning { item.record.status = .paused }
            case .failed(let message):
                keepSavedProgress(progress, in: item)
                item.record.status = .failed
                item.record.lastError = Self.explainFailure(message, record: item.record)
                Notifier.downloadFailed(item)
            }
            pump()
            save()
        }
    }

    /// After a stop or failure, counts only what's known to be on the drive (less, if it was unplugged).
    private func keepSavedProgress(_ progress: DownloadProgress, in item: DownloadItem) {
        guard let saved = progress.savedSegments, !saved.isEmpty else { return }
        item.record.receivedBytes = saved.reduce(0) { $0 + $1.received }
    }

    private func apply(_ progress: DownloadProgress, to item: DownloadItem) {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = item.lastTick {
            let elapsed = now - last.time
            if elapsed > 0.2 {
                let instant = max(0, Double(progress.receivedBytes - last.bytes) / elapsed)
                item.speed = item.speed == 0 ? instant : item.speed * 0.6 + instant * 0.4
                item.lastTick = (now, progress.receivedBytes)
            }
        } else {
            item.lastTick = (now, progress.receivedBytes)
        }
        item.report(receivedBytes: progress.receivedBytes, savedSegments: progress.savedSegments ?? progress.segments)
        // Set only when they change: it makes everything that shows the record draw again.
        if progress.totalBytes >= 0, progress.totalBytes != item.record.totalBytes { item.record.totalBytes = progress.totalBytes }
        if let segments = progress.segments { item.liveSegments = segments }
        // Only data known to be on the drive is kept for resuming.
        if progress.resumable != item.record.resumable { item.record.resumable = progress.resumable }
        if progress.activeSegments != item.activeSegments { item.activeSegments = progress.activeSegments }
        if let done = progress.partsDone, let total = progress.partsTotal, total > 0 { item.parts = (done, total) }
    }

    /// Moves the finished file into place off the main thread (a USB drive can take seconds to
    /// answer); the download shows "Saving…" meanwhile.
    private func finalize(_ item: DownloadItem, outputs: [URL]) {
        let record = item.record
        let taken = reservedNames(in: record.directory, excluding: item.id)
        item.record.status = .processing
        finalizing.insert(item.id)
        Task {
            let saved = await Task.detached(priority: .userInitiated) {
                Result { try Self.moveIntoPlace(record, outputs: outputs, taken: taken) }
            }.value
            finalizing.remove(item.id)
            switch saved {
            case .success(let file):
                item.record.fileName = file.name
                if let size = file.size {
                    item.record.totalBytes = size
                    item.record.receivedBytes = size
                }
                item.record.markCompleted()
                item.parts = nil
                Notifier.downloadFinished(item)
            case .failure(let error):
                item.record.status = .failed
                item.record.lastError = "Couldn't save the file: \(error.localizedDescription)"
            }
            pump()
            save()
        }
    }

    nonisolated private static func moveIntoPlace(_ record: DownloadRecord, outputs: [URL], taken: Set<String>) throws -> (name: String, size: Int64?) {
        let fm = FileManager.default
        var name = record.fileName
        if outputs.isEmpty {
            name = FileUtils.uniqueName(record.fileName, in: record.directory, taken: taken, checkPartFiles: false)
            try fm.moveItem(at: record.partURL, to: record.directory.appendingPathComponent(name))
        } else {
            let base = (record.fileName as NSString).deletingPathExtension
            for (index, output) in outputs.enumerated() {
                let desired = index == 0 ? "\(base).\(output.pathExtension)" : "\(base) (audio).\(output.pathExtension)"
                let unique = FileUtils.uniqueName(desired, in: record.directory, taken: taken, checkPartFiles: false)
                try fm.moveItem(at: output, to: record.directory.appendingPathComponent(unique))
                if index == 0 { name = unique }
            }
            try? fm.removeItem(at: record.hlsWorkDirectory)
        }
        let file = record.directory.appendingPathComponent(name)
        FileUtils.markAsDownloaded(file, from: record.url, referrer: record.referrer, agentName: "Nidestream")
        return (name, (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init))
    }

    /// Keeps the Mac (optionally) awake and the app out of App Nap while anything downloads.
    private func updateActivity() {
        let running = runningCount
        NSApp?.dockTile.badgeLabel = running > 0 ? String(running) : nil
        if running > 0, activity == nil {
            let options: ProcessInfo.ActivityOptions = prefs.preventSleep ? [.userInitiated, .idleSystemSleepDisabled] : [.userInitiatedAllowingIdleSystemSleep]
            activity = ProcessInfo.processInfo.beginActivity(options: options, reason: "Downloading files")
        } else if running == 0, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    func save() {
        guard !isPreview else { return }
        lastSave = Date()
        Persistence.saveDownloads(items.map(\.record))
    }
}
