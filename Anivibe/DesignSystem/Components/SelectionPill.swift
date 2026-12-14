import SwiftUI

/// The label can stay compact while the full 44 pt hit target remains tappable.
struct SelectionPill: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    let selected: Bool

    var body: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).font(.caption.bold()).accessibilityHidden(true)
            }
            Text(title)
            if let count {
                Text(String(count))
                    .font(.caption.bold().monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((selected ? Theme.onAccent : Theme.textSecondary).opacity(0.14), in: Capsule())
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(selected ? Theme.onAccent : Theme.textPrimary)
        .lineLimit(1)
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(selected ? Theme.accent : Theme.surfaceElevated, in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(minHeight: 48)
            .glassControl(in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous),
                          tint: Theme.accent, fallback: Theme.accent)
            .opacity(isEnabled ? (configuration.isPressed ? 0.84 : 1) : 0.55)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(AppMotion.press(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
