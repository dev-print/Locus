import SwiftUI

struct JoystickPad: View {
    var onChange: (CGVector) -> Void

    @State private var dragOffset: CGSize = .zero
    private let outerSize: CGFloat = 126
    private let thumbSize: CGFloat = 56
    private let maxOffset: CGFloat = 34

    var body: some View {
        ZStack {
            Circle()
                .fill(LocusTheme.surfaceMuted)
                .frame(width: outerSize, height: outerSize)

            Circle()
                .fill(LocusTheme.accent)
                .frame(width: thumbSize, height: thumbSize)
                .shadow(color: LocusTheme.accent.opacity(0.28), radius: 6, x: 0, y: 2)
                .offset(dragOffset)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let limited = clamp(value.translation, radius: maxOffset)
                    dragOffset = limited
                    onChange(CGVector(dx: limited.width / maxOffset, dy: limited.height / maxOffset))
                }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.72)) {
                        dragOffset = .zero
                    }
                    onChange(.zero)
                }
        )
        .accessibilityLabel("Movement joystick")
    }

    private func clamp(_ translation: CGSize, radius: CGFloat) -> CGSize {
        let length = sqrt(translation.width * translation.width + translation.height * translation.height)
        guard length > radius else { return translation }
        let scale = radius / length
        return CGSize(width: translation.width * scale, height: translation.height * scale)
    }
}
