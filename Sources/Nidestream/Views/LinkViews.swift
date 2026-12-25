import AppKit
import Mercury
import NidestreamCore
import SwiftUI

struct FoundLink: Identifiable, Hashable {
    let id = UUID()
    var url: URL
    var text: String?
    var type: String?
    var size: Int64?
    var selected = false

    var fileName: String {
        let name = url.lastPathComponent
        return name.isEmpty || name == "/" ? (url.host ?? url.absoluteString) : name
    }

    var ext: String { url.pathExtension.lowercased() }
    var isHLS: Bool { type == "hls" || ext == "m3u8" }
}

struct LinkContext {
    var referrer: String?
    var cookiesByHost: [String: String] = [:]
    var userAgent: String?
    var title: String
    var isMedia = false
}

/// Lets the user tick which of many links to download: "Download all links", site grabber, imports, media.
struct LinkPickerView: View {
    let context: LinkContext
    let close: () -> Void
    @State private var links: [FoundLink]
    @State private var filter = ""
    @State private var filesOnly: Bool
    @State private var directory: URL?

    init(links: [FoundLink], context: LinkContext, close: @escaping () -> Void) {
        self.context = context
        self.close = close
        let known = Set(SettingsStore.shared.prefs.categories.flatMap(\.extensions))
        let anyKnown = links.contains { known.contains($0.ext) || $0.isHLS }
        let prepared = links.map { link -> FoundLink in
            var link = link
            link.selected = context.isMedia ? false : (known.contains(link.ext) || link.isHLS || !anyKnown)
            return link
        }
        var initial = prepared
        if context.isMedia, let best = initial.indices.max(by: { Self.mediaScore(initial[$0]) < Self.mediaScore(initial[$1]) }) {
            initial[best].selected = true
        }
        _links = State(initialValue: initial)
        _filesOnly = State(initialValue: !context.isMedia && anyKnown)
    }

    private static func mediaScore(_ link: FoundLink) -> Int64 {
        link.isHLS && link.url.absoluteString.lowercased().contains("master") ? .max : (link.size ?? (link.isHLS ? 1 : 0))
    }

    private var visible: [FoundLink] {
        let known = Set(SettingsStore.shared.prefs.categories.flatMap(\.extensions))
        return links.filter { link in
            (!filesOnly || known.contains(link.ext) || link.isHLS)
                && (filter.isEmpty || link.url.absoluteString.localizedCaseInsensitiveContains(filter)
                    || (link.text?.localizedCaseInsensitiveContains(filter) ?? false))
        }
    }

    private var selectedCount: Int { links.filter(\.selected).count }

    var body: some View {
        DialogPage {
            HStack(spacing: 12) {
                IconTile(symbol: context.isMedia ? "film" : "link", colour: context.isMedia ? Hue.teal : Hue.blue, size: 28)
                if !context.title.isEmpty {
                    Text(context.title).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle).accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
                if !context.isMedia { Toggle("Files only", isOn: $filesOnly).toggleStyle(.checkbox).font(.system(size: 13)) }
                Menu("Select") {
                    Button("All Shown") { setSelection(true) }
                    Button("None") { setSelection(false) }
                    Divider()
                    ForEach(SettingsStore.shared.prefs.categories.filter { !$0.extensions.isEmpty }) { category in
                        Button(category.name) {
                            let extensions = Set(category.extensions)
                            for index in links.indices where extensions.contains(links[index].ext) { links[index].selected = true }
                        }
                    }
                }
                .fixedSize()
                BoxField(title: "Filter", prompt: "Filter by name or address", text: $filter).frame(width: 220)
            }
            table
                .background(Mercury.field, in: .rect(cornerRadius: 8, style: .continuous))
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Mercury.separator).allowsHitTesting(false) }
        } buttons: {
            Text("\(selectedCount) of \(links.count) selected").font(.system(size: 12)).monospacedDigit().foregroundStyle(Mercury.caption)
                .lineLimit(1)
            Menu(directory.map { "Save to \($0.lastPathComponent)" } ?? "Save to category folders") {
                Button("Category Folders") { directory = nil }
                Button("Choose Folder…") { if let chosen = FolderField.ask(startingAt: directory) { directory = chosen } }
            }
            .menuStyle(.button).buttonStyle(PillButtonStyle()).fixedSize()
            Spacer()
            Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            Button("Add to Queue") { submit(start: false) }.disabled(selectedCount == 0)
            Button("Download") { submit(start: true) }
                .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
                .disabled(selectedCount == 0)
        }
    }

    private var table: some View {
        Table(visible) {
            TableColumn("") { link in
                Toggle("", isOn: binding(for: link.id)).labelsHidden()
            }
            .width(22)
            TableColumn("Name") { link in
                HStack(spacing: 6) {
                    KindTile(fileName: link.isHLS ? "video.mp4" : link.fileName)
                    Text(link.fileName).lineLimit(1).truncationMode(.middle)
                }
            }
            .width(min: 140, ideal: 200)
            TableColumn("Type") { link in
                Text(link.isHLS ? "HLS stream" : (link.type ?? link.ext.uppercased())).foregroundStyle(.secondary)
            }
            .width(min: 50, ideal: 60)
            TableColumn("Size") { link in
                Text(link.size.map(Fmt.bytes) ?? "").foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 50, ideal: 60)
            TableColumn("Text") { link in Text(link.text ?? "").foregroundStyle(.secondary).lineLimit(1) }
                .width(min: 60, ideal: 70)
            TableColumn("Address") { link in
                Text(link.url.absoluteString).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 140, ideal: 170)
        }
        .scrollContentBackground(.hidden)
        .alternatingRowBackgrounds(.disabled)
        .frame(minHeight: 220)
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding(get: { links.first { $0.id == id }?.selected ?? false },
                set: { value in
                    if let index = links.firstIndex(where: { $0.id == id }) { links[index].selected = value }
                })
    }

    private func setSelection(_ value: Bool) {
        let shown = Set(visible.map(\.id))
        for index in links.indices where shown.contains(links[index].id) || !value { links[index].selected = value }
    }

    private func submit(start: Bool) {
        for link in links where link.selected {
            var new = NewDownload(url: link.url)
            new.referrer = context.referrer
            new.cookies = link.url.host.flatMap { context.cookiesByHost[$0] }
            new.userAgent = context.userAgent
            new.directory = directory
            new.note = link.text ?? context.title
            new.totalBytes = link.size
            if link.isHLS {
                new.kind = .hls
                let title = context.title.isEmpty ? (link.url.deletingPathExtension().lastPathComponent) : context.title
                new.fileName = HTTPHeaderParsing.sanitizeFileName(title) + ".mp4"
            }
            DownloadManager.shared.add(new, start: start)
        }
        close()
    }
}

struct BatchDownloadView: View {
    let close: () -> Void
    @State private var template = ""
    @State private var useLetters = false
    @State private var fromNumber = 1
    @State private var toNumber = 10
    @State private var width = 0
    @State private var fromLetter = "a"
    @State private var toLetter = "z"

    private var urls: [String] {
        let range: BatchPattern.Range
        if useLetters {
            guard let from = fromLetter.first, let to = toLetter.first else { return [] }
            range = .letters(from: from, to: to)
        } else {
            range = .numbers(from: fromNumber, to: toNumber, width: width)
        }
        return BatchPattern.expand(template, range: range, limit: 5000)
            .filter { URL(string: $0)?.scheme.map { ["http", "https"].contains($0.lowercased()) } ?? false }
    }

    var body: some View {
        DialogPage(width: 500) {
            DialogHeader(symbol: "square.stack.3d.down.right", colour: Hue.indigo, title: "Download a numbered series of files") {
                Text(verbatim: "Put * where the number or letter goes: https://example.com/img*.jpg")
            }
            DialogForm {
                FormLine("Address") { BoxField(title: "Address", prompt: "https://example.com/file*.zip", text: $template) }
                FormLine("Replace * with") {
                    Picker("Replace * with", selection: $useLetters) {
                        Text("Numbers").tag(false)
                        Text("Letters").tag(true)
                    }
                    .pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden()
                }
                FormLine("From") {
                    HStack(spacing: 8) {
                        if useLetters {
                            BoxField(title: "From", text: $fromLetter).frame(width: 44)
                            Text("to").foregroundStyle(Mercury.caption)
                            BoxField(title: "To", text: $toLetter).frame(width: 44)
                        } else {
                            NumberField(title: "From", value: $fromNumber)
                            Text("to").foregroundStyle(Mercury.caption)
                            NumberField(title: "To", value: $toNumber)
                        }
                    }
                }
                if !useLetters {
                    FormLine("Digits") {
                        HStack(spacing: 8) {
                            StepField(title: "Digits", value: $width, range: 0...8)
                            Text(width == 0 ? "As many as needed" : "Like \(String(repeating: "0", count: width - 1))1").foregroundStyle(Mercury.caption)
                        }
                    }
                }
            }
            if let first = urls.first, template.contains("*") {
                CardBox(title: "\(urls.count) files") {
                    CardPadding { Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
                        InfoLine(title: "First", value: first)
                        if urls.count > 1, let last = urls.last { InfoLine(title: "Last", value: last) }
                    } }
                }
            }
        } buttons: {
            Spacer()
            Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            Button("Review Links…") {
                WindowPresenter.showLinkPicker(urls.compactMap(URL.init(string:)).map { FoundLink(url: $0) },
                                               context: LinkContext(title: "Batch download"))
                close()
            }
            .disabled(urls.isEmpty || !template.contains("*"))
            Button("Add to Queue") { add(start: false) }
                .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
                .disabled(urls.isEmpty || !template.contains("*"))
        }
    }

    private func add(start: Bool) {
        for address in urls {
            if let url = URL(string: address) { DownloadManager.shared.add(NewDownload(url: url), start: start) }
        }
        close()
    }
}

/// IDM's Site Grabber: crawl a site to a chosen depth and collect files of chosen types.
struct GrabberView: View {
    let close: () -> Void
    @State private var address = ""
    @State private var depth = 1
    @State private var sameHost = true
    @State private var selectedCategories: Set<String> = ["compressed", "documents", "music", "programs", "video"]
    @State private var includeImages = false
    @State private var extraExtensions = ""
    @State private var status = ""
    @State private var scanning = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        DialogPage(width: 500) {
            DialogHeader(symbol: "globe", colour: Hue.teal, title: "Find files on a website") {
                Text("Nidestream reads the page, follows its links and lists the files it finds.")
            }
            DialogForm {
                FormLine("Start page") { BoxField(title: "Start page", prompt: "https://example.com/downloads/", text: $address) }
                FormLine("Follow links") {
                    HStack(spacing: 8) {
                        StepField(title: "Follow links", value: $depth, range: 0...4)
                        Text(depth == 0 ? "This page only" : "level\(depth == 1 ? "" : "s") deep").foregroundStyle(Mercury.caption)
                    }
                }
                FormLine("") { CheckRow(title: "Stay on the same site", isOn: $sameHost) }
            }
            CardBox(title: "File types") { CardPadding {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 8) {
                    ForEach(SettingsStore.shared.prefs.categories.filter { !$0.extensions.isEmpty }) { category in
                        CheckRow(title: category.name, isOn: Binding(get: { selectedCategories.contains(category.id) },
                                                                     set: { if $0 { selectedCategories.insert(category.id) } else { selectedCategories.remove(category.id) } }))
                    }
                    CheckRow(title: "Images", isOn: $includeImages)
                }
                DialogForm { FormLine("Others") { BoxField(title: "Others", prompt: "srt, torrent", text: $extraExtensions) } }
            } }
        } buttons: {
            if scanning { ProgressView().controlSize(.small) }
            Text(status).font(.system(size: 12)).monospacedDigit().foregroundStyle(Mercury.caption)
            Spacer()
            Button("Cancel") {
                task?.cancel()
                close()
            }
            .keyboardShortcut(.cancelAction)
            Button(scanning ? "Scanning…" : "Scan") { scan() }
                .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
                .disabled(scanning || URL(string: address)?.host == nil)
        }
    }

    private var extensions: Set<String> {
        var result = Set(SettingsStore.shared.prefs.categories.filter { selectedCategories.contains($0.id) }.flatMap(\.extensions))
        if includeImages { result.formUnion(["jpg", "jpeg", "png", "gif", "webp", "heic", "tiff", "bmp", "svg"]) }
        for item in extraExtensions.split(whereSeparator: { $0 == "," || $0 == " " }) {
            result.insert(item.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased())
        }
        result.remove("")
        result.remove("m3u8")
        return result
    }

    private func scan() {
        guard let start = URL(string: address.trimmingCharacters(in: .whitespaces)), start.host != nil else { return }
        scanning = true
        status = "Starting…"
        let options = CrawlOptions(startURL: start, depth: depth, sameHost: sameHost, extensions: extensions,
                                   headers: ["User-Agent": SettingsStore.shared.prefs.userAgent])
        task = Task {
            let found = await SiteCrawler.crawl(options) { pages, files in
                Task { @MainActor in status = "Scanned \(pages) page\(pages == 1 ? "" : "s"), found \(files) file\(files == 1 ? "" : "s")" }
            }
            scanning = false
            guard !Task.isCancelled else { return }
            if found.isEmpty {
                status = "No matching files found."
            } else {
                WindowPresenter.showLinkPicker(found.map { FoundLink(url: $0.url, text: $0.text) },
                                               context: LinkContext(referrer: start.absoluteString, title: "Files on \(start.host ?? "site")"))
                close()
            }
        }
    }
}

struct CountdownView: View {
    let action: PostQueueAction
    let close: () -> Void
    @State private var remaining = 30

    var body: some View {
        DialogPage(width: 380) {
            DialogHeader(symbol: "checkmark", colour: Hue.green, title: "The queue has finished") {
                Text("Nidestream will \(verb) in \(remaining) second\(remaining == 1 ? "" : "s").").monospacedDigit()
            }
        } buttons: {
            Spacer()
            Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            Button(buttonTitle) {
                close()
                Scheduler.perform(action)
            }
            .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
        }
        .task {
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                remaining -= 1
            }
            close()
            Scheduler.perform(action)
        }
    }

    private var buttonTitle: String {
        switch action {
        case .nothing: return "Close"
        case .quit: return "Quit Now"
        case .sleep: return "Sleep Now"
        case .shutDown: return "Shut Down Now"
        }
    }

    private var verb: String {
        switch action {
        case .nothing: return "do nothing"
        case .quit: return "quit"
        case .sleep: return "put your Mac to sleep"
        case .shutDown: return "shut down your Mac"
        }
    }
}
