import Foundation
import SwiftUI

struct PlaceDetailsAttributesSection: View {
    let details: PlaceDetails
    @Binding var showHours: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasBrand, let brand = details.brand ?? details.operatorName {
                detailGroup("Operator / marka") {
                    Label(brand, systemImage: "building.2")
                        .font(.subheadline)
                }
            }

            if hasAmenities {
                detailGroup("Udogodnienia") {
                    if let wheelchair = details.wheelchair.flatMap(wheelchairTitle) {
                        Label(wheelchair, systemImage: "figure.roll")
                            .font(.subheadline)
                    }
                    if hasWiFi {
                        Label("Wi-Fi", systemImage: "wifi").font(.subheadline)
                    }
                    if offers(details.toilets) {
                        Label("Toaleta", systemImage: "toilet").font(.subheadline)
                    }
                    if offers(details.takeaway) {
                        Label("Na wynos", systemImage: "takeoutbag.and.cup.and.straw").font(.subheadline)
                    }
                    if offers(details.delivery) {
                        Label("Dostawa", systemImage: "bicycle").font(.subheadline)
                    }
                    if hasOutdoorSeating {
                        Label("Miejsca na zewnątrz", systemImage: "sun.max").font(.subheadline)
                    }
                }
            }

            if let cuisine {
                detailGroup("Kuchnia") {
                    Label(cuisine.prefix(1).uppercased() + cuisine.dropFirst(), systemImage: "fork.knife")
                        .font(.subheadline)
                }
            }

            if let sockets = details.chargingSockets, !sockets.isEmpty {
                detailGroup("Złącza ładowania") {
                    ForEach(sockets, id: \.self) { socket in
                        Label(socket, systemImage: "ev.plug.ac.type.2").font(.subheadline)
                    }
                }
            }

            if let payments = details.paymentMethods, !payments.isEmpty {
                detailGroup("Płatność") {
                    let text = payments.joined(separator: ", ")
                    Label(text.prefix(1).uppercased() + text.dropFirst(), systemImage: "creditcard")
                        .font(.subheadline)
                }
            }

            if parkingTitle != nil || details.osmParking != nil || offers(details.driveThrough) {
                detailGroup("Parking i dojazd") {
                    if let parking = parkingTitle {
                        Label("Parking: \(parking)", systemImage: "parkingsign.circle").font(.subheadline)
                    }
                    if let parking = details.osmParking {
                        PlaceParkingInformationSection(parking: parking, details: details, showHours: $showHours)
                    }
                    if offers(details.driveThrough) {
                        Label("Obsługa bez wysiadania z auta", systemImage: "car.side")
                            .font(.subheadline)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hasBrand: Bool {
        guard let brand = details.brand ?? details.operatorName else { return false }
        return brand != details.name
    }

    private var hasAmenities: Bool {
        details.wheelchair.flatMap(wheelchairTitle) != nil || hasWiFi || hasOutdoorSeating ||
            offers(details.toilets) || offers(details.takeaway) || offers(details.delivery)
    }

    private var hasWiFi: Bool {
        details.internetAccess?.lowercased().split(separator: ";").contains {
            ["wlan", "wifi", "yes"].contains($0.trimmingCharacters(in: .whitespaces))
        } == true
    }

    /// Terraces and gardens are described by their kind instead of a plain "yes".
    private var hasOutdoorSeating: Bool {
        guard let value = details.outdoorSeating?.lowercased(), !value.isEmpty else { return false }
        return value != "no"
    }

    private var cuisine: String? { details.cuisine.flatMap(OSMValueText.cuisine) }

    private var parkingTitle: String? {
        details.osmParking == nil ? details.parking.flatMap(OSMValueText.parkingType) : nil
    }

    private func offers(_ value: String?) -> Bool {
        ["yes", "only", "designated", "customers"].contains(value?.lowercased() ?? "")
    }

    @ViewBuilder
    private func detailGroup<Content: View>(_ title: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.naviTextPrimary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .astraCard(radius: AstraGlass.Radius.tile)
    }

    private func wheelchairTitle(_ value: String) -> String? {
        switch value.lowercased() {
        case "yes", "designated": "Dostęp dla wózków"
        case "limited": "Ograniczony dostęp dla wózków"
        case "no": "Brak dostępu dla wózków"
        default: nil
        }
    }
}

struct PlaceDetailsCompactAttributesSection: View {
    let details: PlaceDetails
    var isLoading = false
    @Binding var showHours: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let rawHours = details.openingHours, !rawHours.isEmpty,
               details.osmParking?.openingHours == nil {
                PlaceDetailsOpeningHoursSection(
                    rawHours: rawHours,
                    coordinate: details.coordinate,
                    countryCode: details.countryCode,
                    timeZoneIdentifier: details.timeZoneIdentifier,
                    isExpanded: $showHours)
            }

            if let rawURL = details.openingHoursURL,
               let url = URL(string: rawURL), ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                Link("Godziny na stronie miejsca", destination: url)
                    .font(.subheadline)
            }
            if !isLoading, details.openingHours?.isEmpty != false,
               details.osmParking?.openingHours?.isEmpty != false {
                Label("Godziny otwarcia niedostępne", systemImage: "clock.badge.questionmark")
                    .font(.subheadline)
                    .foregroundStyle(Color.naviTextSecondary)
            }

            if details.osmParking == nil, let parking = details.parking.flatMap(OSMValueText.parkingType) {
                Label("Parking: \(parking)", systemImage: "parkingsign.circle")
                    .font(.subheadline)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            if let parking = details.osmParking {
                HStack(alignment: .top, spacing: 8) {
                    Label("Parking · \(parking.tariff.status.title)", systemImage: "parkingsign.circle")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if let availableSpaces = parking.availableSpaces {
                        AstraBadge(title: "Wolne: \(availableSpaces)", tint: .astraSuccess)
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.naviTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PlaceDetailsOpeningHoursSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rawHours: String
    let coordinate: Coordinate?
    let countryCode: String?
    let timeZoneIdentifier: String?
    @Binding var isExpanded: Bool
    @State private var presentation: OpeningHoursPresentation?

    private var evaluationKey: String {
        [rawHours, countryCode ?? "", timeZoneIdentifier ?? "",
         coordinate.map { String($0.latitude) } ?? "", coordinate.map { String($0.longitude) } ?? ""]
            .joined(separator: "|")
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            hoursContent(at: context.date)
                .task(id: evaluationKey + "/" + String(Int(context.date.timeIntervalSince1970 / 60))) {
                    let evaluated = await PlaceOpeningHours(rawValue: rawHours, coordinate: coordinate,
                                                            countryCode: countryCode,
                                                            timeZoneIdentifier: timeZoneIdentifier)
                        .presentation(at: context.date)
                    guard !Task.isCancelled else { return }
                    presentation = evaluated
                }
        }
    }

    private func isToday(_ index: Int, at date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        return (calendar.component(.weekday, from: date) + 5) % 7 == index
    }

    private func hoursContent(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : AstraGlass.spring) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 11) {
                    hoursStatus
                    Spacer(minLength: 6)
                    AstraChevron(symbol: isExpanded ? "chevron.up" : "chevron.down")
                }
                .frame(minHeight: AstraGlass.target)
                .contentShape(Rectangle())
            }
            .buttonStyle(.astraPress)
            .accessibilityHint("Rozwiń lub zwiń tygodniowe godziny otwarcia")
            .accessibilityValue(isExpanded ? "Rozwinięte" : "Zwinięte")
            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    if let rows = presentation?.weeklyRows {
                        ForEach(Array(rows.enumerated()), id: \.offset) { item in
                            let today = isToday(item.offset, at: date)
                            HStack {
                                Text(item.element.day)
                                Spacer(minLength: 8)
                                Text(item.element.hours).monospacedDigit().multilineTextAlignment(.trailing)
                            }
                            .font(.subheadline.weight(today ? .bold : .regular))
                            .foregroundStyle(today ? Color.naviTextPrimary : Color.naviTextSecondary)
                            .accessibilityElement(children: .combine)
                        }
                    } else {
                        if let failure = presentation?.failure {
                            AstraFootnote(failure.errorDescription ?? "Godziny niedostępne")
                        }
                        AstraFootnote(OSMValueText.schedule(rawHours)).textSelection(.enabled)
                    }
                    AstraFootnote("Godziny mogą się różnić w święta.")
                }
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraPlate(radius: AstraGlass.Radius.tile)
    }

    @ViewBuilder
    private var hoursStatus: some View {
        if let status = presentation?.statusText {
            let isOpen = status.hasPrefix("Otwarte")
            HStack(spacing: 10) {
                Circle()
                    .fill(isOpen ? Color.astraSuccess : Color.astraWarning)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text(status).font(.headline).foregroundStyle(Color.naviTextPrimary)
            }
        } else if let failure = presentation?.failure {
            VStack(alignment: .leading, spacing: 2) {
                Text("Godziny podane · status nieznany").font(.headline).foregroundStyle(Color.naviTextPrimary)
                AstraFootnote(failure.errorDescription ?? "Nie udało się obliczyć statusu otwarcia")
            }
            .multilineTextAlignment(.leading)
        } else {
            Label(presentation?.isAvailable == true ? "Godziny niepewne" : "Godziny otwarcia",
                  systemImage: presentation?.isAvailable == true ? "questionmark.circle" : "clock")
                .font(.headline)
                .foregroundStyle(Color.naviTextPrimary)
        }
    }
}

private struct PlaceParkingInformationSection: View {
    let parking: ParkingInformation
    let details: PlaceDetails
    @Binding var showHours: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Warunki parkowania", systemImage: "parkingsign.circle.fill")
                .font(.subheadline.weight(.semibold))

            parkingRow("Opłaty", parking.tariff.status.title)
            if let freeMinutes = parking.tariff.freeMinutes {
                parkingRow("Bezpłatnie", "pierwsze \(durationText(minutes: freeMinutes))")
            }
            if let hourlyRate = parking.tariff.hourlyRate {
                parkingRow("Stawka godzinowa", parkingPriceText(hourlyRate))
            } else if let charge = parking.tariff.chargeDescription {
                parkingRow("Taryfa", OSMValueText.price(charge))
            }
            if let firstHourRate = parking.tariff.firstHourRate {
                parkingRow("Pierwsza godzina", parkingPriceText(firstHourRate))
            }
            if let subsequentHourRate = parking.tariff.subsequentHourRate {
                parkingRow("Kolejna godzina", parkingPriceText(subsequentHourRate))
            }
            if let dailyRate = parking.tariff.dailyRate {
                parkingRow("Stawka dzienna", parkingPriceText(dailyRate))
            }
            if let feeCondition = parking.tariff.feeCondition {
                parkingRow("Opłata zależnie od warunków", OSMValueText.condition(feeCondition))
            }
            if let conditionalCharge = parking.tariff.conditionalCharge {
                parkingRow("Taryfa zależnie od warunków", OSMValueText.condition(conditionalCharge))
            }
            if let capacity = parking.capacity {
                parkingRow("Pojemność", "\(capacity) miejsc")
            }
            if let availableSpaces = parking.availableSpaces {
                parkingRow("Wolne miejsca", parking.capacity.map { "\(availableSpaces) / \($0)" } ?? "\(availableSpaces)")
            } else {
                parkingRow("Wolne miejsca", "brak danych na żywo")
            }
            if let maxStay = parking.maxStay {
                parkingRow("Maksymalny postój", parking.maxStayMinutes.map { durationText(minutes: $0) } ?? OSMValueText.maxStay(maxStay))
            }
            if let maxStay = parking.maxStayConditional {
                parkingRow("Limit postoju zależnie od warunków", OSMValueText.condition(maxStay))
            }
            if let access = parking.access.flatMap(OSMValueText.access) {
                parkingRow("Dostęp", access)
            }
            if let access = parking.accessConditional {
                parkingRow("Dostęp zależnie od warunków", OSMValueText.condition(access))
            }
            if let parkingType = parking.parkingType.flatMap(OSMValueText.parkingType) {
                parkingRow("Rodzaj", parkingType)
            }
            if let capacity = parking.disabledCapacity {
                parkingRow("Miejsca dostępne", "\(capacity) dla osób z niepełnosprawnością")
            }
            if parking.covered?.lowercased() == "yes" { parkingRow("Zadaszenie", "Zadaszony") }
            if parking.supervised?.lowercased() == "yes" { parkingRow("Nadzór", "Monitorowany lub strzeżony") }
            if let surface = parking.surface.flatMap(OSMValueText.surface) {
                parkingRow("Nawierzchnia", surface)
            }
            if let openingHours = parking.openingHours, !openingHours.isEmpty {
                PlaceParkingOpeningHoursDisclosure(
                    rawHours: openingHours,
                    details: details,
                    isExpanded: $showHours)
            }

            ForEach(parking.streetSides, id: \.side) { side in
                VStack(alignment: .leading, spacing: 4) {
                    Text(side.side.title + (side.parkingType.flatMap(OSMValueText.parkingType).map { " · \($0)" } ?? ""))
                        .font(.caption.weight(.semibold))
                    if let condition = side.parkingCondition { parkingRow("Zasada", OSMValueText.condition(condition)) }
                    if let condition = side.parkingConditionConditional { parkingRow("Zasada zależnie od warunków", OSMValueText.condition(condition)) }
                    if let fee = side.fee { parkingRow("Opłaty", OSMValueText.condition(fee)) }
                    if let charge = side.charge { parkingRow("Taryfa", OSMValueText.price(charge)) }
                    if let charge = side.chargeConditional { parkingRow("Taryfa zależnie od warunków", OSMValueText.condition(charge)) }
                    if let condition = side.feeCondition { parkingRow("Opłata zależnie od warunków", OSMValueText.condition(condition)) }
                    if let maxStay = side.maxStay { parkingRow("Maksymalny postój", OSMValueText.maxStay(maxStay)) }
                    if let maxStay = side.maxStayConditional { parkingRow("Limit zależnie od warunków", OSMValueText.condition(maxStay)) }
                    if let access = side.access.flatMap(OSMValueText.access) { parkingRow("Dostęp", access) }
                    if let hours = side.openingHours { parkingRow("Godziny", OSMValueText.schedule(hours)) }
                    if let restriction = side.restriction { parkingRow("Ograniczenie", OSMValueText.condition(restriction)) }
                    if let restriction = side.restrictionConditional { parkingRow("Ograniczenie zależnie od warunków", OSMValueText.condition(restriction)) }
                }
                .padding(.top, 3)
            }

            if parking.tariff.status == .unknown {
                Text("Brak informacji o opłacie w OSM nie oznacza, że parking jest bezpłatny.")
                    .font(.caption2)
                    .foregroundStyle(Color.naviTextSecondary)
            }
            Text(parking.dataSources.isEmpty
                 ? "Źródło taryfy: brak danych"
                 : "Źródło: " + parking.dataSources.map(\.title).joined(separator: ", "))
                .font(.caption2)
                .foregroundStyle(Color.naviTextSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func parkingRow(_ title: String, _ value: String) -> some View {
        AstraValueRow(title, value).textSelection(.enabled)
    }

    private func parkingPriceText(_ price: ParkingPrice) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "pl_PL")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let amount = formatter.string(from: NSDecimalNumber(decimal: price.amount)) ?? price.amount.description
        let currency = switch price.currencyCode?.uppercased() {
        case "PLN": "zł"
        case "EUR": "€"
        case "USD": "$"
        case "GBP": "£"
        case "CZK": "Kč"
        case let code?: code
        case nil: ""
        }
        let unit = price.unit == "day" ? "/ dzień" : price.unit == "hour" ? "/ godz." : ""
        return [amount, currency].filter { !$0.isEmpty }.joined(separator: " ") + unit
    }

    private func durationText(minutes: Int) -> String {
        if minutes % 1_440 == 0 {
            let days = minutes / 1_440
            return days == 1 ? "1 dzień" : "\(days) dni"
        }
        if minutes % 60 == 0 { return "\(minutes / 60) godz." }
        return "\(minutes) min"
    }
}

private struct PlaceParkingOpeningHoursDisclosure: View {
    let rawHours: String
    let details: PlaceDetails
    @Binding var isExpanded: Bool
    @State private var presentation: OpeningHoursPresentation?

    private var evaluationKey: String {
        [rawHours, details.countryCode ?? "", details.timeZoneIdentifier ?? "",
         details.coordinate.map { String($0.latitude) } ?? "",
         details.coordinate.map { String($0.longitude) } ?? ""].joined(separator: "|")
    }

    var body: some View {
        DisclosureGroup("Godziny parkowania", isExpanded: $isExpanded) {
            if let rows = presentation?.weeklyRows {
                ForEach(Array(rows.enumerated()), id: \.offset) { item in
                    HStack {
                        Text(item.element.day).frame(width: 46, alignment: .leading)
                        Text(item.element.hours)
                        Spacer(minLength: 0)
                    }
                    .font(.caption)
                    .foregroundStyle(Color.naviTextSecondary)
                }
            } else if let failure = presentation?.failure {
                Text(failure.errorDescription ?? "Godziny niedostępne")
                    .font(.caption)
                    .foregroundStyle(Color.naviTextSecondary)
                Text(OSMValueText.schedule(rawHours)).font(.caption).foregroundStyle(Color.naviTextSecondary).textSelection(.enabled)
            } else {
                Text(OSMValueText.schedule(rawHours)).font(.caption).foregroundStyle(Color.naviTextSecondary).textSelection(.enabled)
            }
            Text("Godziny mogą się różnić w święta.")
                .font(.caption2).foregroundStyle(Color.naviTextSecondary)
        }
        .font(.caption)
        .task(id: evaluationKey) {
            while !Task.isCancelled {
                let evaluated = await PlaceOpeningHours(rawValue: rawHours, coordinate: details.coordinate,
                                                        countryCode: details.countryCode,
                                                        timeZoneIdentifier: details.timeZoneIdentifier).presentation()
                guard !Task.isCancelled else { return }
                presentation = evaluated
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }
}
