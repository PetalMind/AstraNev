#if os(iOS)
import SwiftUI

/// Input bars follow measured microphone energy, rather than a repeating animation.
struct VoiceActivityIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let level: Double
    let listening: Bool
    let speaking: Bool
    let processing: Bool

    var body: some View {
        Group {
            if processing {
                ProgressView().tint(Color.accentColor)
            } else if listening {
                HStack(spacing: 5) {
                    ForEach(0..<Self.envelope.count, id: \.self) { index in
                        Capsule()
                            .fill(LinearGradient(colors: [.accentColor, .astraRoute],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: 4, height: barHeight(at: index))
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: level)
            } else {
                Image(systemName: speaking ? "speaker.wave.2.fill" : "mic.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .accessibilityHidden(true)
    }

    private static let envelope: [Double] = [0.25, 0.4, 0.62, 0.8, 0.95, 1, 0.95, 0.8, 0.62, 0.4, 0.25]

    private func barHeight(at index: Int) -> CGFloat {
        let energy = level.isFinite ? min(1, max(0, level)) : 0
        return 5 + 32 * energy * Self.envelope[index]
    }
}
#endif
