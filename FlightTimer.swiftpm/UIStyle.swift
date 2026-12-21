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
    /// The quiet rounded surface behind every value tile.
    func tileSurface() -> some View {
        background(Color.primary.opacity(0.07),
                   in: RoundedRectangle(cornerRadius: UIStyle.tileRadius, style: .continuous))
    }

    /// The main floating panel.
    func panelSurface(isSidebar: Bool) -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: UIStyle.panelRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: UIStyle.panelRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(isSidebar ? 0.2 : 0.12), radius: 14, y: 2)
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
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Text(value)
                .font(.headline.monospacedDigit())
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
            .background(size.color.opacity(0.16), in: Capsule())
            .foregroundStyle(size.color.legible)
    }
}
