import SwiftUI

extension ParkingArrivalFee {
    var tint: Color {
        switch self {
        case .free, .outsidePaidHours: .astraSuccess
        case .paid, .timeDependent: .astraInfo
        case .unknown: .naviTextSecondary
        }
    }
}

struct DestinationParkingRow: View {
    let option: DestinationParkingOption

    var body: some View {
        HStack(spacing: 12) {
            AstraIconTile(symbol: "parkingsign", tint: option.fee.tint, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(option.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .lineLimit(1)
                Text(option.details)
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 6)
            if let minutes = option.walkingMinutes {
                HStack(spacing: 4) {
                    Image(systemName: "figure.walk").accessibilityHidden(true)
                    Text("\(minutes) min").monospacedDigit()
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.naviTextPrimary)
                .fixedSize()
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.title)
        .accessibilityValue("\(option.details), \(option.walkingText)")
    }
}

/// Karta nad mapą tuż przed dojazdem. Znika sama, więc nie wymaga reakcji kierowcy.
struct DestinationParkingCard: View {
    let options: [DestinationParkingOption]
    let select: (DestinationParkingOption) -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DestinationCardHeader(title: "Gdzie zaparkować?", dismiss: dismiss)
            ForEach(options) { option in
                Button { select(option) } label: { DestinationParkingRow(option: option) }
                    .buttonStyle(.astraPress)
                    .accessibilityHint("Prowadzi na ten parking")
            }
        }
        .padding(14)
        .frame(maxWidth: 560, alignment: .leading)
        .astraPanel(radius: AstraGlass.Radius.sheet, density: 0.6)
    }
}

struct ArrivalHoursCard: View {
    let notice: ArrivalHoursNotice
    let placeName: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AstraIconTile(symbol: "clock.badge.exclamationmark", tint: .astraWarning, size: 44, filled: true)
            VStack(alignment: .leading, spacing: 1) {
                Text(notice.title)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(Color.naviTextPrimary)
                Text(placeName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.naviTextPrimary)
                    .lineLimit(1)
                Text(notice.message)
                    .font(.subheadline)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            AstraIconButton("Zamknij", symbol: "xmark", action: dismiss)
        }
        .padding(14)
        .frame(maxWidth: 560, alignment: .leading)
        .astraPanel(radius: AstraGlass.Radius.sheet, density: 0.6)
    }
}

private struct DestinationCardHeader: View {
    let title: String
    let dismiss: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(Color.naviTextPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            AstraIconButton("Zamknij", symbol: "xmark", action: dismiss)
        }
    }
}

extension ContentView {
    @ViewBuilder
    var destinationAdviceCard: some View {
        switch navigationStore.state.destinationCard {
        case .hours?:
            if let notice = navigationStore.state.arrivalHoursNotice {
                ArrivalHoursCard(notice: notice, placeName: advisedPlaceName,
                                 dismiss: navigationStore.withdrawDestinationCard)
            }
        case .parking?:
            if let suggestions = navigationStore.state.destinationParkingSuggestions {
                DestinationParkingCard(options: suggestions.shortlist, select: chooseDestinationParking,
                                       dismiss: navigationStore.withdrawDestinationCard)
            }
        case nil:
            EmptyView()
        }
    }

    private var advisedPlaceName: String {
        (navigationStore.state.placeBeyondParking ?? navigationStore.state.destination)?.name ?? "Cel podróży"
    }

    private func chooseDestinationParking(_ option: DestinationParkingOption) {
        Task { await navigationStore.selectDestinationParking(option) }
    }

    @ViewBuilder
    var arrivalHoursAdvice: some View {
        if let notice = navigationStore.state.arrivalHoursNotice {
            AstraNotice(notice.title, message: notice.message, symbol: "clock.badge.exclamationmark",
                        tint: .astraWarning) { EmptyView() }
        }
    }

    /// Kierowca jedzie na wybrany parking, a nie prosto do celu.
    @ViewBuilder
    var parkingChoiceAdvice: some View {
        if let place = navigationStore.state.placeBeyondParking {
            AstraNotice("Z parkingu do: \(place.name)",
                        message: navigationStore.state.parkingChoice?.walkingText,
                        symbol: "figure.walk", tint: .astraInfo) {
                AstraActionButton("Jedź prosto do celu", kind: .secondary) {
                    Task { await navigationStore.cancelParkingChoice() }
                }
            }
        }
    }

    private var previewParking: [DestinationParkingOption] {
        guard navigationStore.state.transportMode == .car, navigationStore.state.status == .routePreview,
              let suggestions = navigationStore.state.destinationParkingSuggestions,
              !suggestions.leadsToOwnLot else { return [] }
        return suggestions.shortlist
    }

    /// Jedna linia w średnim panelu; lista jest po jego rozwinięciu.
    @ViewBuilder
    var previewParkingSummary: some View {
        if let nearest = previewParking.first {
            Button {
                guard !isMapBottomSheetDragging else { return }
                withAnimation(reduceMotion ? nil : AstraGlass.spring) { routePreviewDetent = .expanded }
            } label: {
                AstraRow("Parking przy celu", subtitle: "\(nearest.walkingText) · \(nearest.fee.title)",
                         symbol: "parkingsign", tint: nearest.fee.tint) {
                    AstraChevron(symbol: "chevron.up")
                }
                .astraCard(padding: 14)
            }
            .buttonStyle(.astraPress)
            .accessibilityHint("Pokazuje parkingi przy celu")
        }
    }

    @ViewBuilder
    var previewParkingList: some View {
        let options = previewParking
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                AstraSectionHeader("Parking przy celu", subtitle: "Bez danych o wolnych miejscach") { EmptyView() }
                ForEach(options) { option in
                    Button { chooseDestinationParking(option) } label: { DestinationParkingRow(option: option) }
                        .buttonStyle(.astraPress)
                        .accessibilityHint("Wyznacza trasę na ten parking")
                }
                Button("Pokaż wszystkie") { presentNearby(.parking, nearDestination: true) }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: AstraGlass.target)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .astraCard(padding: 14)
        }
    }

    @ViewBuilder
    var arrivalWalkPrompt: some View {
        if navigationStore.state.status == .arrived, let place = navigationStore.state.placeBeyondParking {
            AstraNotice("Teraz pieszo do: \(place.name)",
                        message: navigationStore.state.parkingChoice?.walkingText,
                        symbol: "figure.walk", tint: .accentColor) {
                AstraActionButton("Prowadź pieszo", symbol: "figure.walk") {
                    Task { await navigationStore.walkToPlaceBeyondParking() }
                }
            }
        }
    }
}
