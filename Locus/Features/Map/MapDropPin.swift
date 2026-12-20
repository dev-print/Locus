import MapKit
import SwiftUI

/// Clean blue target pin matching the Teleport reference screenshot, with remove menu & drag.
struct MapDropPin: View {
    var selected: Bool
    var isDragging: Bool
    var onSelect: () -> Void
    var onRemove: () -> Void
    var onDragBegan: () -> Void
    var onDragMoved: (CGPoint) -> Void
    var onDragEnded: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if selected && !isDragging {
                Button(action: onRemove) {
                    Label("Remove Pin", systemImage: "trash.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(LocusTheme.danger)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .locusGlass(.regular, in: Capsule())
                .contentShape(Capsule())
                .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
            }

            VStack(spacing: 0) {
                Rectangle()
                    .fill(LocusTheme.accent)
                    .frame(width: 2.5, height: 10)
                    .clipShape(Capsule())

                ZStack {
                    Circle()
                        .fill(Color.white)
                        .frame(width: isDragging ? 32 : 28, height: isDragging ? 32 : 28)
                    Circle()
                        .stroke(LocusTheme.accent, lineWidth: 3)
                        .frame(width: isDragging ? 32 : 28, height: isDragging ? 32 : 28)
                    Circle()
                        .fill(LocusTheme.accent)
                        .frame(width: 7, height: 7)
                }
                .shadow(color: Color.black.opacity(0.18), radius: isDragging ? 8 : 4, y: 2)
            }
            .scaleEffect(isDragging ? 1.12 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .gesture(dragGesture)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: selected)
        .animation(.easeOut(duration: 0.15), value: isDragging)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(selected ? "Selected pin" : "Target pin")
        .accessibilityHint("Tap to show remove. Touch and hold to drag.")
    }

    private var dragGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                switch value {
                case .first(true):
                    break
                case .second(true, let drag):
                    if let drag {
                        if !isDragging {
                            onDragBegan()
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        }
                        onDragMoved(drag.location)
                    }
                default:
                    break
                }
            }
            .onEnded { _ in
                onDragEnded()
            }
    }
}
