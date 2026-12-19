// Mercury: liquid controls over quiet cards. Daniel's design system, dark only here: Nidestream is
// always dark, whatever the Mac is set to (see main.swift).
//
// On macOS 26 and later the floating controls are Apple’s Liquid Glass. Before that they are frosted.
// Mercury asks for macOS 15; the few newer calls are guarded, so Nidestream still runs on macOS 14.

import AppKit
import Combine
import SwiftUI

// MARK: - Tokens

enum Mercury {
    // Page and cards
    static let page = Color(.rgb(1, 0, 2))
    static let card = Color(.rgb(30, 28, 31))
    static let rowPressed = Color(.rgb(255, 255, 255, 0.08))
    static let separator = Color(.rgb(255, 255, 255, 0.08), strong: .rgb(255, 255, 255, 0.4))
    /// An outline around cards, drawn only with Increase Contrast.
    static let cardEdge = Color(.clear, strong: .rgb(255, 255, 255, 0.5))
    static let label = Color.white
    static let caption = Color(.rgb(142, 142, 147))
    static let danger = Color(.rgb(255, 66, 69))

    /// Nidestream’s one colour: the light blue of its icon. Everything else is neutral. Components draw it with `.tint`.
    static let accent = Color(.rgb(110, 190, 255), strong: .rgb(190, 226, 255))

    // Floating glass
    static let glassTint = Color(.rgb(28, 26, 29, 0.72))
    static let glassFrosted = Color(.rgb(28, 26, 29, 0.84))
    static let glassEdge = Color(.rgb(255, 255, 255, 0.14))
    static let bubble = Color(.rgb(255, 255, 255, 0.1), strong: .rgb(255, 255, 255, 0.28))
    static let badge = Color(.rgb(255, 66, 70))
    /// Draws the frosted look on every system. Liquid Glass can’t be drawn outside a visible window (see UIRender).
    nonisolated(unsafe) static var drawsFrosted = false

    static let cardRadius: CGFloat = 24
    static let rowHeight: CGFloat = 48
    static let margin: CGFloat = 18
    /// The strip at the top that holds the window buttons, the title and the glass buttons.
    nonisolated static let topBar: CGFloat = 52
    /// Space the floating bar takes at the bottom, so the last row can scroll clear of it.
    static let bottomBar: CGFloat = 92

    /// The only animations. None of them bounce: the changes come from the app, so there is no momentum to carry.
    enum Motion {
        /// Rows arriving and leaving.
        static func structure(reduceMotion: Bool) -> Animation { reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.42) }
        /// One thing changing state, and two pieces of glass merging.
        static func settle(reduceMotion: Bool) -> Animation { reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.32) }
        /// The bubble. It leaves at full speed and settles gently: two thirds of the way after a tenth of a second.
        static func bubble(reduceMotion: Bool) -> Animation {
            reduceMotion ? .easeOut(duration: 0.15) : .interpolatingSpring(duration: 0.55, bounce: 0, initialVelocity: 11.3)
        }
        /// Cross-fading between pages.
        static let page: Animation = .easeOut(duration: 0.16)
        /// Digits rolling to a new value.
        static let tick: Animation = .smooth(duration: 0.24)
        /// Colour and outline changes, such as files held over the window.
        static let hover: Animation = .smooth(duration: 0.2)
        /// Rows that arrive together, 35 ms apart. The whole cascade stays under 0.25 s.
        static func arrival(index: Int, reduceMotion: Bool) -> Animation {
            structure(reduceMotion: reduceMotion).delay(reduceMotion ? 0 : Double(min(index, 7)) * 0.035)
        }
    }

}

extension Color {
    /// A colour with a stronger version for Increase Contrast.
    init(_ normal: NSColor, strong: NSColor? = nil) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .accessibilityHighContrastDarkAqua]) == .accessibilityHighContrastDarkAqua ? strong ?? normal : normal
        })
    }
}

extension NSColor {
    static func rgb(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }
}

// MARK: - Glass
// Only controls that float are glass. Never nest glass, and never fade it or anything that contains it.

/// A pane of glass to put behind a floating control.
struct GlassPane<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        if #available(macOS 26.0, *), !Mercury.drawsFrosted {
            shape.fill(.clear).glassEffect(.regular.tint(Mercury.glassTint), in: shape)
        } else {
            FrostedPane(shape: shape)
        }
    }
}

private struct FrostedPane<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        shape.fill(.ultraThinMaterial)
            .overlay { shape.fill(Mercury.glassFrosted) }
            .overlay { shape.strokeBorder(Mercury.glassEdge, lineWidth: 1) }
            .shadow(color: .black.opacity(0.16), radius: 12, y: 3)
    }
}

/// A round or capsule glass button, 36 points tall.
struct GlassButtonStyle: ButtonStyle {
    var isRound = false
    /// The main action of a dialog, written in the tint.
    var isMain = false

    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, isRound: isRound, isMain: isMain) }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let isRound: Bool
        let isMain: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: isRound ? 15 : 13, weight: .semibold))
                .foregroundStyle(!isEnabled ? AnyShapeStyle(.tertiary) : isMain ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .padding(.horizontal, isRound ? 0 : 14)
                .frame(minWidth: 36, minHeight: 36)
                .modifier(GlassButtonSurface(isPressed: configuration.isPressed))
                .contentShape(.capsule)
        }
    }
}

private struct GlassButtonSurface: ViewModifier {
    let isPressed: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !Mercury.drawsFrosted {
            content.glassEffect(.regular.tint(Mercury.glassTint).interactive(), in: .capsule)
        } else {
            content
                .background { FrostedPane(shape: Capsule()) }
                .overlay { Capsule().fill(isPressed ? Mercury.rowPressed : .clear) }
        }
    }
}

/// A round glass button that a second one splits off from, and merges back into. Put it at the top right of a page.
struct GlassActions: View {
    /// Read aloud, and shown when the pointer rests on the round button.
    let title: String
    var symbol = "plus"
    let action: () -> Void
    /// The text of the second button. One word.
    var second = ""
    /// Shown when the pointer rests on the second button.
    var secondHelp = ""
    var secondShown = false
    var secondAction: () -> Void = {}
    /// Set this to false on pages that have no actions, and the buttons dissolve.
    var isShown = true
    @Namespace private var namespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        buttons.animation(Mercury.Motion.settle(reduceMotion: reduceMotion), value: [isShown, secondShown])
    }

    @ViewBuilder private var buttons: some View {
        if #available(macOS 26.0, *), !Mercury.drawsFrosted {
            GlassEffectContainer(spacing: 8) {   // closer than this, the two pieces of glass flow together
                HStack(spacing: 8) {
                    if isShown && secondShown {
                        secondButton
                            .glassEffectID("second", in: namespace)
                            .glassEffectTransition(reduceMotion ? .materialize : .matchedGeometry)
                    }
                    if isShown { firstButton.glassEffectID("first", in: namespace).glassEffectTransition(.materialize) }
                }
            }
        } else {
            HStack(spacing: 8) {
                if isShown && secondShown { secondButton.transition(.opacity) }
                if isShown { firstButton.transition(.opacity) }
            }
        }
    }

    private var firstButton: some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(GlassButtonStyle(isRound: true)).help(title)
    }

    private var secondButton: some View {
        Button(second, action: secondAction).buttonStyle(GlassButtonStyle()).help(secondHelp)
    }
}

/// A short message in a glass capsule that forms over the page and dissolves again. Dim the page to 40% behind it.
struct GlassMessage: View {
    let text: String
    let symbol: String
    let isShown: Bool

    var body: some View {
        Group {
            if #available(macOS 26.0, *), !Mercury.drawsFrosted {
                GlassEffectContainer {
                    if isShown { label.glassEffect(.regular.tint(Mercury.glassTint), in: .capsule).glassEffectTransition(.materialize) }
                }
            } else {
                ZStack {
                    if isShown { label.background { FrostedPane(shape: Capsule()) }.transition(.opacity) }
                }
            }
        }
        .animation(Mercury.Motion.hover, value: isShown)
        .allowsHitTesting(false)
    }

    private var label: some View {
        Label(text, systemImage: symbol).font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.primary)   // so the symbol dissolves together with the text
            .padding(.horizontal, 20).frame(height: 44)
    }
}

// MARK: - BubbleBar

struct BubbleBarItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    let symbol: String
    var badge = 0
    /// What the badge counts, read aloud after the number.
    var badgeMeaning = "waiting"
}

/// The floating glass bar with a bubble that slides to the selected item. Whatever is inside the bubble is drawn in
/// the tint and slightly larger, even while the bubble is halfway across a label. Click an item, or press and drag
/// the bubble. Use one per window, at the bottom centre, 16 points from the edge.
struct BubbleBar<ID: Hashable>: View {
    let label: String
    let items: [BubbleBarItem<ID>]
    @Binding var selection: ID
    @GestureState private var pointer: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let selected = items.firstIndex { $0.id == selection } ?? 0
        let position = pointer.map(slot(at:)) ?? CGFloat(selected)
        BubbleTrack(items: items.map { .init(title: $0.title, symbol: $0.symbol, badge: $0.badge) },
                    selected: selected, position: position, press: pointer == nil ? 0 : 1, lifts: !reduceMotion)
            .animation(Mercury.Motion.bubble(reduceMotion: reduceMotion), value: position)
            .animation(Mercury.Motion.hover, value: pointer == nil)
            .background { GlassPane(shape: Capsule()) }
            .contentShape(.capsule)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($pointer) { value, state, _ in state = value.location.x }
                    .onEnded { value in selection = items[Int(slot(at: value.location.x).rounded())].id }
            )
            .modifier(FirstClick())
            .contentShape(.focusEffect, .capsule)
            .focusable(interactions: .activate)
            .onMoveCommand { direction in
                let next = selected + (direction == .left ? -1 : direction == .right ? 1 : 0)
                if items.indices.contains(next) { selection = items[next].id }
            }
            .accessibilityRepresentation {
                Picker(label, selection: $selection) {
                    ForEach(items) { item in
                        Text(item.badge > 0 ? "\(item.title), \(item.badge) \(item.badgeMeaning)" : item.title).tag(item.id)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                .frame(width: BubbleMetrics.width(items: items.count), height: BubbleMetrics.height)
            }
    }

    /// The item position under a point: 0 is the first item’s centre, 1 the second’s, and so on.
    private func slot(at x: CGFloat) -> CGFloat {
        let raw = (x - BubbleMetrics.inset - BubbleMetrics.bubbleWidth / 2) / BubbleMetrics.pitch
        return min(max(raw, 0), CGFloat(items.count - 1))
    }
}

private nonisolated enum BubbleMetrics {
    static let height: CGFloat = 58
    static let inset: CGFloat = 4
    static let pitch: CGFloat = 84
    static let bubbleWidth: CGFloat = 93   // a little wider than the pitch, so the bubble overlaps its neighbours

    static func width(items: Int) -> CGFloat { inset * 2 + bubbleWidth + pitch * CGFloat(items - 1) }
    static func centre(_ position: CGFloat) -> CGFloat { inset + bubbleWidth / 2 + pitch * position }
}

/// Draws the bubble and both copies of the items from one animated position, so they can never drift apart.
private struct BubbleTrack: View, Animatable {
    struct Entry {
        let title: String
        let symbol: String
        let badge: Int
    }

    let items: [Entry]
    let selected: Int
    var position: CGFloat
    var press: CGFloat
    let lifts: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(position, press) }
        set { position = newValue.first; press = newValue.second }
    }

    var body: some View {
        // The bubble is lifted while it is pressed or on its way, and settles as it arrives.
        let travel = min(1, abs(position - CGFloat(selected)) * 6)
        let lift = lifts ? max(press, travel) : 0
        let bubble = BubbleShape(centre: BubbleMetrics.centre(position), lift: lift)
        ZStack {
            bubble.fill(Mercury.bubble)
            row(accented: false, lift: 0)
                .mask {
                    Rectangle()
                        .overlay { bubble.blendMode(.destinationOut) }
                        .compositingGroup()
                }
            row(accented: true, lift: lift)
                .mask { bubble }
        }
        .frame(width: BubbleMetrics.width(items: items.count), height: BubbleMetrics.height)
    }

    private func row(accented: Bool, lift: CGFloat) -> some View {
        ZStack {
            ForEach(items.indices, id: \.self) { index in
                BubbleBarLabel(entry: items[index], bounces: accented && lifts && index == selected)
                    .scaleEffect(1 + 0.13 * lift)
                    .position(x: BubbleMetrics.centre(CGFloat(index)), y: BubbleMetrics.height / 2)
            }
        }
        // With Increase Contrast the bubble is bright enough to show the selection by itself, and the tint wouldn’t be readable on it.
        .foregroundStyle(accented && contrast == .standard ? AnyShapeStyle(.tint) : AnyShapeStyle(Mercury.label))
    }
}

private struct BubbleBarLabel: View {
    let entry: BubbleTrack.Entry
    /// The icon bounces once when its item is selected. It is always drawn still with Reduce Motion.
    let bounces: Bool

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: entry.symbol)
                .font(.system(size: 18, weight: .medium))
                .modifier(IconBounce(isActive: bounces))
                .frame(height: 22)
                .overlay(alignment: .topTrailing) {
                    if entry.badge > 0 {
                        Text(entry.badge.formatted())
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 17, minHeight: 17)
                            .background(Mercury.badge, in: .capsule)
                            .fixedSize()
                            .frame(width: 0, alignment: .leading)   // longer counts grow away from the icon
                            .offset(x: -2, y: -5)
                    }
                }
            Text(entry.title).font(.system(size: 10.5, weight: .semibold))
        }
    }
}

/// One click is enough when coming from another app, as with the buttons.
struct FirstClick: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.allowsWindowActivationEvents(true) } else { content }
    }
}

private struct IconBounce: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) { content.symbolEffect(.bounce, options: .nonRepeating, isActive: isActive) } else { content }
    }
}

/// A capsule that can sit anywhere along the bar and grows about 5% while lifted.
private nonisolated struct BubbleShape: Shape {
    let centre: CGFloat
    let lift: CGFloat

    func path(in rect: CGRect) -> Path {
        let width = BubbleMetrics.bubbleWidth * (1 + 0.05 * lift)
        let height = (BubbleMetrics.height - BubbleMetrics.inset * 2) * (1 + 0.055 * lift)
        return Path(roundedRect: CGRect(x: centre - width / 2, y: rect.midY - height / 2, width: width, height: height),
                    cornerRadius: height / 2, style: .continuous)
    }
}

// MARK: - Cards and rows

/// A card of rows, with an optional heading above it and explanation below it. Put `RowSeparator`s between the rows.
struct CardSection<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title).font(.system(size: 13, weight: .medium)).textCase(.uppercase)
                    .foregroundStyle(Mercury.caption).padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { Mercury.card }
                .clipShape(.rect(cornerRadius: Mercury.cardRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Mercury.cardRadius, style: .continuous).strokeBorder(Mercury.cardEdge).allowsHitTesting(false)
                }
            if let footer {
                Text(footer).font(.system(size: 13)).foregroundStyle(Mercury.caption)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
            }
        }
    }
}

/// The line between two rows. It starts under the text: 16 for plain rows, 56 after an icon tile, 58 after an item’s icon.
struct RowSeparator: View {
    var leading: CGFloat = 16

    var body: some View {
        Mercury.separator.frame(height: 1).padding(.leading, leading).padding(.trailing, 16)
    }
}

/// A white symbol on a small coloured square, for the start of a row.
struct IconTile: View {
    let symbol: String
    let colour: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(colour.gradient, in: .rect(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A whole-row button that darkens while it is pressed.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Mercury.rowHeight, alignment: .leading)
            .padding(.horizontal, 16)
            .background { configuration.isPressed ? Mercury.rowPressed : Color.clear }
            .contentShape(.rect)
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 18, style: .continuous).inset(by: 4))   // inside the card, which clips
    }
}

/// The page’s main action, as a row in the tint: “Add Photos…”.
struct ActionRow: View {
    let title: String
    var symbol = "plus.circle"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 19)).frame(width: 28)
                Text(title).font(.system(size: 16, weight: .medium))
            }
            .foregroundStyle(.tint)
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// A title with an icon tile before it and a value after it.
struct ValueRow: View {
    let title: String
    let value: String
    let symbol: String
    let colour: Color

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, colour: colour)
            Text(title).font(.system(size: 16, weight: .medium))
            Spacer()
            Text(value).font(.system(size: 16)).foregroundStyle(Mercury.caption)
        }
        .padding(.vertical, 8).padding(.horizontal, 16)
        .frame(minHeight: Mercury.rowHeight)
        .accessibilityElement(children: .combine)
    }
}

/// A row with a checkmark, for choosing one of a few options. The choice applies at once.
struct ChoiceRow: View {
    let title: String
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack {
                Text(title).font(.system(size: 16, weight: .medium))
                Spacer()
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.tint)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A row with a switch. Name the thing, not the action: “Use mobile data”.
struct SwitchRow: View {
    let title: String
    var symbol: String?
    var colour = Color.gray
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 12) {
                if let symbol { IconTile(symbol: symbol, colour: colour) }
                Text(title).font(.system(size: 16, weight: .medium))
                Spacer()
            }
        }
        .toggleStyle(.switch).tint(.green)
        .padding(.vertical, 8).padding(.horizontal, 16)
        .frame(minHeight: Mercury.rowHeight)
    }
}

/// What an item is doing. It decides the mark on the item’s icon.
enum ItemStatus: Equatable {
    case waiting
    /// With how far it is, from 0 to 1, or nil while that isn’t known.
    case working(Double?)
    case done, kept, paused, failed, cancelled

    fileprivate var mark: (symbol: String, colour: Color)? {
        switch self {
        case .waiting, .working: nil
        case .done: ("checkmark.circle.fill", .green)
        case .kept: ("equal.circle.fill", .gray)
        case .paused: ("pause.circle.fill", .gray)
        case .failed: ("exclamationmark.circle.fill", Mercury.danger)
        case .cancelled: ("xmark.circle.fill", .gray)
        }
    }
}

/// A two-line row for something with a state. The mark on the icon and the second line always say the same thing.
/// Between rows in a `ForEach`, add `.transition(ItemRow.transition(index:reduceMotion:))` and change the list in
/// `withAnimation(Mercury.Motion.structure(…))`.
struct ItemRow: View {
    let icon: NSImage
    let title: String
    let detail: String
    let status: ItemStatus
    /// The one small button at the end: cancel while it works, show once it is done.
    var actionTitle: String?
    var actionSymbol = "xmark.circle.fill"
    var action: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 30, height: 32)
                .contentTransition(.identity)   // a new copy of the same icon would cross-fade, and blink
                .overlay(alignment: .bottomTrailing) {
                    if let mark = status.mark {
                        Image(systemName: mark.symbol)
                            .symbolRenderingMode(.palette).foregroundStyle(.white, mark.colour)
                            .font(.system(size: 13, weight: .semibold))
                            .offset(x: 4, y: 3)
                            .modifier(MarkEntrance())
                    }
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .medium)).lineLimit(1).truncationMode(.middle).help(title)
                Text(detail)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(status == .failed ? Mercury.danger : Mercury.caption)
                    .contentTransition(isWorking ? .identity : .numericText())
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .animation(isWorking ? nil : Mercury.Motion.tick, value: detail)
            }
            .layoutPriority(1)   // or the spacer takes half the room, and names are cut short in a narrow window
            .accessibilityElement(children: .combine)
            Spacer(minLength: 6)
            if case .working(let progress) = status {
                ProgressView(value: progress).progressViewStyle(RingProgressStyle())
                    .accessibilityLabel("Progress").transition(AccessoryTransition(reduceMotion: reduceMotion))
            }
            if let actionTitle {
                Button(action: action) {
                    Image(systemName: actionSymbol).modifier(SymbolSwap())
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary).imageScale(.large)
                .help(actionTitle).accessibilityLabel("\(actionTitle) \(title)")
                .transition(AccessoryTransition(reduceMotion: reduceMotion))
            }
        }
        .padding(.vertical, 9).padding(.horizontal, 16)
        .animation(Mercury.Motion.settle(reduceMotion: reduceMotion), value: isWorking ? .working(nil) : status)
    }

    /// Progress arrives twice a second in every row. Animating each step would redraw the window without a pause, so
    /// only a change of state moves.
    private var isWorking: Bool { if case .working = status { true } else { false } }

    /// Rows that arrive together come in one after another; rows that leave all go at once.
    static func transition(index: Int, reduceMotion: Bool) -> AnyTransition {
        .asymmetric(
            insertion: AnyTransition(RowTransition(reduceMotion: reduceMotion)).animation(Mercury.Motion.arrival(index: index, reduceMotion: reduceMotion)),
            removal: AnyTransition(RowTransition(reduceMotion: reduceMotion)))
    }
}

/// A ring in the tint, because the system’s own ring is too dim on a card. Until the fraction is known it is the
/// system’s spinner.
private struct RingProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        if let fraction = configuration.fractionCompleted {
            Circle().stroke(Mercury.caption.opacity(0.3), lineWidth: 2.5)
                .overlay {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 13, height: 13).padding(1.5)
        } else {
            ProgressView().progressViewStyle(.circular).controlSize(.small)
        }
    }
}

/// Rows drop into place from just above and leave by fading while settling slightly smaller.
private struct RowTransition: Transition {
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(y: phase == .willAppear && !reduceMotion ? -10 : 0)
            .scaleEffect(phase == .didDisappear && !reduceMotion ? 0.97 : 1, anchor: .top)
    }
}

/// Small controls inside a row fade in and out, starting from 90% of their size.
private struct AccessoryTransition: Transition {
    let reduceMotion: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0).scaleEffect(phase.isIdentity || reduceMotion ? 1 : 0.9)
    }
}

private struct SymbolSwap: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.contentTransition(.symbolEffect(.replace.magic(fallback: .replace.downUp)))
        } else {
            content.contentTransition(.symbolEffect(.replace.downUp))
        }
    }
}

/// The mark draws itself on macOS 26 and later, and appears on macOS 15.
private struct MarkEntrance: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) { content.transition(.symbolEffect(.drawOn)) } else { content.transition(.symbolEffect(.appear)) }
    }
}

// MARK: - Pages

/// A scrolling page under a large icon and name that shrink into the title. It comes to rest with the header open or
/// collapsed, never in between. For a page with a plain title, use `PlainPage`.
struct HeaderPage<Content: View>: View {
    let icon: NSImage
    let title: String
    let status: String
    var column = PageColumn()
    @ViewBuilder let content: () -> Content
    @StateObject private var scroll = ScrollOffset()

    var body: some View {
        GeometryReader { area in
            ScrollView {
                HeaderRoom(visible: area.size.height) {
                    // The room for the floating bar isn’t a content margin, because rows inside a margin can’t be clicked.
                    VStack(alignment: .leading, spacing: 26) { content() }
                        .padding(.top, CollapsingHeader.height).padding(.bottom, Mercury.bottomBar)
                        .padding(.leading, column.leading).padding(.trailing, column.trailing)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { ScrollProbe { scroll.y = $0 } }
                }
            }
            .scrollTargetBehavior(HeaderSnap())
            .scrollIndicators(.never)
            .modifier(ScrollTracking { scroll.y = $0 })
        }
        .overlay { EdgeFades() }
        .overlay { CollapsingHeader(icon: icon, title: title, status: status, scroll: scroll.y, shift: column.titleShift) }
        .foregroundStyle(Mercury.label)
    }
}

/// Reports how far a page has scrolled.
private struct ScrollTracking: ViewModifier {
    let report: (CGFloat) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in report(offset) }
        } else {
            content.coordinateSpace(name: ScrollProbe.space)
        }
    }
}

/// The same on macOS 14, from behind the page’s content.
private struct ScrollProbe: View {
    static let space = "mercury.page"
    let report: (CGFloat) -> Void

    var body: some View {
        if #unavailable(macOS 15.0) {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.frame(in: .named(Self.space)).minY, initial: true) { _, y in report(-y) }
            }
        }
    }
}

@MainActor private final class ScrollOffset: ObservableObject {
    @Published var y: CGFloat = 0
}

/// Where a page sits when several stand side by side: its side margins, and how far its title moves to stay in the
/// middle of the window.
struct PageColumn {
    var leading = Mercury.margin
    var trailing = Mercury.margin
    var titleShift: CGFloat = 0
}

/// A scrolling page with a plain title, such as Settings. Columns beside a page have no title.
struct PlainPage<Content: View>: View {
    var title = ""
    var column = PageColumn()
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) { content() }
                .padding(.top, Mercury.topBar + 20).padding(.bottom, Mercury.bottomBar)
                .padding(.leading, column.leading).padding(.trailing, column.trailing)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
        .overlay { EdgeFades() }
        .overlay(alignment: .top) {
            if !title.isEmpty {
                Text(title).font(.system(size: 15, weight: .bold)).frame(height: Mercury.topBar).accessibilityAddTraits(.isHeader)
                    .offset(x: column.titleShift).allowsHitTesting(false)
            }
        }
        .foregroundStyle(Mercury.label)
    }
}

/// The large icon, name and status line of a `HeaderPage`.
private struct CollapsingHeader: View {
    static let height: CGFloat = 204
    private nonisolated static let nameStart: CGFloat = 130
    private nonisolated static let nameEnd: CGFloat = Mercury.topBar / 2
    /// How far the page scrolls while the header collapses.
    nonisolated static let collapse: CGFloat = nameStart - nameEnd

    let icon: NSImage
    let title: String
    let status: String
    let scroll: CGFloat
    var shift: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let progress = min(max(scroll / Self.collapse, 0), 1)
        let pull = max(-scroll, 0)
        let up = max(scroll, 0)
        GeometryReader { area in
            let middle = area.size.width / 2 + shift
            Image(nsImage: icon)
                .resizable().frame(width: 102, height: 102)   // an app icon, with its transparent border
                .scaleEffect(reduceMotion ? 1 : 1 - 0.5 * progress)
                .blur(radius: reduceMotion ? 0 : 9 * progress)
                .opacity(1 - min(1, 1.2 * progress))
                .position(x: middle, y: 62 + pull - (reduceMotion ? up : up * 0.62))
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .scaleEffect(1 - 0.42 * progress)
                .position(x: middle, y: max(Self.nameStart - scroll, Self.nameEnd))
                .accessibilityAddTraits(.isHeader)
            Text(status)
                .font(.system(size: 15)).monospacedDigit()
                .foregroundStyle(Mercury.caption)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: max(0, area.size.width - 2 * abs(shift) - 2 * Mercury.margin))   // clear of the columns beside it
                .opacity(1 - min(1, 1.8 * progress))
                .position(x: middle, y: 155 - scroll)
        }
        .allowsHitTesting(false)
    }
}

/// Gives a page that only just scrolls enough room for its header to collapse all the way.
private struct HeaderRoom: Layout {
    let visible: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        var size = subviews[0].sizeThatFits(proposal)
        if size.height > visible { size.height = max(size.height, visible + CollapsingHeader.collapse) }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

private struct HeaderSnap: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let span = CollapsingHeader.collapse
        let y = target.rect.minY
        guard y > 0, y < span, context.contentSize.height - context.containerSize.height >= span else { return }
        target.rect.origin.y = y >= context.originalTarget.rect.minY ? span : 0
    }
}

/// Rows fade into the page behind the title and behind the floating bar.
private struct EdgeFades: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(stops: [.init(color: Mercury.page, location: 0.4), .init(color: Mercury.page.opacity(0.9), location: 0.62),
                                   .init(color: Mercury.page.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: 80)
            Spacer()
            LinearGradient(colors: [Mercury.page.opacity(0), Mercury.page.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .frame(height: 84)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Keeps a page alive, with its scroll position, while another one is shown. Put every page in one `ZStack`.
    func mercuryPage(isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0)
            .disabled(!isShown).allowsHitTesting(isShown)
            .animation(Mercury.Motion.page, value: isShown)
    }

    /// The floating controls around the pages: the bar at the bottom, and glass buttons at the top.
    func mercuryChrome(bar: some View, leading: some View = EmptyView(), actions: some View) -> some View {
        overlay(alignment: .top) {
            HStack { leading; Spacer(); actions }
                .padding(.horizontal, Mercury.margin)
                .frame(height: Mercury.topBar)
                .modifier(WindowDragStrip())
        }
        .overlay(alignment: .bottom) { bar.padding(.bottom, 16) }
        .background { Mercury.page }
    }

    /// The window around the pages: the floating controls, and a top strip that drags the window. Apply it to the
    /// `ZStack` of pages, as the last modifier but `.tint`.
    func mercuryWindow(bar: some View, actions: some View) -> some View {
        mercuryChrome(bar: bar, actions: actions)
            .background { WindowPreparer() }
            .ignoresSafeArea()
            .windowEdge()
            .modifier(NoTitleBar())
    }
}

/// A hairline around a window. Black on black, it can't be told from what's behind it without one.
private struct WindowEdge: ViewModifier {
    @State private var isFullScreen = false

    func body(content: Content) -> some View {
        content
            .overlay {
                Group {
                    if #available(macOS 26, *) {
                        ConcentricRectangle(corners: .concentric(minimum: 12), isUniform: true).stroke(Mercury.glassEdge, lineWidth: 2)
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Mercury.glassEdge, lineWidth: 2)
                    }
                }
                // The window cuts off the outer half of the line.
                .opacity(isFullScreen ? 0 : 1)
                .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
            // Only the main window can go full screen.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willEnterFullScreenNotification)) { _ in isFullScreen = true }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in isFullScreen = false }
    }
}

extension View {
    func windowEdge() -> some View { modifier(WindowEdge()) }
}

private struct WindowDragStrip: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.background { Color.clear.contentShape(.rect).gesture(WindowDragGesture()) }
        } else {
            content
        }
    }
}

/// Or SwiftUI lays its title bar over the glass buttons.
private struct NoTitleBar: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbar(removing: .title).toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        } else {
            content
        }
    }
}

/// Lets the page fill the whole window, and lines the window buttons up with the round glass buttons.
private struct WindowPreparer: NSViewRepresentable {
    final class Probe: NSView {
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.toolbar = NSToolbar(identifier: "Mercury")
            window.toolbarStyle = .unified
            // In full screen macOS would draw that toolbar over the buttons, so it steps aside there.
            for (name, isVisible) in [(NSWindow.willEnterFullScreenNotification, false), (NSWindow.didExitFullScreenNotification, true)] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                    MainActor.assumeIsolated { window?.toolbar?.isVisible = isVisible }
                })
            }
            if #unavailable(macOS 15.0) { window.isMovableByWindowBackground = true }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}
