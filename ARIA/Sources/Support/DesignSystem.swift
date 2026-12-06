import SwiftUI
import UIKit

/// Colours are the exact single source of truth from the COM6 handheld display
/// (`aria_theme.h`, Standard palette): flat, dark, purple-accented. Legacy names
/// (`cyan`, `cyanDim`, `secondaryAccent`, `surface`) are kept so the rest of the
/// module still compiles, remapped onto the handheld roles.
enum FinchTheme {
    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }
    static let background = rgb(10, 10, 12)      // #0A0A0C
    static let surface = rgb(13, 10, 18)         // #0D0A12 card fill
    static let card = surface
    static let border = rgb(58, 16, 96)          // #3A1060 card border
    static let divider = rgb(42, 16, 64)         // #2A1040
    static let accent = rgb(176, 0, 255)         // #B000FF purple
    static let link = rgb(192, 64, 255)          // #C040FF tab/link text
    static let cyan = accent                     // legacy alias → handheld accent
    static let cyanDim = accent.opacity(0.35)
    static let secondaryAccent = link            // legacy alias → handheld link
    static let textPrimary = Color.white
    static let textSecondary = rgb(154, 138, 168) // #9A8AA8 secondary
    static let muted = rgb(125, 106, 140)        // #7D6A8C
    static let navGray = rgb(136, 136, 136)      // #888888 inactive nav
    static let amber = rgb(245, 168, 0)          // #F5A800
    static let alpr = rgb(208, 112, 255)         // #D070FF
    static let ok = rgb(0, 224, 60)              // status green
    static let danger = rgb(244, 20, 20)         // status red
    static let warn = amber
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
