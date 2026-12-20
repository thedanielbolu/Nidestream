// Mercury: liquid controls over quiet content. Daniel's design system, dark only here: Nidestream is
// always dark, whatever the Mac is set to (see main.swift).
//
// This is Mercury for a desktop window: the floating bubble bar at the bottom, large titles on the colour of the page, and
// a Mac table, toolbar and menus between them. Glass only looks like glass over something, so there is always colour or
// content behind it, and it has no dark tint of its own.
//
// On macOS 26 and later the floating controls are Apple’s Liquid Glass. Before that they are frosted.

import AppKit
import SwiftUI

// MARK: - Tokens

enum Mercury {
    static let page = Color(.rgb(1, 0, 2))
    /// Things that stand on the page: the details pane, boxes.
    static let card = Color(.rgb(24, 23, 25))
    static let rowPressed = Color(.rgb(255, 255, 255, 0.08))
    static let separator = Color(.rgb(255, 255, 255, 0.1), strong: .rgb(255, 255, 255, 0.45))
    static let label = Color.white
    static let caption = Color(.rgb(152, 152, 157), strong: .rgb(200, 200, 205))
    static let danger = Color(.rgb(255, 84, 86), strong: .rgb(255, 130, 130))

    /// Nidestream’s one colour: the light blue of its icon. Everything else is neutral. Components draw it with `.tint`.
    static let accent = Color(.rgb(110, 190, 255), strong: .rgb(190, 226, 255))

    /// The accent’s deep partner, under whatever is selected in a menu: the accent is written on it.
    static let deep = Color(.rgb(8, 40, 98))
    /// The light behind the glass.
    static let glow = Color(.rgb(64, 150, 255))

    // Controls on the page
    static let control = Color(.rgb(255, 255, 255, 0.11), strong: .rgb(255, 255, 255, 0.22))
    static let controlPressed = Color(.rgb(255, 255, 255, 0.2), strong: .rgb(255, 255, 255, 0.36))
    static let field = Color(.rgb(255, 255, 255, 0.05))
    static let fieldEdge = Color(.rgb(255, 255, 255, 0.2), strong: .rgb(255, 255, 255, 0.6))

    // Floating glass
    /// Only for glass over other apps, where anything can be behind it.
    static let glassTint = Color(.rgb(28, 26, 29, 0.72))
    static let glassFrosted = Color(.rgb(28, 26, 29, 0.84))
    static let glassEdge = Color(.rgb(255, 255, 255, 0.14))
    static let badge = Color(.rgb(255, 66, 70))
    static let bubble = Color(.rgb(12, 48, 108, 0.85), strong: .rgb(255, 255, 255, 0.28))
    /// Whether floating controls are real glass.
    static var isLiquid: Bool {
        if #available(macOS 26.0, *) { return !drawsFrosted }
        return false
    }
    /// Draws the frosted look on every system. Liquid Glass can’t be drawn outside a visible window (see UIRender).
    nonisolated(unsafe) static var drawsFrosted = false

    static let margin: CGFloat = 20
    /// The room the floating bar takes at the bottom.
    static let foot: CGFloat = 92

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
            shape.fill(.clear).glassEffect(.regular, in: shape)
        } else {
            FrostedPane(shape: shape)
        }
    }
}

/// The deep blue glass under what is picked in a list. The accent is written on it.
struct PickedGlass<S: InsettableShape>: View {
    let shape: S
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.controlActiveState) private var activity

    var body: some View {
        if Mercury.isLiquid, activity != .inactive || !isEnabled, #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular.tint(isEnabled ? (contrast == .increased ? .white.opacity(0.3) : Mercury.deep.opacity(0.66)) : nil), in: shape)
        } else {
            shape.fill(isEnabled ? Mercury.bubble : Mercury.control)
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

/// A glass button, 28 points tall: round for a symbol, a capsule for a word. Only for buttons that float.
struct GlassButtonStyle: ButtonStyle {
    var isRound = false
    var size: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, isRound: isRound, size: size) }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let isRound: Bool
        let size: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: isRound ? 13 : 12.5, weight: .medium))
                .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .padding(.horizontal, isRound ? 0 : 12)
                .frame(minWidth: size, minHeight: size)
                .modifier(GlassButtonSurface(isPressed: configuration.isPressed))
                .contentShape(.capsule)
        }
    }
}

private struct GlassButtonSurface: ViewModifier {
    let isPressed: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !Mercury.drawsFrosted {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background { FrostedPane(shape: Capsule()) }
                .overlay { Capsule().fill(isPressed ? Mercury.rowPressed : .clear) }
        }
    }
}

/// Pieces of glass that flow together when they meet, and split off from each other. Give each one a `glassPiece`.
struct GlassGroup<Content: View>: View {
    /// Closer than this they are one piece.
    var reach: CGFloat = 8
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *), !Mercury.drawsFrosted {
            GlassEffectContainer(spacing: reach) { content }
        } else {
            content
        }
    }
}

private struct GlassPiece: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !Mercury.drawsFrosted {
            content.glassEffectID(id, in: namespace).glassEffectTransition(reduceMotion ? .materialize : .matchedGeometry)
        } else {
            content.transition(.opacity)
        }
    }
}

extension View {
    func glassPiece(_ id: String, in namespace: Namespace.ID) -> some View { modifier(GlassPiece(id: id, namespace: namespace)) }
}

/// A button on the page, in dialogs, Settings and the details pane. The one that Return presses is white.
struct PillButtonStyle: ButtonStyle {
    var isMain = false
    var isDestructive = false
    /// For the one main button at the top of a page.
    var isLarge = false

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, isMain: isMain, isDestructive: isDestructive, isLarge: isLarge)
    }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let isMain: Bool
        let isDestructive: Bool
        let isLarge: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: isMain ? .semibold : .medium)).lineLimit(1)
                .foregroundStyle(isMain ? Color.black : isDestructive ? Mercury.danger : Mercury.label)
                .padding(.horizontal, isLarge ? 20 : 13).frame(minHeight: isLarge ? 34 : 26)
                .background {
                    Capsule().fill(isMain ? Color.white.opacity(configuration.isPressed ? 0.72 : isHovered ? 0.88 : 1)
                                   : configuration.isPressed ? Mercury.controlPressed : Mercury.control)
                    if isHovered, !isMain { Capsule().fill(Mercury.rowPressed) }
                }
                .contentShape(.capsule)
                .opacity(isEnabled ? 1 : 0.4)
                .onHover { isHovered = $0 && isEnabled }
        }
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
    var symbol = ""
    /// A symbol that keeps its own colour, in the bubble and out of it.
    var colour: Color?
    var badge = 0
    /// What the badge counts, read aloud after the number.
    var badgeMeaning = "need attention"
}

/// How large a bubble bar is, and whether it has symbols.
struct BubbleBarSize {
    let height: CGFloat
    let pitch: CGFloat
    /// How much wider the bubble is than the room between two items.
    let overlap: CGFloat
    let inset: CGFloat
    /// How far the bubble stands out of the bar, above and below, while it moves.
    let reach: CGFloat
    /// Nil for words only.
    let symbolSize: CGFloat?
    let textSize: CGFloat

    /// The bar at the bottom of a window.
    static let floating = BubbleBarSize(height: 58, pitch: 84, overlap: 9, inset: 4, reach: 4, symbolSize: 18, textSize: 10.5)
    /// Tabs at the top of a page.
    static let tabs = BubbleBarSize(height: 60, pitch: 86, overlap: 6, inset: 4, reach: 4, symbolSize: 20, textSize: 11.5)
    /// A few words to choose from.
    static func words(pitch: CGFloat) -> BubbleBarSize {
        BubbleBarSize(height: 30, pitch: pitch, overlap: 4, inset: 3, reach: 3, symbolSize: nil, textSize: 12.5)
    }

    fileprivate var bubble: CGSize { CGSize(width: pitch + overlap, height: height - inset * 2) }
    func width(items: Int) -> CGFloat { inset * 2 + bubble.width + pitch * CGFloat(items - 1) }
    fileprivate func centre(_ position: CGFloat) -> CGFloat { inset + bubble.width / 2 + pitch * position }
}

/// A glass bar with a bubble of glass that slides to the selected item. The bubble stretches as it leaves, stands a little
/// out of the bar on its way, and magnifies what it passes over, which turns to the tint inside it, even halfway across a
/// word. Click an item, or press and drag the bubble.
struct BubbleBar<ID: Hashable>: View {
    let label: String
    let items: [BubbleBarItem<ID>]
    var size = BubbleBarSize.words(pitch: 82)
    /// False where the glass under it is drawn together with something it flows into.
    var hasGlass = true
    @Binding var selection: ID
    @GestureState private var pointer: CGFloat?
    @State private var trail = BubbleTrail()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let selected = items.firstIndex { $0.id == selection } ?? 0
        let position = pointer.map(slot(at:)) ?? CGFloat(selected)
        BubbleTrack(items: items.map { .init(title: $0.title, symbol: $0.symbol, colour: $0.colour, badge: $0.badge) }, size: size,
                    from: trail.start(of: selected), selected: selected, position: position, press: pointer == nil ? 0 : 1, lifts: !reduceMotion)
            .animation(Mercury.Motion.bubble(reduceMotion: reduceMotion), value: position)
            .animation(Mercury.Motion.hover, value: pointer == nil)
            .background { if hasGlass { GlassPane(shape: Capsule()) } }
            .contentShape(.capsule)
            .gesture(
                DragGesture(minimumDistance: 0)
                    // Away from the bar the bubble goes back, and letting go there changes nothing.
                    .updating($pointer) { value, state, _ in state = isNear(value.location) ? value.location.x : nil }
                    .onEnded { value in
                        if isNear(value.location) { selection = items[Int(slot(at: value.location.x).rounded())].id }
                    }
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
                .frame(width: size.width(items: items.count), height: size.height)
            }
    }

    private func isNear(_ point: CGPoint) -> Bool { (-40...size.height + 40).contains(point.y) }

    /// The item position under a point: 0 is the first item’s centre, 1 the second’s, and so on.
    private func slot(at x: CGFloat) -> CGFloat {
        let raw = (x - size.centre(0)) / size.pitch
        return min(max(raw, 0), CGFloat(items.count - 1))
    }
}

/// Remembers where the bubble set out from. Not observed: it is asked while the bar is drawn.
private final class BubbleTrail {
    private var last: Int?
    private var from = 0

    func start(of selected: Int) -> Int {
        if last != selected {
            from = last ?? selected
            last = selected
        }
        return from
    }
}

/// Draws the bubble and both copies of the items from one animated position, so they can never drift apart.
private struct BubbleTrack: View, Animatable {
    struct Entry {
        let title: String
        let symbol: String
        let colour: Color?
        let badge: Int
    }

    let items: [Entry]
    let size: BubbleBarSize
    let from: Int
    let selected: Int
    var position: CGFloat
    var press: CGFloat
    let lifts: Bool

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(position, press) }
        set { position = newValue.first; press = newValue.second }
    }

    var body: some View {
        let width = size.width(items: items.count), centre = size.centre(position)
        // It rises as it leaves and settles as it arrives, and is longest in between.
        let gone = abs(position - CGFloat(from)), left = abs(CGFloat(selected) - position)
        let lift = lifts ? max(press, min(Self.ease(gone * 4), Self.ease(left * 4))) : 0
        let stretch = lifts ? (1 - press) * min(Self.ease(gone * 2), Self.ease(left * 1.2)) : 0
        let room = size.height + size.reach * 2 - size.bubble.height
        let bubble = BubbleShape(centre: centre, width: size.bubble.width * (1 + 0.07 * lift + 0.22 * stretch),
                                 height: size.bubble.height + room * lift * (1 - 0.4 * stretch))
        ZStack {
            row(accented: false)
                .mask {
                    Rectangle().padding(-size.reach * 2)
                        .overlay { bubble.blendMode(.destinationOut) }
                        .compositingGroup()
                }
            BubbleGlass(bubble: bubble, lift: lift)
            row(accented: true)
                .scaleEffect(1 + 0.15 * lift, anchor: UnitPoint(x: centre / width, y: 0.5))   // from the middle of the bubble, as a lens does
                .mask { bubble }
        }
        .frame(width: width, height: size.height)
    }

    private static func ease(_ value: CGFloat) -> CGFloat {
        let x = min(max(value, 0), 1)
        return x * x * (3 - 2 * x)
    }

    private func row(accented: Bool) -> some View {
        ZStack {
            ForEach(items.indices, id: \.self) { index in
                BubbleLabel(entry: items[index], size: size, isAccented: accented, bounces: accented && lifts && index == selected)
                    .position(x: size.centre(CGFloat(index)), y: size.height / 2)
            }
        }
    }
}

/// The bubble itself, with light along its edge while it is off the bar.
private struct BubbleGlass: View {
    let bubble: BubbleShape
    let lift: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.controlActiveState) private var activity

    var body: some View {
        ZStack {
            if #available(macOS 26.0, *), !Mercury.drawsFrosted {
                GeometryReader { area in
                    Color.clear.frame(width: bubble.width, height: bubble.height)
                        .glassEffect(.regular.tint(contrast == .increased ? .white.opacity(0.3) : Mercury.deep.opacity(0.66)).interactive(), in: .capsule)
                        .position(x: bubble.centre, y: area.size.height / 2)
                }
                // macOS takes the colour out of the glass in a window behind others.
                if activity == .inactive, contrast == .standard { bubble.fill(Mercury.deep.opacity(0.8)) }
            } else {
                bubble.fill(Mercury.bubble)
            }
            bubble.stroke(LinearGradient(colors: [Mercury.accent.opacity(0.75), Mercury.accent.opacity(0.1), Mercury.accent.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .opacity(0.35 + 0.65 * lift)
        }
        .allowsHitTesting(false)
    }
}

private struct BubbleLabel: View {
    let entry: BubbleTrack.Entry
    let size: BubbleBarSize
    let isAccented: Bool
    /// The icon bounces once when its item is selected. It is always drawn still with Reduce Motion.
    let bounces: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // With Increase Contrast the bubble is bright enough to show the selection by itself, and the tint wouldn’t be readable on it.
        let words = entry.colour != nil ? (isAccented ? Mercury.label : Mercury.label.opacity(0.72))
            : isAccented && contrast == .standard ? Mercury.accent : Mercury.label
        VStack(spacing: 2) {
            if let symbolSize = size.symbolSize {
                Image(systemName: entry.symbol).font(.system(size: symbolSize, weight: .medium))
                    .foregroundStyle(entry.colour ?? words)
                    .brightness(entry.colour != nil && isAccented ? 0.14 : 0)   // lighter on the deep blue
                    .modifier(IconBounce(isActive: bounces))
                    .frame(height: symbolSize + 5)
                    .overlay(alignment: .topTrailing) { if entry.badge > 0 { badge } }
            }
            Text(entry.title).font(.system(size: size.textSize, weight: .semibold)).foregroundStyle(words).lineLimit(1).fixedSize()
        }
    }

    private var badge: some View {
        Text(entry.badge.formatted())
            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
            .background(Mercury.badge, in: .capsule)
            .fixedSize()
            .frame(width: 0, alignment: .leading)   // longer counts grow away from the icon
            .offset(x: -2, y: -5)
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

/// A capsule that can sit anywhere along the bar.
private nonisolated struct BubbleShape: Shape {
    let centre: CGFloat
    let width: CGFloat
    let height: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: CGRect(x: centre - width / 2, y: rect.midY - height / 2, width: width, height: height),
             cornerRadius: height / 2, style: .continuous)
    }
}

// MARK: - Colour

/// The colours of small icons: kinds of file, and the pages of the settings. Softer than the system's, which glare on black.
enum Hue {
    static let blue = Color(.rgb(70, 134, 224))
    static let teal = Color(.rgb(58, 152, 168))
    static let purple = Color(.rgb(146, 108, 212))
    static let pink = Color(.rgb(212, 92, 124))
    static let brown = Color(.rgb(160, 130, 96))
    static let gray = Color(.rgb(122, 125, 134))
    static let orange = Color(.rgb(220, 142, 68))
    static let yellow = Color(.rgb(222, 182, 78))
    static let red = Color(.rgb(212, 92, 86))
    static let green = Color(.rgb(84, 168, 104))
    static let indigo = Color(.rgb(104, 110, 208))
}

/// A white symbol on a small coloured square.
struct IconTile: View {
    let symbol: String
    let colour: Color
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol).symbolVariant(.fill)
            .font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(colour.gradient, in: .rect(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A trace of the accent at the top of a page, which runs up behind the toolbar. It is there for the glass, which is flat
/// over plain black.
struct PageGlow: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Mercury.glow.opacity(0.17), Mercury.glow.opacity(0)], startPoint: .top, endPoint: .bottom)
            EllipticalGradient(colors: [Mercury.glow.opacity(0.18), Mercury.glow.opacity(0)], center: UnitPoint(x: 0.32, y: 0), endRadiusFraction: 0.9)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// The same at the foot of it, behind the floating bar, over a fade that keeps the words of a row from running into those
/// on the bar.
struct FootGlow: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(stops: [.init(color: Mercury.page.opacity(0), location: 0), .init(color: Mercury.page.opacity(0.72), location: 0.7),
                                   .init(color: Mercury.page.opacity(0.88), location: 1)], startPoint: .top, endPoint: .bottom)
            // It ends before the edges of its frame, so that they can't be seen.
            EllipticalGradient(stops: [.init(color: Mercury.glow.opacity(0.26), location: 0), .init(color: Mercury.glow.opacity(0.1), location: 0.5),
                                       .init(color: Mercury.glow.opacity(0), location: 1)], center: .center, endRadiusFraction: 0.5)
                .frame(width: 860, height: 208).offset(y: 104).frame(height: 104, alignment: .bottom)
        }
        .frame(height: 104)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: - Items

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

/// A two-line row for something with a state, in the menu bar panel. The mark on the tile and the second line always say
/// the same thing. Between rows in a `ForEach`, add `.transition(ItemRow.transition(index:reduceMotion:))`.
struct ItemRow: View {
    let symbol: String
    let colour: Color
    let title: String
    let detail: String
    let status: ItemStatus
    /// The one small button at the end: pause while it works, show once it is done.
    var actionTitle: String?
    var actionSymbol = "xmark.circle.fill"
    var action: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, colour: colour, size: 28)
                .overlay(alignment: .bottomTrailing) {
                    if let mark = status.mark {
                        Image(systemName: mark.symbol)
                            .symbolRenderingMode(.palette).foregroundStyle(.white, mark.colour)
                            .font(.system(size: 11, weight: .semibold))
                            .offset(x: 3, y: 2)
                            .modifier(MarkEntrance())
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(status == .failed ? Mercury.danger : Mercury.caption)
                    .contentTransition(isWorking ? .identity : .numericText())
                    .lineLimit(1)
                    .animation(isWorking ? nil : Mercury.Motion.tick, value: detail)
            }
            .layoutPriority(1)   // or the spacer takes half the room, and names are cut short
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
        .padding(.vertical, 6).padding(.horizontal, 10)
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

// MARK: - Pages and windows

extension View {
    /// Keeps a page alive, with its scroll position, while another one is shown. Put every page in one `ZStack`.
    func mercuryPage(isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0)
            .disabled(!isShown).allowsHitTesting(isShown)
            .animation(Mercury.Motion.page, value: isShown)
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
