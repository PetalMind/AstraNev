import SwiftUI

/// Driving speed, posted limit and the distance to a known change.
struct DrivingSpeedInstrument: View {
    @ScaledMetric(relativeTo: .largeTitle) private var speedFontSize: CGFloat = 30
    @ScaledMetric(relativeTo: .caption) private var unitFontSize: CGFloat = 11
    @ScaledMetric(relativeTo: .headline) private var detailScale: CGFloat = 1

    let speed: Int?
    let limit: Int?
    let exceedsLimit: Bool
    var condensed = false
    /// Znak nad prędkością: wąska kolumna przy krawędzi mapy.
    var vertical = false
    var remainingDistanceText: String?

    static func remainingDistanceLabel(_ meters: Double?) -> String? {
        guard let meters, meters.isFinite, meters > 0 else { return nil }
        return PolishRegionalFormat.distance(max(1, meters))
    }

    var body: some View {
        Group {
            if vertical {
                VStack(spacing: 6) {
                    limitSign
                    currentSpeed
                }
                .padding(.horizontal, 8)
                .padding(.top, limit == nil ? 10 : 8)
                .padding(.bottom, 10)
            } else {
                HStack(spacing: condensed ? 8 : 12) {
                    currentSpeed
                    limitSign
                }
                .padding(.leading, condensed ? 12 : 16)
                .padding(.trailing, limit == nil ? (condensed ? 12 : 16) : 8)
                .padding(.vertical, 8)
            }
        }
        .astraPanel(radius: 30, density: 0.6)
        .overlay {
            if exceedsLimit {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(Color.astraDanger, lineWidth: 2.5)
            }
        }
        .fixedSize()
    }

    private var currentSpeed: some View {
        VStack(spacing: -2) {
            ZStack {
                // Rezerwujemy trzy cyfry, żeby zmiana prędkości nie zmieniała rozmiaru panelu.
                Text("888")
                    .hidden()
                    .accessibilityHidden(true)
                Text(speed.map { $0.formatted(.number.locale(PolishRegionalFormat.locale)) } ?? "—")
                    .contentTransition(.numericText())
            }
            .font(.system(size: speedFontSize, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(exceedsLimit ? Color.astraDanger : Color.naviTextPrimary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            Text("km/h")
                .font(.system(size: unitFontSize, weight: .semibold))
                .foregroundStyle(Color.naviTextSecondary)
        }
    }

    @ViewBuilder
    private var limitSign: some View {
        if let limit {
            VStack(spacing: 3) {
                DrivingSpeedLimitLayout(minimumDiameter: (condensed ? 46 : 52) * detailScale,
                                        inset: 7 * detailScale) {
                    ZStack {
                        Text("888")
                            .hidden()
                            .accessibilityHidden(true)
                        Text(limit.formatted(.number.locale(PolishRegionalFormat.locale)))
                    }
                    .font(.system(size: (condensed ? 17 : 19) * detailScale,
                                  weight: .bold).monospacedDigit())
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .fixedSize()
                }
                .background(.white, in: Circle())
                .overlay(Circle().strokeBorder(Color(naviHex: NaviAstraColorPalette.roadSignRed), lineWidth: 4))
                if let remainingDistanceText {
                    Text(remainingDistanceText)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.naviTextPrimary)
                        .fixedSize()
                }
            }
        }
    }
}

/// Measures the complete label before sizing its circular road sign.
/// A fixed outer frame can otherwise truncate three digits before rendering.
private struct DrivingSpeedLimitLayout: Layout {
    let minimumDiameter: CGFloat
    let inset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let label = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        let diameter = max(minimumDiameter, max(label.width, label.height) + 2 * inset)
        return CGSize(width: diameter, height: diameter)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY),
                              anchor: .center, proposal: .unspecified)
    }
}
