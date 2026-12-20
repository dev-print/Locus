import SwiftUI

enum LocusTheme {
    /// Deep blue primary accent matching the clean reference screens.
    static let accent = Color(red: 0.082, green: 0.353, blue: 0.612)       // #155A9C
    static let accentDark = Color(red: 0.051, green: 0.145, blue: 0.251)   // #0D2540
    static let accentSecondary = Color(red: 0.941, green: 0.569, blue: 0.137) // #F09123
    static let danger = Color(red: 0.878, green: 0.267, blue: 0.247)       // #E0443F
    static let routeStart = Color(red: 0.133, green: 0.725, blue: 0.369)   // #22B95E
    static let routeMid = Color(red: 0.957, green: 0.620, blue: 0.043)     // #F49E0B
    static let routeEnd = Color(red: 0.878, green: 0.267, blue: 0.247)     // #E0443F

    static let surface = Color.white
    static let surfaceMuted = Color(red: 0.941, green: 0.953, blue: 0.965) // #F0F3F6
    static let border = Color(red: 0.824, green: 0.855, blue: 0.890)       // #D2DAE3
    static let textPrimary = Color(red: 0.051, green: 0.145, blue: 0.251)  // #0D2540
    static let textSecondary = Color(red: 0.443, green: 0.486, blue: 0.537) // #717C89
    static let panelStroke = Color.black.opacity(0.06)

    static let statusGood = Color(red: 0.133, green: 0.725, blue: 0.369)
    static let statusWarn = Color(red: 0.957, green: 0.620, blue: 0.043)
    static let statusBad = Color(red: 0.878, green: 0.267, blue: 0.247)
}

enum LocusGlassStyle {
    case regular
    case clear
    case interactive
}

/// Clean floating card surface matching the reference screenshots.
struct LocusGlassModifier<S: Shape>: ViewModifier {
    var style: LocusGlassStyle
    var shape: S
    var tint: Color?

    func body(content: Content) -> some View {
        content
            .background {
                shape.fill(tint ?? LocusTheme.surface)
                    .shadow(color: Color.black.opacity(0.08), radius: 16, x: 0, y: 6)
            }
            .overlay(shape.stroke(LocusTheme.panelStroke, lineWidth: 1))
            .contentShape(shape)
    }
}

struct LocusSecondaryButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? LocusTheme.accent : LocusTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? LocusTheme.accent.opacity(0.10) : LocusTheme.surfaceMuted)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? LocusTheme.accent.opacity(0.55) : LocusTheme.border, lineWidth: 1)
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
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(color)
            )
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
