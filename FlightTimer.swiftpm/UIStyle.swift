import SwiftUI
import UIKit

/// Shared look: black, white and greys with one amber accent, system type, big capsule buttons.
enum UIStyle {
    static let panelRadius: CGFloat = 30
    static let cardRadius: CGFloat = 20
    static let tileRadius: CGFloat = 16

    /// Panels over the map have limited room, so their text stops growing sooner than in sheets.
    static var overMapType: PartialRangeThrough<DynamicTypeSize> {
        let largest: DynamicTypeSize = .xLarge
        return ...largest
    }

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
}

/// The app's colours. The first value is for light mode, the second for dark mode and for
/// everything that floats over the map.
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
    static let paper = pair(0xFFFFFF, 0x0B0B0C)
    static let card = pair(0xF2F2F4, 0x1C1C1E)
    // Text.
    static let ink = pair(0x0A0A0A, 0xFFFFFF)
    static let inkSoft = pair(0x5C5C61, 0xC7C7CC)
    /// Text on an `ink` background.
    static let inverse = pair(0xFFFFFF, 0x0A0A0A)
    /// A quiet fill behind something you can tap.
    static let fill = ink.opacity(0.1)
    // The accent: always with black on top.
    static let amber = pair(0xF5B800, 0xF5B800)
    static let onAmber = pair(0x0A0A0A, 0x0A0A0A)
    // Status text.
    static let accentText = pair(0x765700, 0xF5B800)
    static let goodText = pair(0x17703A, 0x63D98D)
    static let badText = pair(0xB3261E, 0xFF9088)
    // Status fills behind white text.
    static let good = pair(0x17803F, 0x17803F)
    static let live = pair(0xC8271D, 0xC8271D)
}

extension Color {
    /// This colour as a background for white text.
    var strongFill: Color {
        let base = UIColor(self)
        return Color(uiColor: UIColor { traits in
            UIStyle.darkened(base.resolvedColor(with: traits), to: 0.17)
        })
    }
}

extension FocusActivity {
    var emoji: String {
        switch self {
        case .study: return "🎓"
        case .work: return "💼"
        case .read: return "📚"
        case .write: return "📝"
        case .code: return "💻"
        case .design: return "🎨"
        case .research: return "🔬"
        case .exercise: return "🏋️"
        case .meditate: return "🪷"
        case .cook: return "🍳"
        case .music: return "🎹"
        case .tidy: return "🧹"
        }
    }
}

extension View {
    /// A filled rounded surface.
    func surface(_ fill: Color, radius: CGFloat) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Background, title and tint for a sheet's contents. Goes on the view inside the NavigationStack.
    func sheetStyle(_ title: String, large: Bool = false, backdrop: Color = Palette.paper) -> some View {
        scrollContentBackground(.hidden)
            .background { backdrop.ignoresSafeArea() }
            .foregroundStyle(Palette.ink)
            .tint(Palette.ink)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(large ? .large : .inline)
            .toolbarBackground(backdrop, for: .navigationBar)
    }

    /// Dark glass for the panels that float over the map or the live view.
    /// The black layer keeps white text readable over snow and clouds.
    func darkPanel(radius: CGFloat = UIStyle.panelRadius) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.black.opacity(0.5), in: shape)
            .glassSurface(shape, tint: Color.black.opacity(0.4))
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
            .overlay { GlassEdge(shape: shape) }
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
            shape.fill(LinearGradient(colors: [.white.opacity(0.1), .white.opacity(0)],
                                      startPoint: .top, endPoint: .center))
        }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
    }
}

/// A thin bright rim, brightest where the light hits.
struct GlassEdge<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        shape
            .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.15), .white.opacity(0.3)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing),
                          lineWidth: 1)
            .allowsHitTesting(false)
    }
}

// MARK: - Buttons

/// The main button on every screen: a very large capsule, black on light and white on dark.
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
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(isEnabled ? Palette.inverse : Palette.inkSoft)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(isEnabled ? Palette.ink : Palette.card, in: Capsule())
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(isPressed ? 0.85 : 1)
            .contentShape(Capsule())
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isPressed)
    }
}

/// Second-rank button: a soft grey capsule.
struct QuietButtonStyle: ButtonStyle {
    var color: Color = Palette.ink
    var height: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 18)
            .frame(minHeight: height)
            .background(Palette.fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - Small parts

/// Heading over a group of rows.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(Palette.ink)
            .textCase(nil)
    }
}

/// A small grey label over a heavy value.
struct StatTile: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Palette.inkSoft)
            Text(value)
                .font(.headline.weight(.bold).monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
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
            .background(Palette.fill, in: Capsule())
            .foregroundStyle(Palette.inkSoft)
    }
}

/// What the flight is for: a small coloured capsule with white lettering.
struct ActivityBadge: View {
    let activity: FocusActivity

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: activity.symbol).imageScale(.small)
            Text(activity.title)
        }
        .font(.caption.weight(.bold))
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(activity.color.strongFill, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(activity.title)
    }
}

/// A small coloured tag in capitals, such as BOARDING or LANDED.
struct StatusTag: View {
    let text: String
    let fill: Color

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.heavy))
            .tracking(0.6)
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(fill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .accessibilityLabel(text)
    }
}

/// The amber sign over an airport on the map, with a dot on the airport itself.
struct AirportTag: View {
    let code: String

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "airplane").font(.subheadline.weight(.bold))
                Text(code).font(.headline.weight(.bold))
            }
            .foregroundStyle(Palette.onAmber)
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Palette.amber, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Circle()
                .fill(Palette.amber)
                .frame(width: 9, height: 9)
                .overlay { Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 1.5) }
        }
        .fixedSize()
        .dynamicTypeSize(.large)
        .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(code)
    }
}
