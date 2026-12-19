import AppKit
import CryptoKit
import NidestreamCore
import SwiftUI

/// What is picked in the list: everything about one download, or what can be done with several.
struct DetailsColumn: View {
    private var ui: UIState { .shared }

    var body: some View {
        let items = ui.selectedItems
        if items.count == 1 {
            DownloadDetails(item: items[0]).id(items[0].id)
        } else if items.isEmpty {
            CardSection { NoteRow(text: "Select a download to see its details.") }
            CardSection(title: "Many at once") {
                OpenRow(title: "Batch Download…", symbol: "square.stack.3d.down.right.fill", colour: .indigo) { WindowPresenter.showBatch() }
                RowSeparator(leading: 56)
                OpenRow(title: "Site Grabber…", symbol: "globe", colour: .teal) { WindowPresenter.showGrabber() }
                RowSeparator(leading: 56)
                OpenRow(title: "Import Links…", symbol: "doc.text.fill", colour: .gray) { Actions.importLinks() }
            }
        } else {
            several(items)
        }
    }

    private func several(_ items: [DownloadItem]) -> some View {
        let size = items.reduce(Int64(0)) { $0 + max(0, $1.record.totalBytes) }
        let canResume = items.contains { [.paused, .failed, .queued].contains($0.record.status) }
        let canPause = items.contains { $0.record.status.isRunning || $0.record.status == .queued }
        return CardSection(title: "\(items.count) downloads · \(Fmt.bytes(size))") {
            if canResume {
                ActionRow(title: "Resume", symbol: "play.circle") { Actions.resume(ui.selection) }
                RowSeparator()
            }
            if canPause {
                ActionRow(title: "Pause", symbol: "pause.circle") { Actions.pause(ui.selection) }
                RowSeparator()
            }
            PlainRow(title: "Show in Finder") { Actions.reveal(ui.selection) }
            RowSeparator()
            PlainRow(title: "Copy Addresses") { Actions.copyAddresses(ui.selection) }
            RowSeparator()
            PlainRow(title: "Remove…", isDestructive: true) { Actions.remove(ui.selection) }
        }
    }
}

private struct DownloadDetails: View {
    let item: DownloadItem
    @State private var checksum: String?
    @State private var hashing = false
    @State private var editingAddress = false
    @State private var newAddress = ""
    @State private var checkingAddress = false
    @State private var addressProblem: String?
    @State private var showLogin = false
    @State private var username = ""
    @State private var password = ""

    private var record: DownloadRecord { item.record }

    var body: some View {
        summary
        actions
        information
        if record.kind == .http, record.status != .completed, record.segments.count > 1 { connections }
    }

    private var summary: some View {
        CardSection {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    FileIcon(fileName: record.fileName, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(record.fileName).font(.system(size: 17, weight: .bold)).textSelection(.enabled).lineLimit(3)
                        Text(record.url.host ?? record.url.absoluteString).font(.system(size: 13)).foregroundStyle(Mercury.caption)
                    }
                }
                if record.kind == .http {
                    SegmentMap(segments: item.liveSegments ?? record.segments, total: record.totalBytes, active: Set(item.activeSegments),
                               complete: record.status == .completed)
                } else {
                    ProgressView(value: item.progress).progressViewStyle(.linear)
                }
                HStack {
                    Text(progressText)
                    Spacer()
                    Text(stateText)
                }
                .font(.system(size: 13)).monospacedDigit().foregroundStyle(Mercury.caption)
                if record.status == .failed, let error = record.lastError {
                    Text(error).font(.system(size: 13)).foregroundStyle(Mercury.danger).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $editingAddress) { addressSheet }
        .sheet(isPresented: $showLogin) { loginSheet }
    }

    private var stateText: String {
        guard record.status == .downloading else { return item.statusText }
        return [Fmt.speed(item.speed), item.eta.map { Fmt.duration($0) + " left" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var progressText: String {
        if record.status == .completed { return Fmt.bytes(record.totalBytes) }
        if record.totalBytes > 0 {
            let percent = Int((Double(record.receivedBytes) / Double(record.totalBytes) * 100).rounded(.down))
            return "\(Fmt.bytes(record.receivedBytes)) of \(record.kind == .hls ? "~" : "")\(Fmt.bytes(record.totalBytes)) (\(percent)%)"
        }
        return record.receivedBytes > 0 ? Fmt.bytes(record.receivedBytes) : "Not started"
    }

    private var actions: some View {
        CardSection {
            switch record.status {
            case .completed:
                ActionRow(title: "Open", symbol: "arrow.up.forward.circle") { NSWorkspace.shared.open(record.fileURL) }
            case .paused, .queued:
                ActionRow(title: "Resume", symbol: "play.circle") { DownloadManager.shared.resume([item]) }
            case .failed:
                ActionRow(title: "Try Again", symbol: "arrow.clockwise.circle") { DownloadManager.shared.resume([item]) }
            default:
                ActionRow(title: "Pause", symbol: "pause.circle") { DownloadManager.shared.pause([item]) }
            }
            row("Show in Finder") { Actions.reveal([item.id]) }
            row("Copy Address") { Actions.copyAddresses([item.id]) }
            if record.status != .completed {
                row("Change Address…", action: beginAddressChange)
                row("Login…") {
                    username = record.username ?? ""
                    password = ""
                    showLogin = true
                }
            }
            row(record.status == .completed ? "Download Again" : "Restart") { DownloadManager.shared.restart([item]) }
            row("Remove…", isDestructive: true) { Actions.remove([item.id]) }
        }
    }

    @ViewBuilder private func row(_ title: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        RowSeparator()
        PlainRow(title: title, isDestructive: isDestructive, action: action)
    }

    private var information: some View {
        CardSection(title: "About") {
            VStack(alignment: .leading, spacing: 0) {
                InfoRow(title: "Size", value: record.totalBytes >= 0 ? Fmt.bytes(record.totalBytes) : "Unknown")
                InfoRow(title: "Can resume", value: record.kind == .hls ? "Yes, by segment" : (record.resumable ? "Yes" : "No"))
                if record.status.isRunning, record.kind == .http {
                    InfoRow(title: "Connections", value: "\(item.activeSegments.count) of \(record.maxConnections)")
                }
                if let parts = item.parts { InfoRow(title: "Segments", value: "\(parts.done) of \(parts.total)") }
                InfoRow(title: "Saved in", value: record.directory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                InfoRow(title: "Address", value: record.url.absoluteString)
                if let referrer = record.referrer, !referrer.isEmpty { InfoRow(title: "Referrer", value: referrer) }
                if let note = record.note, !note.isEmpty { InfoRow(title: "From page", value: note) }
                if let mime = record.mimeType { InfoRow(title: "Type", value: mime) }
                InfoRow(title: "Added", value: record.dateAdded.formatted(date: .abbreviated, time: .shortened))
                if let completed = record.dateCompleted {
                    InfoRow(title: "Finished", value: completed.formatted(date: .abbreviated, time: .shortened))
                }
                if let checksum { InfoRow(title: "SHA-256", value: checksum) }
            }
            .padding(.vertical, 9)
            if record.status == .completed, checksum == nil {
                RowSeparator()
                ActionRow(title: hashing ? "Calculating…" : "Calculate SHA-256", symbol: "number.circle", action: computeChecksum)
                    .disabled(hashing)
            }
        }
    }

    private var connections: some View {
        CardSection(title: "Connections") {
            VStack(spacing: 0) {
                ForEach(record.segments) { segment in
                    let isActive = item.activeSegments.contains(segment.id)
                    HStack(spacing: 10) {
                        Image(systemName: isActive ? "circle.fill" : segment.isComplete ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 9)).foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Mercury.caption)).frame(width: 12)
                        Text("\(segment.id + 1)")
                        Spacer()
                        Text("\(Fmt.bytes(segment.received)) of \(Fmt.bytes(segment.length ?? 0))").foregroundStyle(Mercury.caption)
                    }
                    .font(.system(size: 13)).monospacedDigit()
                    .padding(.vertical, 5).padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 9)
        }
    }

    private func beginAddressChange() {
        newAddress = record.url.absoluteString
        addressProblem = nil
        editingAddress = true
    }

    private var addressSheet: some View {
        DialogPage(width: 460) {
            CardSection(title: "Change address",
                        footer: "Paste a fresh link to the same file, for example after the old one expired. Nidestream checks it and continues from \(Int(item.progress * 100))%.") {
                FieldRow(title: "Address", prompt: "https://example.com/file.zip", text: $newAddress)
                    .onChange(of: newAddress) { addressProblem = nil }
            }
            if let addressProblem {
                Text(addressProblem).font(.system(size: 13)).foregroundStyle(Mercury.danger)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
            }
        } buttons: {
            if checkingAddress {
                ProgressView().controlSize(.small)
                Text("Checking link…").font(.system(size: 13)).foregroundStyle(Mercury.caption)
            }
            Spacer()
            Button("Cancel") { editingAddress = false }.keyboardShortcut(.cancelAction)
            Button("Continue with This Link") { saveAddress() }
                .buttonStyle(GlassButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
                .disabled(checkingAddress)
        }
        .padding(.top, 8).background { Mercury.page }.windowEdge()
    }

    private func saveAddress() {
        guard let url = URL(string: newAddress.trimmingCharacters(in: .whitespaces)),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {
            addressProblem = "Enter a web address starting with http:// or https://."
            return
        }
        checkingAddress = true
        Task {
            let result = await DownloadManager.shared.changeAddress(item, to: url)
            checkingAddress = false
            switch result {
            case .continued, .replaced:
                editingAddress = false
            case .rejected(let reason):
                addressProblem = reason
            }
        }
    }

    private var loginSheet: some View {
        DialogPage(width: 400) {
            CardSection(title: "Login for \(record.url.host ?? "server")", footer: "The password is kept in your Keychain.") {
                FieldRow(title: "Username", text: $username)
                RowSeparator()
                FieldRow(title: "Password", text: $password, isSecure: true)
            }
        } buttons: {
            Spacer()
            Button("Cancel") { showLogin = false }.keyboardShortcut(.cancelAction)
            Button("Save and Resume") {
                DownloadManager.shared.setPassword(password, username: username, for: item)
                DownloadManager.shared.resume([item])
                showLogin = false
            }
            .buttonStyle(GlassButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
        }
        .padding(.top, 8).background { Mercury.page }.windowEdge()
    }

    private func computeChecksum() {
        hashing = true
        let url = record.fileURL
        Task.detached(priority: .userInitiated) {
            let result: String = {
                guard let handle = try? FileHandle(forReadingFrom: url) else { return "Couldn't read the file." }
                defer { try? handle.close() }
                var hasher = SHA256()
                while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
                return hasher.finalize().map { String(format: "%02x", $0) }.joined()
            }()
            await MainActor.run {
                checksum = result
                hashing = false
            }
        }
    }
}

/// IDM-style bar showing which parts of the file have arrived and where each connection is working.
struct SegmentMap: View {
    let segments: [Segment]
    let total: Int64
    let active: Set<Int>
    let complete: Bool

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(Mercury.separator))
            if complete {
                context.fill(Path(bounds), with: .color(.green))
                return
            }
            guard total > 0 else { return }
            let scale = size.width / CGFloat(total)
            for segment in segments {
                let x = CGFloat(segment.start) * scale
                let width = CGFloat(segment.received) * scale
                let isActive = active.contains(segment.id)
                if width > 0 {
                    context.fill(Path(CGRect(x: x, y: 0, width: max(1, width), height: size.height)),
                                 with: .color(Mercury.accent.opacity(isActive ? 1 : 0.7)))
                }
                if isActive {
                    context.fill(Path(CGRect(x: x + width - 1, y: 0, width: 2, height: size.height)), with: .color(.white.opacity(0.9)))
                }
                if segment.start > 0 {
                    context.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)), with: .color(.primary.opacity(0.35)))
                }
            }
        }
        .frame(height: 12)
        .clipShape(.capsule)
        .accessibilityLabel("Download progress by connection")
    }
}
