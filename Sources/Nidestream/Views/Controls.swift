import AppKit
import Mercury
import SwiftUI

// What Settings and the dialogs are made of: headings over a thin line, cards, switches, boxed fields and small buttons, at
// the sizes of any other Mac app.

// MARK: - Cards

/// A bold heading with a line about it, over a card. Rows go in as they are; put anything else in `CardPadding`.
struct CardBox<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                if let note { Note(note) }
            }
            .padding(.horizontal, 2)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Mercury.card, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Mercury.separator).allowsHitTesting(false) }
        }
    }
}

/// Room around something in a card that isn’t a row.
struct CardPadding<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The line between two rows of a card. It starts under the text.
struct CardLine: View {
    var body: some View { Mercury.separator.frame(height: 1).padding(.leading, 47) }
}

// MARK: - Settings

/// A heading over a thin line, the controls that belong to it, and a note under them.
struct ControlGroupBox<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Mercury.separator.frame(height: 1)
            }
            content
            if let note { Note(note) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A title with its control at the end of the line.
struct SettingLine<Control: View>: View {
    let title: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 13))
            Spacer(minLength: 12)
            control
        }
        .frame(minHeight: 28)
    }
}

/// Something that is on or off. On macOS 26 and later the knob of the switch is a drop of glass.
struct SwitchLine: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        SettingLine(title: title) { Toggle(title, isOn: $isOn).toggleStyle(.switch).tint(.green).labelsHidden() }
    }
}

/// A line or two of explanation.
struct Note: View {
    let text: String
    var isProblem = false

    init(_ text: String, isProblem: Bool = false) {
        self.text = text
        self.isProblem = isProblem
    }

    var body: some View {
        Text(text).font(.system(size: 11)).foregroundStyle(isProblem ? Mercury.danger : Mercury.caption)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A checkbox. Say what happens when it is on.
struct CheckRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn).toggleStyle(.checkbox).font(.system(size: 13))
    }
}

// MARK: - Fields

/// The outline every field shares. It turns to the accent while the field is being typed in.
private struct FieldBox: ViewModifier {
    let isFocused: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        content
            .textFieldStyle(.plain).font(.system(size: 13)).labelsHidden()
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background { shape.fill(Mercury.field) }
            .overlay { shape.strokeBorder(isFocused ? Mercury.accent : Mercury.fieldEdge, lineWidth: isFocused ? 1.5 : 1) }
            .opacity(isEnabled ? 1 : 0.45)
    }
}

struct BoxField: View {
    let title: String
    var prompt = ""
    @Binding var text: String
    var isSecure = false
    /// More than one lets the field grow with its text.
    var lines = 1
    /// Called when typing starts and ends.
    var editing: (Bool) -> Void = { _ in }
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isSecure {
                SecureField(title, text: $text, prompt: Text(prompt))
            } else if lines > 1 {
                TextField(title, text: $text, prompt: Text(prompt), axis: .vertical).lineLimit(1...lines)
            } else {
                TextField(title, text: $text, prompt: Text(prompt))
            }
        }
        .focused($isFocused)
        .modifier(FieldBox(isFocused: isFocused))
        .onChange(of: isFocused) { _, isFocused in editing(isFocused) }
    }
}

/// A whole number. What is typed counts as soon as it is within the range, and is put right when the field is left.
struct NumberField: View {
    let title: String
    @Binding var value: Int
    var range = 0...Int.max
    var width: CGFloat = 76
    @State private var draft: Int?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(title, value: $draft, format: .number.grouping(.never))
            .monospacedDigit().multilineTextAlignment(.trailing)
            .focused($isFocused)
            .modifier(FieldBox(isFocused: isFocused))
            .frame(width: width)
            .onChange(of: value, initial: true) { _, new in if draft != new { draft = new } }
            .onChange(of: draft) { _, new in if let new, range.contains(new), new != value { value = new } }
            .onChange(of: isFocused) { _, isFocused in
                guard !isFocused else { return }
                value = min(max(draft ?? value, range.lowerBound), range.upperBound)
                draft = value
            }
    }
}

/// A number to type or step through.
struct StepField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    var unit = ""

    var body: some View {
        HStack(spacing: 6) {
            NumberField(title: title, value: $value, range: range, width: 56)
            Stepper(title, value: $value, in: range, step: step).labelsHidden()
            if !unit.isEmpty { Text(unit).font(.system(size: 13)).foregroundStyle(Mercury.caption) }
        }
    }
}

/// File extensions in one line: “zip rar 7z”. They are stored while typing, but the text is left as it was typed until the
/// field is left, or a new “docm” would vanish at “doc”.
struct ExtensionField: View {
    let title: String
    @Binding var extensions: [String]
    var lines = 6
    @State private var text = ""
    @State private var isEditing = false

    var body: some View {
        BoxField(title: title, prompt: "zip rar 7z", text: $text, lines: lines, editing: { isEditing = $0 })
            .onChange(of: extensions, initial: true) { _, new in if Self.parse(text) != new { text = new.joined(separator: " ") } }
            .onChange(of: text) { _, new in
                let parsed = Self.parse(new)
                if parsed != extensions { extensions = parsed }
            }
            .onChange(of: isEditing) { _, isEditing in if !isEditing { text = extensions.joined(separator: " ") } }
    }

    private static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == " " || $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

/// A folder in a box, with a button to choose another.
struct FolderField: View {
    let path: String
    var isPlaceholder = false
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.system(size: 12)).foregroundStyle(Mercury.caption).accessibilityHidden(true)
                Text(path.abbreviatingHome).foregroundStyle(isPlaceholder ? Mercury.caption : Mercury.label).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .modifier(FieldBox(isFocused: false))
            .help(path)
            Button("Choose…", action: choose)
        }
    }

    /// Asks for a folder. Nil when the user cancels.
    @MainActor static func ask(startingAt directory: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = directory
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension String {
    /// A path with the home folder written as ~.
    var abbreviatingHome: String { (self as NSString).abbreviatingWithTildeInPath }
}

// MARK: - Dialogs

/// Titles on the left, lined up at their right edge, and controls after them.
struct DialogForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 10) { content }
    }
}

struct FormLine<Control: View>: View {
    let title: String
    @ViewBuilder var control: Control

    init(_ title: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    var body: some View {
        GridRow {
            Text(title).font(.system(size: 13)).foregroundStyle(Mercury.caption).gridColumnAlignment(.trailing)
            control.font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A dialog’s content, with its buttons along the bottom.
struct DialogPage<Content: View, Buttons: View>: View {
    var width: CGFloat?
    /// For a dialog that can be taller than a small screen: the buttons stay in view and the rest scrolls.
    var scrolls = false
    /// Light at the top, as on the pages of the window.
    var glows = false
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if scrolls {
                ScrollView { VStack(alignment: .leading, spacing: 18) { content } }
                    .scrollBounceBehavior(.basedOnSize).scrollIndicatorsFlash(onAppear: true)
            } else {
                content
            }
            HStack(spacing: 8) { buttons }
        }
        .buttonStyle(PillButtonStyle())
        .padding(.horizontal, Theme.margin).padding(.top, 14).padding(.bottom, 16)
        .frame(width: width)
        .frame(maxHeight: scrolls ? Self.tallest : nil)
        .foregroundStyle(Mercury.label)
        .background(alignment: .top) { if glows { PageGlow().frame(height: 150).ignoresSafeArea() } }
        .background { Mercury.page.ignoresSafeArea() }
        .tint(Mercury.accent)
    }

    /// What fits on the smallest screen, less the title bar and a little air.
    private static var tallest: CGFloat {
        (NSScreen.screens.map(\.visibleFrame.height).min() ?? 800) - 60
    }
}

/// What a dialog is about: a coloured tile, a name, and a line under it.
struct DialogHeader<Detail: View>: View {
    let symbol: String
    let colour: Color
    let title: String
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, colour: colour, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(2).truncationMode(.middle).accessibilityAddTraits(.isHeader)
                detail.font(.system(size: 12)).foregroundStyle(Mercury.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Something to read and copy: a short title and its value.
struct InfoLine: View {
    let title: String
    let value: String
    var lines = 1

    var body: some View {
        GridRow {
            Text(title).foregroundStyle(Mercury.caption).gridColumnAlignment(.trailing)
            Text(value).monospacedDigit().textSelection(.enabled).lineLimit(lines).truncationMode(.middle).help(value)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}
