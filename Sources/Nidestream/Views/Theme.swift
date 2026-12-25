import Mercury
import SwiftUI

/// What makes Mercury Nidestream's: always dark, one light blue from the icon, a lens in the bars, and controls sized for a
/// desktop window. The design system itself is a package of its own.
enum Theme {
    static let margin: CGFloat = 20
    /// The room the floating bar takes at the bottom.
    static let foot: CGFloat = 92
    /// The bar at the bottom of the window.
    static let floatingBar = BubbleBarSize(height: 58, pitch: 84, overlap: 9, inset: 4, reach: 4, symbolSize: 18, textSize: 10.5)

    static let mercury: MercuryTheme = {
        var theme = MercuryTheme.standard
        theme.page = MercuryColor(.rgb(1, 0, 2))
        // Things that stand on the page: the details pane, boxes.
        theme.card = MercuryColor(.rgb(24, 23, 25))
        theme.rowPressed = MercuryColor(.rgb(255, 255, 255, 0.08))
        theme.separator = MercuryColor(.rgb(255, 255, 255, 0.1), strong: .rgb(255, 255, 255, 0.45))
        theme.label = MercuryColor(.rgb(255, 255, 255))
        theme.onLabel = MercuryColor(.rgb(0, 0, 0))
        theme.caption = MercuryColor(.rgb(152, 152, 157), strong: .rgb(200, 200, 205))
        theme.danger = MercuryColor(.rgb(255, 84, 86), strong: .rgb(255, 130, 130))

        // The light blue of the icon. Everything else is neutral.
        theme.accent = MercuryColor(.rgb(110, 190, 255), strong: .rgb(190, 226, 255))
        theme.accentDeep = MercuryColor(.rgb(8, 40, 98))
        theme.glow = MercuryColor(.rgb(64, 150, 255))

        theme.control = MercuryColor(.rgb(255, 255, 255, 0.11), strong: .rgb(255, 255, 255, 0.22))
        theme.controlPressed = MercuryColor(.rgb(255, 255, 255, 0.2), strong: .rgb(255, 255, 255, 0.36))
        theme.field = MercuryColor(.rgb(255, 255, 255, 0.05))
        theme.fieldEdge = MercuryColor(.rgb(255, 255, 255, 0.2), strong: .rgb(255, 255, 255, 0.6))

        theme.glassTint = MercuryColor(.rgb(28, 26, 29, 0.72))
        theme.glassFrosted = MercuryColor(.rgb(28, 26, 29, 0.84))
        theme.glassRim = MercuryColor(.rgb(255, 255, 255, 0.14))
        theme.badge = MercuryColor(.rgb(255, 66, 70))
        theme.bubble = MercuryColor(.rgb(12, 48, 108, 0.85), strong: .rgb(255, 255, 255, 0.28))
        theme.bubbleLook = .lens
        // There is always colour or content behind the glass. Only glass over other apps is tinted.
        theme.tintsGlass = false

        theme.controlWeight = .medium
        theme.tileCorner = 0.27
        theme.mac.control = 28
        theme.mac.buttonSymbol = 13
        theme.mac.buttonPadding = 12
        theme.mac.text[.buttonLabel] = 12.5
        return theme
    }()
}
