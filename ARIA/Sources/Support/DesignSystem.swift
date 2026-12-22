import SwiftUI
import UIKit

/// Runtime palette mirroring the COM6 handheld display modes (aria_display.cpp
/// `kPalettes`). The whole app re-skins when the display mode changes — Standard,
/// Daylight, NVIS Green and Night Red use the handheld's exact per-mode colours, so
/// the phone matches whatever mode the handheld is in. Every colour is a computed
/// read of `current`; `FinchTheme.apply(mode)` swaps the active palette and the root
/// view rebuilds (see RootView). Legacy names (`cyan`, `cyanDim`, `secondaryAccent`,
/// `surface`) are kept so the rest of the module still compiles.
enum FinchTheme {
    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    struct Palette {
        let background, surface, border, divider, accent, link: Color
        let textPrimary, textSecondary, muted, navGray: Color
        let amber, alpr, ok, danger: Color
    }

    // aria_theme.h Standard: #0A0A0C bg, #0D0A12 card, #3A1060 border, #B000FF accent.
    static let standard = Palette(
        background: rgb(10, 10, 12), surface: rgb(13, 10, 18), border: rgb(58, 16, 96),
        divider: rgb(42, 16, 64), accent: rgb(176, 0, 255), link: rgb(192, 64, 255),
        textPrimary: .white, textSecondary: rgb(154, 138, 168), muted: rgb(125, 106, 140),
        navGray: rgb(136, 136, 136), amber: rgb(245, 168, 0), alpr: rgb(208, 112, 255),
        ok: rgb(0, 255, 0), danger: rgb(255, 0, 0))

    // High-contrast sunlight: black / white / safety-yellow accent.
    static let daylight = Palette(
        background: rgb(0, 0, 0), surface: rgb(24, 24, 24), border: rgb(110, 110, 110),
        divider: rgb(80, 80, 80), accent: rgb(255, 210, 0), link: rgb(255, 210, 0),
        textPrimary: rgb(255, 255, 255), textSecondary: rgb(200, 200, 200), muted: rgb(160, 160, 160),
        navGray: rgb(170, 170, 170), amber: rgb(255, 191, 0), alpr: rgb(255, 120, 255),
        ok: rgb(0, 230, 0), danger: rgb(255, 0, 0))

    // MIL-STD-3009 NVIS Green A family: monochrome green, no red/blue/white light.
    static let nvis = Palette(
        background: rgb(0, 0, 0), surface: rgb(0, 14, 0), border: rgb(0, 90, 0),
        divider: rgb(0, 60, 0), accent: rgb(110, 255, 100), link: rgb(130, 255, 120),
        textPrimary: rgb(96, 255, 88), textSecondary: rgb(64, 190, 58), muted: rgb(44, 140, 40),
        navGray: rgb(44, 140, 40), amber: rgb(120, 255, 110), alpr: rgb(110, 255, 100),
        ok: rgb(76, 230, 70), danger: rgb(170, 255, 160))

    // Night Red: low-level red to protect dark adaptation.
    static let night = Palette(
        background: rgb(0, 0, 0), surface: rgb(18, 0, 0), border: rgb(95, 0, 0),
        divider: rgb(60, 0, 0), accent: rgb(210, 0, 0), link: rgb(255, 0, 0),
        textPrimary: rgb(235, 0, 0), textSecondary: rgb(165, 0, 0), muted: rgb(125, 0, 0),
        navGray: rgb(125, 0, 0), amber: rgb(220, 30, 0), alpr: rgb(200, 0, 0),
        ok: rgb(150, 0, 0), danger: rgb(255, 0, 0))

    static func palette(for mode: String) -> Palette {
        switch mode.lowercased() {
        case "daylight": return daylight
        case "nvis", "nvis green", "green": return nvis
        case "night", "night red", "red": return night
        default: return standard
        }
    }

    /// The active palette. Set by `apply(_:)`; read by every colour below.
    private(set) static var current: Palette = standard
    /// Operator accent; like aria_display.cpp applyPalette(), only Standard uses it.
    private(set) static var userAccent: Color?

    /// The handheld's accent presets (aria_display.cpp `kAccents`) plus its default purple.
    static let accentPresets: [(name: String, color: Color)] = [
        ("ARIA Purple", rgb(176, 0, 255)), ("Cyan", rgb(0, 255, 255)), ("Violet", rgb(165, 170, 255)),
        ("Amber", rgb(245, 168, 0)), ("OD Green", rgb(120, 134, 60)), ("Coyote", rgb(155, 125, 85)),
        ("Ranger Green", rgb(95, 110, 70)), ("Tan 499", rgb(170, 145, 105)),
        ("Safety Yellow", rgb(255, 210, 0)), ("White", rgb(255, 255, 255)),
    ]

    /// Standard is the `palette(for:)` fallback: anything not Daylight / NVIS / Night.
    static func isStandardMode(_ mode: String) -> Bool {
        !["daylight", "nvis", "nvis green", "green", "night", "night red", "red"].contains(mode.lowercased())
    }

    static func apply(_ mode: String, accent: String = "ARIA Purple") {
        let base = palette(for: mode)
        userAccent = isStandardMode(mode) ? accentPresets.first { $0.name == accent }?.color : nil
        current = base
        styleSystemBars()
    }

    /// UIKit chrome (tab bar, nav bar) doesn't read SwiftUI colours; restyle it per palette.
    private static func styleSystemBars() {
        let bg = UIColor(current.background), sel = UIColor(accent), off = UIColor(current.navGray)
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = bg
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.normal.iconColor = off
            item.normal.titleTextAttributes = [.foregroundColor: off]
            item.selected.iconColor = sel
            item.selected.titleTextAttributes = [.foregroundColor: sel]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = bg
        nav.titleTextAttributes = [.foregroundColor: UIColor(current.textPrimary)]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor(current.textPrimary)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
    }

    static var background: Color { current.background }
    static var surface: Color { current.surface }
    static var card: Color { current.surface }
    static var border: Color { current.border }
    static var divider: Color { current.divider }
    static var accent: Color { userAccent ?? current.accent }
    static var link: Color { current.link }
    static var cyan: Color { accent }            // legacy alias → accent
    static var cyanDim: Color { accent.opacity(0.35) }
    static var secondaryAccent: Color { current.link }   // legacy alias → link
    static var textPrimary: Color { current.textPrimary }
    static var textSecondary: Color { current.textSecondary }
    static var muted: Color { current.muted }
    static var navGray: Color { current.navGray }
    static var amber: Color { current.amber }
    static var alpr: Color { current.alpr }
    static var ok: Color { current.ok }
    static var danger: Color { current.danger }
    static var warn: Color { current.amber }
    static let mono: Font = .system(.body, design: .monospaced)
    static let monoSmall: Font = .system(.caption, design: .monospaced)
    static let monoTitle: Font = .system(.title3, design: .monospaced).weight(.semibold)
}

enum FinchCopy {
    static func set(_ string: String) {
        guard !string.isEmpty else { return }
        UIPasteboard.general.string = string
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

/// Handheld styling is flat: a single 1px outline, no glow/shadow. Kept as a
/// modifier so existing call sites compile; `active` only picks border vs divider.
struct GlowBorder: ViewModifier {
    var active: Bool
    var cornerRadius: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(active ? FinchTheme.border : FinchTheme.divider, lineWidth: 1)
            )
    }
}

extension View {
    func glowBorder(active: Bool, cornerRadius: CGFloat = 10) -> some View {
        modifier(GlowBorder(active: active, cornerRadius: cornerRadius))
    }

    /// Selectable text + long-press Copy + double-tap Copy.
    func finchCopyable(_ text: String, label: String = "Copy") -> some View {
        self
            .textSelection(.enabled)
            .contextMenu {
                Button {
                    FinchCopy.set(text)
                } label: {
                    Label(label, systemImage: "doc.on.doc")
                }
            }
            .onTapGesture(count: 2) {
                FinchCopy.set(text)
            }
    }
}

struct FinchCardBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(FinchTheme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(FinchTheme.border, lineWidth: 1)
            )
    }
}


/// The phone's real compass heading; this never supplies a target bearing.
struct PhoneHeadingReadout: View {
    let location: LocationProvider

    var body: some View {
        HStack(spacing: 8) {
            if let heading = location.headingDegrees {
                Image(systemName: "arrow.up")
                    .rotationEffect(.degrees(heading))
                    .foregroundStyle(FinchTheme.cyan)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                Text(String(format: "PHONE %03.0f° · %@", heading, location.headingReference))
                if let accuracy = location.headingAccuracyDegrees {
                    Text(String(format: "±%.0f°", accuracy)).foregroundStyle(FinchTheme.textSecondary)
                }
            } else {
                Image(systemName: "location.slash")
                Text("Compass unavailable")
            }
        }
        .font(FinchTheme.monoSmall)
        .accessibilityElement(children: .combine)
    }
}

struct FinchOutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FinchTheme.mono)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .foregroundStyle(FinchTheme.cyan)
            .background(RoundedRectangle(cornerRadius: 10).stroke(FinchTheme.cyan, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
