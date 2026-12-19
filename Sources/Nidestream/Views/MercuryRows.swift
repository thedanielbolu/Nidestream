import AppKit
import SwiftUI

// Rows and dialog pieces Nidestream needs beyond the ones in Mercury.swift, in the same style.

/// The layout every row shares: a title, and something at the end.
struct ValueLine<Trailing: View>: View {
    let title: String
    var symbol: String?
    var colour = Color.gray
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            if let symbol { IconTile(symbol: symbol, colour: colour) }
            Text(title).font(.system(size: 16, weight: .medium)).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 12)
            trailing.font(.system(size: 16)).foregroundStyle(Mercury.caption)
        }
        .padding(.vertical, 8).padding(.horizontal, 16)
        .frame(minHeight: Mercury.rowHeight)
    }
}

/// A row that opens something, with a chevron, and the current value before it.
struct OpenRow: View {
    let title: String
    var value = ""
    var symbol: String?
    var colour = Color.gray
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol { IconTile(symbol: symbol, colour: colour) }
                Text(title).font(.system(size: 16, weight: .medium)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 12)
                Text(value).font(.system(size: 16)).foregroundStyle(Mercury.caption).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Mercury.caption)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// A row that does something at once, in plain text.
struct PlainRow: View {
    let title: String
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .medium)).foregroundStyle(isDestructive ? Mercury.danger : Mercury.label)
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// A row with text to fill in. It starts at the end of the row and grows towards the title.
struct FieldRow: View {
    let title: String
    var prompt = ""
    @Binding var text: String
    var isSecure = false

    var body: some View {
        ValueLine(title: title) {
            Group {
                if isSecure {
                    SecureField(title, text: $text, prompt: Text(prompt))
                } else {
                    TextField(title, text: $text, prompt: Text(prompt))
                }
            }
            .textFieldStyle(.plain).labelsHidden().multilineTextAlignment(.trailing)
            .foregroundStyle(Mercury.label)
        }
    }
}

/// Longer text under its title, on as many lines as it needs.
struct TextBlockRow: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 16, weight: .medium))
            TextField(title, text: $text, axis: .vertical)
                .textFieldStyle(.plain).labelsHidden().lineLimit(1...8)
                .font(.system(size: 13)).foregroundStyle(Mercury.caption)
        }
        .padding(.vertical, 10).padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct NumberRow: View {
    let title: String
    @Binding var value: Int

    var body: some View {
        ValueLine(title: title) {
            TextField(title, value: $value, format: .number.grouping(.never))
                .textFieldStyle(.plain).labelsHidden().multilineTextAlignment(.trailing)
                .foregroundStyle(Mercury.label).frame(maxWidth: 120)
        }
    }
}

struct StepperRow: View {
    let title: String
    /// The value in words, or the number itself when nil.
    var shown: String?
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    var body: some View {
        ValueLine(title: title) {
            HStack(spacing: 10) {
                Text(shown ?? "\(value)").monospacedDigit()
                Stepper(title, value: $value, in: range, step: step).labelsHidden()
            }
        }
    }
}

/// A row with a menu of choices.
struct PickerRow<Value: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder var options: Options

    var body: some View {
        ValueLine(title: title) {
            Picker(title, selection: $selection) { options }.labelsHidden().buttonStyle(.borderless).fixedSize()
        }
    }
}

/// Something to read and copy: a short title over its value.
struct InfoRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).font(.system(size: 13)).foregroundStyle(Mercury.caption).frame(width: 84, alignment: .leading)
            Text(value).font(.system(size: 13)).textSelection(.enabled).lineLimit(5).truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7).padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

/// A plain sentence in a card, where there is nothing to list.
struct NoteRow: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Mercury.caption)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Mercury.rowHeight, alignment: .leading)
    }
}

// MARK: - Dialogs

/// A dialog’s content on the page: cards, then its buttons as glass along the bottom.
struct DialogPage<Content: View, Buttons: View>: View {
    var width: CGFloat?
    /// For a dialog that can be taller than a small screen: the buttons stay in view and the rest scrolls.
    var scrolls = false
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if scrolls {
                ScrollView { VStack(alignment: .leading, spacing: 20) { content } }.scrollBounceBehavior(.basedOnSize).scrollIndicatorsFlash(onAppear: true)
            } else {
                content
            }
            HStack(spacing: 8) { buttons }.buttonStyle(GlassButtonStyle())
        }
        .padding(.horizontal, Mercury.margin).padding(.top, 12).padding(.bottom, Mercury.margin)
        .frame(width: width)
        .frame(maxHeight: scrolls ? Self.tallest : nil)
        .foregroundStyle(Mercury.label)
        .background { Mercury.page.ignoresSafeArea() }
        .tint(Mercury.accent)
    }

    /// What fits on the smallest screen, less the title bar and a little air.
    private static var tallest: CGFloat {
        (NSScreen.screens.map(\.visibleFrame.height).min() ?? 800) - 60
    }
}

/// What a dialog is about: a picture, a name, and a line under it.
struct DialogHeader<Detail: View>: View {
    let icon: NSImage
    let title: String
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 44, height: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .bold)).lineLimit(2).truncationMode(.middle).accessibilityAddTraits(.isHeader)
                detail.font(.system(size: 13)).foregroundStyle(Mercury.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }
}
