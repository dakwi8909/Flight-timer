import SwiftUI
import UIKit

/// Shared look: corner radii, tiles, buttons and colours that stay readable.
enum UIStyle {
    static let panelRadius: CGFloat = 26
    static let cardRadius: CGFloat = 18
    static let tileRadius: CGFloat = 12

    /// The bottom panel has to leave room for the map, so its text stops growing sooner
    /// than in the side panel, which scrolls.
    static func typeLimit(sidebar: Bool) -> PartialRangeThrough<DynamicTypeSize> {
        let largest: DynamicTypeSize = sidebar ? .accessibility2 : .xxLarge
        return ...largest
    }

    // MARK: Contrast

    private static func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGFloat {
        func linear(_ c: CGFloat) -> CGFloat {
            let v = min(1, max(0, c))
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// The same hue, darkened until it's no brighter than `limit`.
    fileprivate static func darkened(_ color: UIColor, to limit: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return color }
        var steps = 0
        while luminance(r, g, b) > limit && steps < 40 {
            r *= 0.94
            g *= 0.94
            b *= 0.94
            steps += 1
        }
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    /// The same hue, mixed with white until it's at least as bright as `limit`.
    fileprivate static func lightened(_ color: UIColor, to limit: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return color }
        var steps = 0
        while luminance(r, g, b) < limit && steps < 40 {
            r += (1 - r) * 0.08
            g += (1 - g) * 0.08
            b += (1 - b) * 0.08
            steps += 1
        }
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }
}

/// The house colours: ivory paper, navy ink, forest green, burgundy, camel and brass.
/// Dark mode is warm espresso with cream text.
enum Palette {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }

    // Surfaces.
    static let paper = pair(0xF4EDDD, 0x1C1613)
    static let card = pair(0xFCF8ED, 0x2A221C)
    // Text.
    static let ink = pair(0x1B2436, 0xF3EAD6)
    static let inkSoft = pair(0x5A5446, 0xC2B59D)
    // Fills behind cream text.
    static let cream = pair(0xFFF8E7, 0xFFF8E7)
    static let green = pair(0x1F4A38, 0x2B6149)
    static let burgundy = pair(0x6E2233, 0x7D2C3E)
    // Lines and ornaments.
    static let brass = pair(0xA8843F, 0xC9A661)
    static let camel = pair(0xB78B55, 0xB78B55)
    // Accents as text on paper or cards.
    static let greenText = pair(0x1F4A38, 0x9CC8AE)
    static let burgundyText = pair(0x6E2233, 0xE9A9AE)
    static let brassText = pair(0x71531A, 0xD9BB7C)

    static let hairline = brass.opacity(0.4)
}

extension Airport.Size {
    /// The size's colour in the house palette, readable as text.
    var houseColor: Color {
        switch self {
        case .large: return Palette.brassText
        case .medium: return Palette.greenText
        case .small: return Palette.burgundyText
        }
    }
}

extension Color {
    /// This colour as a background for white text.
    var strongFill: Color {
        let base = UIColor(self)
        return Color(uiColor: UIColor { traits in
            UIStyle.darkened(base.resolvedColor(with: traits), to: 0.17)
        })
    }

    /// This colour as text or a symbol on a normal background, in light and dark mode.
    var legible: Color {
        let base = UIColor(self)
        return Color(uiColor: UIColor { traits in
            let color = base.resolvedColor(with: traits)
            return traits.userInterfaceStyle == .dark
                ? UIStyle.lightened(color, to: 0.34)
                : UIStyle.darkened(color, to: 0.13)
        })
    }
}

extension View {
    /// A filled rounded surface with a thin brass line round it.
    func surface(_ fill: Color, radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(fill, in: shape)
            .overlay { shape.strokeBorder(Palette.hairline, lineWidth: 0.75).allowsHitTesting(false) }
    }

    /// Paper background, serif title and house accents for a sheet's contents.
    /// Goes on the view inside the NavigationStack.
    func houseSheet(_ title: String) -> some View {
        scrollContentBackground(.hidden)
            .background { Palette.paper.ignoresSafeArea() }
            .foregroundStyle(Palette.ink)
            .tint(Palette.greenText)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.paper, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.system(.headline, design: .serif, weight: .bold))
                        .foregroundStyle(Palette.ink)
                }
            }
    }

    /// Liquid Glass on iOS 26, and a frosted lookalike before that.
    @ViewBuilder
    func glassSurface<S: InsettableShape>(_ shape: S, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(Glass.regular.tint(tint), in: shape)
        } else {
            frostedSurface(shape, tint: tint)
        }
        #else
        frostedSurface(shape, tint: tint)
        #endif
    }

    private func frostedSurface<S: InsettableShape>(_ shape: S, tint: Color?) -> some View {
        background { FrostedBackdrop(shape: shape, tint: tint) }
            .overlay {
                shape
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.12), .white.opacity(0.4)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing),
                                  lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }

    /// The quiet rounded surface behind every value tile.
    func tileSurface() -> some View {
        surface(Palette.card, radius: UIStyle.tileRadius)
    }

    /// The main floating panel.
    func panelSurface(isSidebar: Bool) -> some View {
        foregroundStyle(Palette.ink)
            .surface(Palette.paper, radius: UIStyle.panelRadius)
            .shadow(color: .black.opacity(isSidebar ? 0.2 : 0.12), radius: 14, y: 2)
    }
}

/// The layers of the pre-iOS 26 glass: blur, a wash of colour, and light falling on the top half.
private struct FrostedBackdrop<S: InsettableShape>: View {
    let shape: S
    let tint: Color?

    var body: some View {
        ZStack {
            shape.fill(.ultraThinMaterial)
            if let tint { shape.fill(tint) }
            shape.fill(LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0)],
                                      startPoint: .top, endPoint: .center))
        }
        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
    }
}

/// The main button on every screen: forest green with cream lettering.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonFace(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct PrimaryButtonFace<L: View>: View {
    let label: L
    let isPressed: Bool
    @Environment(\.isEnabled) var isEnabled
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        label
            .foregroundStyle(Palette.cream)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            .background(Palette.green, in: Capsule())
            .overlay { Capsule().strokeBorder(Palette.brass, lineWidth: 1) }
            .brightness(isPressed ? -0.05 : 0)
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isPressed)
    }
}

/// Second-rank button: a brass outline on card.
struct QuietButtonStyle: ButtonStyle {
    var color: Color = Palette.greenText

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(color)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Palette.card, in: Capsule())
            .overlay { Capsule().strokeBorder(Palette.brass.opacity(0.7), lineWidth: 1) }
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

/// Heading over a group of rows.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(.subheadline, design: .serif, weight: .semibold))
            .foregroundStyle(Palette.inkSoft)
            .textCase(nil)
    }
}

/// A small label over a bold value.
struct StatTile: View {
    let label: String
    let value: String
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(label)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Palette.inkSoft)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(.headline, design: .serif, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .tileSurface()
        .accessibilityElement(children: .combine)
    }
}

/// Large, medium or small airport.
struct AirportSizeBadge: View {
    let size: Airport.Size

    var body: some View {
        Text(size.label)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(size.houseColor.opacity(0.12), in: Capsule())
            .foregroundStyle(size.houseColor)
    }
}
