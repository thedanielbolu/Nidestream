import AppKit
import CryptoKit
import Mercury
import NidestreamCore
import SwiftUI

/// Everything about one download, in a sheet over the window.
struct DetailsSheet: View {
    let id: UUID
    let close: () -> Void

    var body: some View {
        if let item = DownloadManager.shared.item(id) {
            DownloadDetails(item: item, close: close).windowEdge().modifier(AllowsQuitting())
        } else {
            Color.clear.frame(width: 1, height: 1).onAppear(perform: close)   // it was removed meanwhile
        }
    }
}

/// A sheet otherwise stops the app from quitting, and with it the Mac from shutting down when the queue is done.
private struct AllowsQuitting: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.4, *) {
            content.background { Opener() }.presentationPreventsAppTermination(false)
        } else {
            content.background { Opener() }
        }
    }

    private struct Opener: NSViewRepresentable {
        final class Probe: NSView {
            override func viewDidMoveToWindow() { window?.preventsApplicationTerminationWhenModal = false }
        }

        func makeNSView(context: Context) -> Probe { Probe() }
        func updateNSView(_ view: Probe, context: Context) {}
    }
}

private struct DownloadDetails: View {
    let item: DownloadItem
    let close: () -> Void
    @State private var page = Page.overview
    @State private var checksum: String?
    @State private var hashing = false
    @State private var newAddress = ""
    @State private var checkingAddress = false
    @State private var addressProblem: String?
    @State private var username = ""
    @State private var password = ""
    @State private var hasPassword = false

    private enum Page { case overview, address, login }

    private var record: DownloadRecord { item.record }

    var body: some View {
        Group {
            switch page {
            case .overview: overview
            case .address: address
            case .login: login
            }
        }
        .onChange(of: record.dateCompleted) { checksum = nil }   // it was the old file’s
    }

    private var overview: some View {
        DialogPage(width: 580, glows: true) {
            HStack(spacing: 14) {
                IconTile(symbol: item.tile.symbol, colour: item.tile.colour, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(record.fileName).font(.system(size: 18, weight: .bold)).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                        .help(record.fileName).accessibilityAddTraits(.isHeader)
                    Text(record.url.host ?? record.url.absoluteString).font(.system(size: 13)).foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if record.kind == .http {
                    SegmentMap(segments: item.segments, total: record.totalBytes, active: Set(item.activeSegments),
                               complete: record.status == .completed)
                } else {
                    ProgressLine(value: item.progress, colour: record.status == .completed ? .green : Mercury.accent)
                }
                HStack {
                    Text(progressText)
                    Spacer()
                    Text(stateText)
                }
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Mercury.caption).lineLimit(1)
                if record.status == .failed, let error = record.lastError {
                    Text(error).font(.system(size: 12)).foregroundStyle(Mercury.danger).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            ScrollView { CardPadding { information } }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 250)
                .background(Mercury.card, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Mercury.separator).allowsHitTesting(false) }
        } buttons: {
            // What doesn't fit goes into a menu at the end.
            ViewThatFits(in: .horizontal) {
                ForEach((1...steps.count).reversed(), id: \.self) { buttons(shown: $0) }
            }
            Spacer(minLength: 8)
            Button("Done", action: close).buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
        }
        .onExitCommand(perform: close)
    }

    private var stateText: String {
        guard record.status == .downloading else { return item.statusText }
        return [Fmt.speed(item.speed), item.eta.map { Fmt.duration($0) + " left" } ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var progressText: String {
        if record.status == .completed { return Fmt.bytes(record.totalBytes) }
        if record.totalBytes > 0 {
            let percent = Int((Double(item.receivedBytes) / Double(record.totalBytes) * 100).rounded(.down))
            return "\(Fmt.bytes(item.receivedBytes)) of \(record.kind == .hls ? "~" : "")\(Fmt.bytes(record.totalBytes)) (\(percent)%)"
        }
        return item.receivedBytes > 0 ? Fmt.bytes(item.receivedBytes) : "Not started"
    }

    private struct Step: Identifiable {
        let title: String
        var help = ""
        var isDisabled = false
        let action: () -> Void

        var id: String { title }
    }

    /// What can be done with this download, the most useful first.
    private var steps: [Step] {
        let showInFinder = Step(title: "Show in Finder") { Actions.reveal([item.id]) }
        if record.status == .completed {
            return [Step(title: "Open") { NSWorkspace.shared.open(record.fileURL) }, showInFinder,
                    Step(title: hashing ? "Calculating…" : "Checksum", help: "Calculate the file’s SHA-256 checksum", isDisabled: hashing || checksum != nil, action: computeChecksum),
                    Step(title: "Download Again") { DownloadManager.shared.restart([item]) }]
        }
        return [Step(title: item.nextStep.title, action: item.nextStep.action),
                Step(title: "Change Address…", help: "Continue with a newer link to the same file") {
                    newAddress = record.url.absoluteString
                    addressProblem = nil
                    page = .address
                },
                Step(title: "Login…") {
                    username = record.username ?? ""
                    password = ""
                    hasPassword = Keychain.get(account: Keychain.downloadAccount(item.id)) != nil
                    page = .login
                },
                showInFinder]
    }

    private func buttons(shown: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(steps.prefix(shown)) { Button($0.title, action: $0.action).disabled($0.isDisabled).help($0.help) }
            if shown < steps.count {
                Menu("More", systemImage: "ellipsis") {
                    ForEach(steps.dropFirst(shown)) { Button($0.title, action: $0.action).disabled($0.isDisabled) }
                }
                .labelStyle(.iconOnly).menuStyle(.button).buttonStyle(PillButtonStyle()).menuIndicator(.hidden)
            }
        }
        .fixedSize()
    }

    private var information: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
            InfoLine(title: "Address", value: record.url.absoluteString, lines: 2)
            InfoLine(title: "Saved in", value: record.directory.path.abbreviatingHome)
            InfoLine(title: "Added", value: record.dateAdded.formatted(date: .abbreviated, time: .shortened))
            if let completed = record.dateCompleted {
                InfoLine(title: "Finished", value: completed.formatted(date: .abbreviated, time: .shortened))
            }
            InfoLine(title: "Can resume", value: record.kind == .hls ? "Yes, by segment" : (record.resumable ? "Yes" : "No"))
            if record.status.isRunning, record.kind == .http {
                InfoLine(title: "Connections", value: "\(item.activeSegments.count) of \(record.maxConnections)")
            }
            if let parts = item.parts { InfoLine(title: "Segments", value: "\(parts.done) of \(parts.total)") }
            if let referrer = record.referrer, !referrer.isEmpty { InfoLine(title: "Referrer", value: referrer) }
            if let note = record.note, !note.isEmpty { InfoLine(title: "From page", value: note) }
            if let mime = record.mimeType { InfoLine(title: "Type", value: mime) }
            if let checksum { InfoLine(title: "SHA-256", value: checksum, lines: 2) }
            if record.kind == .http, record.status != .completed, item.segments.count > 1 {
                ForEach(item.segments) { segment in
                    InfoLine(title: "Part \(segment.id + 1)", value: "\(Fmt.bytes(segment.received)) of \(Fmt.bytes(segment.length ?? 0))"
                             + (item.activeSegments.contains(segment.id) ? ", downloading" : segment.isComplete ? ", done" : ""))
                }
            }
        }
    }

    private var address: some View {
        DialogPage(width: 460) {
            DialogHeader(symbol: "link", colour: Hue.blue, title: "Change address") {
                Text("Paste a newer link to the same file, for example after the old one expired. Nidestream checks it and continues from \(Int(item.progress * 100))%.")
            }
            BoxField(title: "Address", prompt: "https://example.com/file.zip", text: $newAddress, lines: 4)
                .onChange(of: newAddress) { addressProblem = nil }
            if let addressProblem { Note(addressProblem, isProblem: true) }
        } buttons: {
            if checkingAddress {
                ProgressView().controlSize(.small)
                Text("Checking link…").font(.system(size: 12)).foregroundStyle(Mercury.caption)
            }
            Spacer()
            Button("Back") { page = .overview }.keyboardShortcut(.cancelAction)
            Button("Continue with This Link") { saveAddress() }
                .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
                .disabled(checkingAddress)
        }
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
                page = .overview
            case .rejected(let reason):
                addressProblem = reason
            }
        }
    }

    private var login: some View {
        DialogPage(width: 380) {
            DialogHeader(symbol: "key", colour: Hue.orange, title: "Login for \(record.url.host ?? "server")") {
                Text("The password is kept in your Keychain.")
            }
            DialogForm {
                FormLine("Username") { BoxField(title: "Username", text: $username) }
                FormLine("Password") { BoxField(title: "Password", prompt: hasPassword ? "Saved" : "", text: $password, isSecure: true) }
            }
        } buttons: {
            Spacer()
            Button("Back") { page = .overview }.keyboardShortcut(.cancelAction)
            Button("Save and Resume") {
                // Left empty, the saved password stays.
                if !(password.isEmpty && hasPassword && username == record.username) {
                    DownloadManager.shared.setPassword(password, username: username, for: item)
                }
                DownloadManager.shared.resume([item])
                page = .overview
            }
            .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
        }
    }

    private func computeChecksum() {
        hashing = true
        let url = record.fileURL, finished = record.dateCompleted
        Task.detached(priority: .userInitiated) {
            let result: String = {
                guard let handle = try? FileHandle(forReadingFrom: url) else { return "Couldn't read the file." }
                defer { try? handle.close() }
                var hasher = SHA256()
                while let chunk = try? handle.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
                return hasher.finalize().map { String(format: "%02x", $0) }.joined()
            }()
            await MainActor.run {
                if record.dateCompleted == finished { checksum = result }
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
            context.fill(Path(bounds), with: .color(Mercury.control))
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
        .frame(height: 10)
        .clipShape(.capsule)
        .accessibilityLabel("Download progress by connection")
    }
}
