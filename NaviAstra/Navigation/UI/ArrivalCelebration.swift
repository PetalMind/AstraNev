import SwiftUI

/// Dotarcie do celu: szklana soczewka z ptaszkiem i jeden wyrzut konfetti.
struct ArrivalCelebration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var burstFinished = false
    private static let palette: [Color] = [.astraRoute, .astraWarning, .accentColor, .astraSuccess]
    private let pieces = (0..<14).map { index -> ArrivalConfettiPiece in
        let angle: Double = Double(index) / 14 * 2 * Double.pi
        let radius: Double = index.isMultiple(of: 2) ? 132 : 96
        return ArrivalConfettiPiece(id: index,
                                    x: CGFloat(cos(angle) * radius),
                                    y: CGFloat(sin(angle) * 44),
                                    angle: Double(index * 53 % 180) - 90)
    }

    var body: some View {
        ZStack {
            ForEach(pieces) { piece in
                Capsule()
                    .fill(Self.palette[piece.id % Self.palette.count].gradient)
                    .frame(width: 11, height: 5)
                    .rotationEffect(.degrees(appeared ? piece.angle : 0))
                    .offset(x: appeared ? piece.x : piece.x * 0.15, y: appeared ? piece.y : 10)
                    .scaleEffect(burstFinished ? 0.6 : 1)
                    .opacity(reduceMotion ? 0 : (appeared && !burstFinished ? 0.9 : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.7).delay(Double(piece.id % 3) * 0.04), value: appeared)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: burstFinished)
            }

            Circle()
                .fill(Color.astraSuccess.opacity(0.16))
                .frame(width: 104, height: 104)
                .scaleEffect(appeared ? 1 : 0.5)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.65), value: appeared)
            Circle()
                .fill(Color.astraSuccess.gradient)
                .overlay {
                    Circle().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.8), .white.opacity(0.05), .white.opacity(0.3)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
                }
                .frame(width: 74, height: 74)
                .shadow(color: Color.astraSuccess.opacity(0.4), radius: 18, y: 8)
                .scaleEffect(appeared ? 1 : 0.55)
                .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.62), value: appeared)
            ArrivalCheckmark()
                .trim(from: 0, to: appeared ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 31, height: 24)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.32).delay(0.18), value: appeared)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        .task {
            guard !appeared else { return }
            appeared = true
            guard !reduceMotion else { return }
            do {
                try await Task.sleep(for: .milliseconds(850))
                burstFinished = true
            } catch { }
        }
    }
}

private struct ArrivalCheckmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.height * 0.5))
        path.addLine(to: CGPoint(x: rect.width * 0.36, y: rect.height * 0.9))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.1))
        return path
    }
}

/// Each section appears once; live trip updates do not replay the entrance.
struct ArrivalSectionEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    var delay: Double = 0

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 12)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.38).delay(delay), value: appeared)
            .onAppear { appeared = true }
    }
}

private struct ArrivalConfettiPiece: Identifiable {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let angle: Double
}
