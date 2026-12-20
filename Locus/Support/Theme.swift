import SwiftUI
import UIKit

enum LocusTheme {
    /// Deep blue primary accent matching the clean reference screens.
    static let accent = Color(red: 0.082, green: 0.353, blue: 0.612)       // #155A9C
    static let accentDark = Color(red: 0.051, green: 0.145, blue: 0.251)   // #0D2540
    static let accentSecondary = Color(red: 0.941, green: 0.569, blue: 0.137) // #F09123
    static let danger = Color(red: 0.878, green: 0.267, blue: 0.247)       // #E0443F
    static let routeStart = Color(red: 0.133, green: 0.725, blue: 0.369)   // #22B95E
    static let routeMid = Color(red: 0.957, green: 0.620, blue: 0.043)     // #F49E0B
    static let routeEnd = Color(red: 0.878, green: 0.267, blue: 0.247)     // #E0443F

    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.11, green: 0.13, blue: 0.16, alpha: 1.0)
            : UIColor.white
    })

    static let surfaceMuted = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.20, green: 0.23, blue: 0.28, alpha: 0.72)
            : UIColor(red: 0.941, green: 0.953, blue: 0.965, alpha: 0.78)
    })

    static let border = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.18)
            : UIColor.white.withAlphaComponent(0.65)
    })

    static let textPrimary = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.945, green: 0.961, blue: 0.976, alpha: 1.0) // #F1F5F9
            : UIColor(red: 0.051, green: 0.145, blue: 0.251, alpha: 1.0) // #0D2540
    })

    static let textSecondary = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.580, green: 0.639, blue: 0.722, alpha: 1.0) // #94A3B8
            : UIColor(red: 0.380, green: 0.427, blue: 0.482, alpha: 1.0) // #616D7B
    })

    static let panelStroke = border

    static let statusGood = Color(red: 0.133, green: 0.725, blue: 0.369)
    static let statusWarn = Color(red: 0.957, green: 0.620, blue: 0.043)
    static let statusBad = Color(red: 0.878, green: 0.267, blue: 0.247)
}

enum LocusGlassStyle {
    case regular
    case clear
    case interactive
}

/// Liquid Glass on iOS 26+; adaptive frosted ultraThinMaterial fallback on iOS 18–25.
struct LocusGlassModifier<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var style: LocusGlassStyle
    var shape: S
    var tint: Color?

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(glass, in: shape)
                .contentShape(shape)
        } else {
            let isDark = colorScheme == .dark
            content
                .background {
                    shape.fill(.ultraThinMaterial)
                    if let tint {
                        shape.fill(tint.opacity(0.28))
                    } else if isDark {
                        shape.fill(Color.black.opacity(style == .clear ? 0.18 : 0.34))
                    } else {
                        shape.fill(Color.white.opacity(style == .clear ? 0.22 : 0.48))
                    }
                }
                .overlay(
                    shape.stroke(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.28), Color.white.opacity(0.06)]
                                : [Color.white.opacity(0.85), Color.white.opacity(0.25)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(color: Color.black.opacity(isDark ? 0.32 : 0.10), radius: 18, x: 0, y: 8)
                .contentShape(shape)
        }
    }

    @available(iOS 26.0, *)
    private var glass: Glass {
        var g: Glass = style == .clear ? .clear : .regular
        if style == .interactive { g = g.interactive() }
        if let tint { g = g.tint(tint) }
        return g
    }
}

struct LocusSecondaryButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? LocusTheme.accent : LocusTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isSelected
                            ? LocusTheme.accent.opacity(isDark ? 0.28 : 0.14)
                            : (isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.55))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected
                            ? LocusTheme.accent.opacity(0.65)
                            : (isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.70)),
                        lineWidth: 1
                    )
            )
            .opacity(configuration.isPressed ? 0.78 : 1.0)
    }
}

struct LocusPrimaryButtonStyle: ButtonStyle {
    var color: Color = LocusTheme.accent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(color.opacity(0.95))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
            )
            .shadow(color: color.opacity(0.28), radius: 8, x: 0, y: 4)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
    }
}

extension View {
    func locusGlass<S: Shape>(
        _ style: LocusGlassStyle = .regular,
        tint: Color? = nil,
        in shape: S
    ) -> some View {
        modifier(LocusGlassModifier(style: style, shape: shape, tint: tint))
    }

    func locusGlass(_ style: LocusGlassStyle = .regular, tint: Color? = nil) -> some View {
        locusGlass(style, tint: tint, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
