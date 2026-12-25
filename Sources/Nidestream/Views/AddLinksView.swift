import AppKit
import Mercury
import SwiftUI

/// "Add Links": paste one or many links (or a block of text containing them) and download them.
struct AddLinksView: View {
    let close: () -> Void
    @State private var text: String

    init(close: @escaping () -> Void, initialText: String? = nil) {
        self.close = close
        var start = initialText ?? ""
        // Like the single-link dialog, start with whatever links are on the clipboard.
        if initialText == nil, let clip = NSPasteboard.general.string(forType: .string), !LinkParsing.webLinks(in: clip).isEmpty {
            start = clip.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        }
        _text = State(initialValue: start)
    }

    private var links: [URL] { LinkParsing.webLinks(in: text) }

    var body: some View {
        DialogPage(width: 520) {
            VStack(alignment: .leading, spacing: 14) {
                DialogHeader(symbol: "link", colour: Hue.blue, title: "Add links") { Text("Paste one or more, or any text with links in it.") }
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $text)
                        .font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden)
                    if text.isEmpty {
                        Text("https://example.com/file.zip\nhttps://example.com/video.mp4")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Mercury.caption)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .padding(.vertical, 9).padding(.horizontal, 5)
                .frame(height: 180)
                .background(Mercury.field, in: .rect(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Mercury.fieldEdge) }
            }
        } buttons: {
            Text(links.isEmpty ? "No links yet" : "\(links.count) link\(links.count == 1 ? "" : "s")")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Mercury.caption)
            Spacer()
            Button("Cancel", action: close).keyboardShortcut(.cancelAction)
            Button("Continue", action: submit)
                .buttonStyle(PillButtonStyle(isMain: true)).keyboardShortcut(.defaultAction)
                .disabled(links.isEmpty)
        }
    }

    private func submit() {
        let found = links
        guard !found.isEmpty else { return }
        if found.count == 1 {
            WindowPresenter.showAdd(NewDownload(url: found[0]))
        } else {
            WindowPresenter.showLinkPicker(found.map { FoundLink(url: $0) }, context: LinkContext(title: "\(found.count) pasted links"))
        }
        close()
    }
}

enum LinkParsing {
    /// Every http(s) link in `text`, in order, without duplicates.
    static func webLinks(in text: String) -> [URL] {
        guard !text.isEmpty, let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var seen = Set<String>()
        var result: [URL] = []
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else { continue }
            if seen.insert(url.absoluteString).inserted { result.append(url) }
        }
        return result
    }
}
