import SwiftUI

/// Pytanie o zmianę trasy. Pasek pokazuje, ile czasu zostało na odpowiedź.
struct RouteOfferCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let offer: RouteOffer
    let accept: () -> Void
    let dismiss: () -> Void

    private var isFaster: Bool { offer.difference?.isFaster == true }
    private var tint: Color { isFaster ? .astraSuccess : .astraRoute }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                AstraIconTile(symbol: "arrow.triangle.branch", tint: tint, size: 44, filled: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(offer.title)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.naviTextPrimary)
                    Text(offer.message)
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(2)
                    if let details = offer.details {
                        Text(details)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 10) {
                AstraActionButton("Zostań", kind: .secondary, action: dismiss)
                    .accessibilityHint("Prowadzenie zostaje na obecnej trasie")
                AstraActionButton("Zmień", symbol: "checkmark", action: accept)
                    .accessibilityHint("Prowadzenie przechodzi na proponowaną trasę")
            }

            TimelineView(.periodic(from: offer.startedAt, by: reduceMotion ? 1 : 0.1)) { context in
                let total = max(1, offer.expiresAt.timeIntervalSince(offer.startedAt))
                let left = max(0, min(1, offer.expiresAt.timeIntervalSince(context.date) / total))
                GeometryReader { proxy in
                    Capsule().fill(tint.opacity(0.2))
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint).frame(width: proxy.size.width * left)
                        }
                }
                .frame(height: 4)
            }
            .accessibilityHidden(true)
        }
        .padding(14)
        .frame(maxWidth: 560, alignment: .leading)
        .astraPanel(radius: AstraGlass.Radius.sheet, density: 0.6)
    }
}
