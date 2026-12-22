import SwiftUI

/// Znak manewru w kolorowej soczewce, wspólny dla prowadzenia, planowania i AR.
struct ManeuverLens: View {
    let maneuver: Maneuver?
    var size: CGFloat = 52
    var filled = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.34, style: .continuous)
        ManeuverIcon(type: maneuver?.type, fallbackSymbol: maneuver?.iconName ?? "arrow.up",
                     size: size * 0.58, roundabout: maneuver?.roundabout)
            .foregroundStyle(filled ? Color.astraOnAccent : Color.accentColor)
            .frame(width: size, height: size)
            .background {
                if filled {
                    shape.fill(Color.accentColor.gradient)
                } else {
                    shape.fill(Color.accentColor.opacity(0.15))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}
