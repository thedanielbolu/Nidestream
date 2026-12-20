import Foundation
import Observation
import NidestreamCore
import SwiftUI

/// Observable wrapper around a persisted record plus live transfer state.
@MainActor @Observable
final class DownloadItem: Identifiable {
    let id: UUID
    /// Everything that is saved. What reads it draws again when something in it changes, but not for every progress
    /// report: read `receivedBytes` and `segments` here for those. With thousands of downloads listed, that is the
    /// difference between one row drawing again and the whole window.
    var record: DownloadRecord {
        get {
            access(keyPath: \.record)
            return stored
        }
        set { withMutation(keyPath: \.record) { stored = newValue } }
    }
    @ObservationIgnored private var stored: DownloadRecord
    /// Counts progress reports.
    private var reports = 0
    /// Smoothed bytes per second.
    var speed: Double = 0
    var activeSegments: [Int] = []
    var parts: (done: Int, total: Int)?
    /// The file's space is being reserved on its drive, which takes a while on FAT32 drives.
    var preparingSpace = false
    /// The segments as the engine has them now, which can be ahead of the saved `record.segments`.
    var liveSegments: [Segment]?

    @ObservationIgnored var lastTick: (time: TimeInterval, bytes: Int64)?

    init(record: DownloadRecord) {
        id = record.id
        stored = record
    }

    var receivedBytes: Int64 {
        _ = reports
        return record.receivedBytes
    }

    var segments: [Segment] {
        _ = reports
        return liveSegments ?? record.segments
    }

    /// Takes in how far the download is.
    func report(receivedBytes: Int64, savedSegments: [Segment]?) {
        stored.receivedBytes = receivedBytes
        if let savedSegments { stored.segments = savedSegments }
        reports &+= 1
    }

    var status: DownloadStatus { record.status }

    var progress: Double {
        if record.status == .completed { return 1 }
        if let parts, parts.total > 0 { return Double(parts.done) / Double(parts.total) }
        guard record.totalBytes > 0 else { return 0 }
        return min(1, Double(receivedBytes) / Double(record.totalBytes))
    }

    var eta: TimeInterval? {
        guard record.status == .downloading, speed > 1, record.totalBytes > 0 else { return nil }
        return Double(max(0, record.totalBytes - receivedBytes)) / speed
    }

    /// The tile of its kind of file.
    var tile: (symbol: String, colour: Color) {
        let category = SettingsStore.shared.prefs.categories.first { $0.id == record.category }
        return (category?.symbol ?? "doc", FileCategory.colour(of: record.category))
    }

    /// Sort keys for the table.
    var statusRank: Int { DownloadStatus.allCases.firstIndex(of: record.status) ?? 0 }
    var etaRank: Double { eta ?? .greatestFiniteMagnitude }

    var statusText: String {
        switch record.status {
        case .queued: return record.startWhenPossible ? "Waiting" : "In the queue"
        case .connecting: return preparingSpace ? "Reserving space…" : "Connecting…"
        case .downloading:
            if let parts { return "Downloading \(parts.done)/\(parts.total)" }
            return "Downloading"
        case .paused: return "Paused"
        case .processing: return record.kind == .hls ? "Merging…" : "Saving…"
        case .completed: return "Finished"
        case .failed: return "Failed"
        }
    }

    var sizeText: String {
        if record.totalBytes < 0 { return receivedBytes > 0 ? Fmt.bytes(receivedBytes) : "—" }
        let size = Fmt.bytes(record.totalBytes)
        return record.kind == .hls && record.status != .completed ? "~" + size : size
    }
}

enum Fmt {
    static func bytes(_ count: Int64) -> String {
        count < 0 ? "—" : ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        bytesPerSecond < 1 ? "" : ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }

    private static let durationFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = [.day, .hour, .minute, .second]
        return formatter
    }()

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds < 60 * 60 * 24 * 30 else { return "∞" }
        return durationFormatter.string(from: max(1, seconds)) ?? ""
    }
}
