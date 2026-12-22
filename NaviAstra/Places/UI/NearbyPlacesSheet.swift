import SwiftUI

struct NearbyPlacesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let navigationStore: NavigationStore
    let nearDestination: Bool
    let initialCategory: NearbyPlaceCategory
    let vehicleFuel: StationFuel?
    let savedPlaces: [SavedPlace]
    let onSave: (Destination) -> Bool
    let onRemoveSaved: (Destination) -> Bool
    let onRenameSaved: (Destination, String) -> Bool
    let onSelect: (Destination) -> Void
    @State private var category: NearbyPlaceCategory
    @State private var travelEstimateTasks: [String: Task<Void, Never>] = [:]
    @State private var travelEstimateGeneration = UUID()
    @State private var retryID = UUID()
    @State private var nameQuery = ""
    @State private var expandedRadius = false
    @State private var openNowOnly = false
    @State private var open24HoursOnly = false
    @State private var selectedFuelType: String?
    @State private var selectedOperator: String?
    @State private var minimumChargingPower: Double?
    @State private var selectedConnector: String?
    @State private var openingHoursPresentations: [String: OpeningHoursPresentation] = [:]
    @State private var chosenPriceFuel: StationFuel?
    @AppStorage("nearbyPriceFuel") private var lastPriceFuel = StationFuel.pb95.rawValue
    @State private var cheapestFirst = false
    @State private var fuelQuotes: [String: StationFuelPrices] = [:]
    @State private var fuelPriceStatus = FuelPriceStatus.loading
    @State private var fuelPriceRetry = 0

    private enum FuelPriceStatus { case loading, loaded, failed }

    init(navigationStore: NavigationStore, nearDestination: Bool, initialCategory: NearbyPlaceCategory,
         vehicleFuel: StationFuel?, savedPlaces: [SavedPlace], onSave: @escaping (Destination) -> Bool,
         onRemoveSaved: @escaping (Destination) -> Bool,
         onRenameSaved: @escaping (Destination, String) -> Bool,
         onSelect: @escaping (Destination) -> Void) {
        self.navigationStore = navigationStore
        self.nearDestination = nearDestination
        self.initialCategory = initialCategory
        self.vehicleFuel = vehicleFuel
        self.savedPlaces = savedPlaces
        self.onSave = onSave
        self.onRemoveSaved = onRemoveSaved
        self.onRenameSaved = onRenameSaved
        self.onSelect = onSelect
        _category = State(initialValue: initialCategory)
    }

    private var categories: [NearbyPlaceCategory] {
        nearDestination ? [.parking] : [.fuel, .parking, .charging, .restArea, .food, .parcels]
    }

    private var nearbySearchRefreshKey: String {
        let categoryKey = category.rawValue
        let retryKey = retryID.uuidString
        let radiusKey = expandedRadius ? "expanded" : "default"
        return [categoryKey, retryKey, radiusKey, String(nearestSearch),
                String(navigationStore.state.location != nil)].joined(separator: "-")
    }

    private var openingHoursRefreshKey: String {
        navigationStore.state.nearbySuggestions.map { suggestion in
            let candidate = suggestion.candidate
            return [candidate.id, candidate.openingHours ?? "", candidate.countryCode ?? "",
                    candidate.timeZoneIdentifier ?? "", String(candidate.destination.coordinate.latitude),
                    String(candidate.destination.coordinate.longitude)].joined(separator: "|")
        }.joined(separator: "\n")
    }

    private var nearestSearch: Bool {
        !nearDestination && navigationStore.state.status != .navigating && navigationStore.state.status != .rerouting
    }

    private var availableOperators: [String] {
        Array(Set(navigationStore.state.nearbySuggestions
            .filter { $0.candidate.category == category }
            .compactMap { $0.candidate.operatorOrBrand })).sorted()
    }

    private var availableFuelTypes: [String] {
        Array(Set(navigationStore.state.nearbySuggestions
            .filter { $0.candidate.category == .fuel }
            .flatMap { $0.candidate.fuelTypes })).sorted()
    }

    private var availableConnectors: [String] {
        Array(Set(navigationStore.state.nearbySuggestions
            .filter { $0.candidate.category == .charging }
            .flatMap { $0.candidate.chargingStation?.connectorTypes ?? [] })).sorted()
    }

    private var availablePowerThresholds: [Double] {
        [50.0, 100.0, 150.0].filter { threshold in
            navigationStore.state.nearbySuggestions.contains {
                $0.candidate.category == .charging && ($0.candidate.chargingStation?.maximumPowerKW ?? 0) >= threshold
            }
        }
    }

    private var hasOpeningHoursData: Bool {
        navigationStore.state.nearbySuggestions.contains {
            $0.candidate.category == category && ($0.candidate.isOpen24Hours || openingHoursPresentations[$0.id]?.isOpen != nil)
        }
    }

    private var has24HourData: Bool {
        navigationStore.state.nearbySuggestions.contains { $0.candidate.category == category && $0.candidate.isOpen24Hours }
    }

    private var hasApplicableFilters: Bool {
        hasOpeningHoursData || has24HourData || !availableOperators.isEmpty
            || (category == .fuel && !availableFuelTypes.isEmpty)
            || (category == .charging && (!availableConnectors.isEmpty || !availablePowerThresholds.isEmpty))
            || activeFilterCount > 0
    }

    private var activeFilterCount: Int {
        (openNowOnly ? 1 : 0) + (open24HoursOnly ? 1 : 0) +
            (selectedFuelType == nil ? 0 : 1) + (selectedOperator == nil ? 0 : 1) +
            (minimumChargingPower == nil ? 0 : 1) + (selectedConnector == nil ? 0 : 1)
    }

    /// The driver's choice, then the selected vehicle, then the last choice made without a vehicle.
    private var priceFuel: StationFuel {
        chosenPriceFuel ?? vehicleFuel ?? StationFuel(rawValue: lastPriceFuel) ?? .pb95
    }

    /// Travel estimates change the suggestions often; prices depend only on the stations.
    private var fuelPriceRefreshKey: String {
        guard category == .fuel else { return "" }
        return navigationStore.state.nearbySuggestions.map(\.id).sorted().joined(separator: "|") + "/\(fuelPriceRetry)"
    }

    @MainActor
    private func refreshFuelPrices() async {
        fuelQuotes = [:]
        let stations = navigationStore.state.nearbySuggestions.filter { $0.candidate.category == .fuel }
        guard category == .fuel, !stations.isEmpty else { return }
        fuelPriceStatus = .loading
        let identities = Dictionary(stations.map { ($0.id, searchResult($0).placeIdentity) },
                                    uniquingKeysWith: { first, _ in first })
        do {
            let quotes = try await PaliwoMapaFuelPriceProvider.shared.prices(for: Array(identities.values))
            guard !Task.isCancelled else { return }
            fuelQuotes = identities.compactMapValues { quotes[$0.cacheKey] }
            fuelPriceStatus = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            fuelPriceStatus = .failed
        }
    }

    private func fuelPriceLine(for suggestion: RouteStopSuggestion, ranking: FuelPriceRanking) -> FuelPriceLine? {
        guard category == .fuel, fuelPriceStatus == .loaded else { return nil }
        return FuelPriceLine(quote: fuelQuotes[suggestion.id], fuel: ranking.fuel,
                             isCheapest: ranking.cheapest.contains(suggestion.id))
    }

    private var filteredSuggestions: [RouteStopSuggestion] {
        let query = nameQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return navigationStore.state.nearbySuggestions.filter { suggestion in
            let candidate = suggestion.candidate
            guard candidate.category == category else { return false }
            if !query.isEmpty {
                let searchableText = [candidate.destination.name, candidate.destination.address,
                                      candidate.operatorName, candidate.brand]
                    .compactMap { $0 }.joined(separator: " ")
                if !searchableText.localizedStandardContains(query) { return false }
            }
            if openNowOnly && !candidate.isOpen24Hours
                && openingHoursPresentations[suggestion.id]?.isOpen != true { return false }
            if open24HoursOnly && !candidate.isOpen24Hours { return false }
            if let selectedFuelType, !candidate.fuelTypes.contains(selectedFuelType) { return false }
            if let selectedOperator, candidate.operatorOrBrand != selectedOperator { return false }
            if let minimumChargingPower,
               (candidate.chargingStation?.maximumPowerKW ?? 0) < minimumChargingPower { return false }
            if let selectedConnector,
               !(candidate.chargingStation?.connectorTypes.contains(selectedConnector) ?? false) { return false }
            return true
        }.sorted { left, right in
            func valid(_ value: Double?) -> Double? { value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } }
            let leftTime = valid(nearestSearch || nearDestination ? left.travelTime : left.detourSeconds)
            let rightTime = valid(nearestSearch || nearDestination ? right.travelTime : right.detourSeconds)
            if leftTime != rightTime { return (leftTime ?? .infinity) < (rightTime ?? .infinity) }
            let leftDistance = valid(left.travelDistance), rightDistance = valid(right.travelDistance)
            if leftDistance != rightDistance { return (leftDistance ?? .infinity) < (rightDistance ?? .infinity) }
            let order = left.candidate.destination.name.compare(right.candidate.destination.name,
                options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: Locale(identifier: "pl_PL"))
            return order == .orderedSame ? left.id < right.id : order == .orderedAscending
        }
    }

    @MainActor
    private func refreshOpeningHours() async {
        openingHoursPresentations = [:]
        let suggestions = navigationStore.state.nearbySuggestions
        for suggestion in suggestions {
            guard !Task.isCancelled else { return }
            let candidate = suggestion.candidate
            guard candidate.timeZoneIdentifier != nil
                || PlaceTimeZoneResolver.cachedIdentifier(for: candidate.destination.coordinate) != nil,
                  let presentation = await candidate.openingHoursPresentation() else { continue }
            guard !Task.isCancelled else { return }
            openingHoursPresentations[suggestion.id] = presentation
        }
        guard suggestions.contains(where: {
            $0.candidate.openingHours != nil && $0.candidate.timeZoneIdentifier == nil
        }) else { return }
        let reference = nearDestination ? navigationStore.state.destination?.coordinate
            : nearestSearch ? navigationStore.state.location?.coordinate
            : suggestions.first(where: { $0.candidate.openingHours != nil })?.candidate.destination.coordinate
        let timeZone: String?
        if let reference {
            timeZone = await PlaceTimeZoneResolver.identifier(for: reference)
        } else {
            timeZone = nil
        }
        guard !Task.isCancelled else { return }
        let reuseRadius = nearDestination ? 2_000 : nearestSearch ? min(searchRadius, 5_000) : 1_000
        for suggestion in suggestions {
            var candidate = suggestion.candidate
            guard candidate.timeZoneIdentifier == nil else { continue }
            if let reference, candidate.destination.coordinate.distance(to: reference) <= reuseRadius {
                candidate.timeZoneIdentifier = timeZone
            }
            guard let presentation = await candidate.openingHoursPresentation(), !Task.isCancelled else { continue }
            openingHoursPresentations[suggestion.id] = presentation
        }
    }

    private func clearFilters() {
        openNowOnly = false
        open24HoursOnly = false
        selectedFuelType = nil
        selectedOperator = nil
        minimumChargingPower = nil
        selectedConnector = nil
    }

    private func fuelTypeTitle(_ value: String) -> String {
        switch value.lowercased() {
        case "octane_95": "Benzyna 95"
        case "octane_98": "Benzyna 98"
        case "diesel": "Diesel"
        case "lpg": "LPG"
        case "cng": "CNG"
        case "h2": "Wodór"
        case "e10": "E10"
        case "e85": "E85"
        default: value.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func connectorTitle(_ value: String) -> String {
        switch value.lowercased() {
        case "ccs", "ccs2", "ccs_combo_2": "CCS"
        case "type2", "type_2": "Type 2"
        case "chademo": "CHAdeMO"
        case "tesla_supercharger": "Tesla"
        default: value.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private func supplementalDetails(for candidate: NearbyPlaceCandidate) -> [String] {
        var details: [String] = []
        if let operatorName = candidate.operatorOrBrand { details.append(operatorName) }
        if candidate.isOpen24Hours {
            details.append("Otwarte 24h")
        } else if candidate.openingHours != nil {
            if let presentation = openingHoursPresentations[candidate.id] {
                if let status = presentation.statusText {
                    details.append(status)
                } else if let failure = presentation.failure {
                    details.append(failure.errorDescription ?? "Godziny niedostępne")
                } else if presentation.isAvailable {
                    details.append("Godziny niepewne")
                }
            } else {
                details.append("Sprawdzam godziny otwarcia…")
            }
        }
        if candidate.category == .fuel {
            if !candidate.fuelTypes.isEmpty {
                details.append(candidate.fuelTypes.map(fuelTypeTitle).joined(separator: " · "))
            }
        } else if candidate.category == .charging, let station = candidate.chargingStation {
            var capabilities: [String] = []
            if let power = station.maximumPowerKW {
                capabilities.append("\(Int(power.rounded())) kW")
            }
            if !station.connectorTypes.isEmpty {
                capabilities.append(station.connectorTypes.map(connectorTitle).joined(separator: " / "))
            }
            if !capabilities.isEmpty { details.append(capabilities.joined(separator: " · ")) }
            if let count = station.chargingPointCount { details.append(chargingPointCountTitle(count)) }
            if station.availability == .unavailable { details.append("Oznaczona jako niedziałająca w OSM") }
        }
        return details
    }

    private func expandedDetails(for candidate: NearbyPlaceCandidate) -> [String] {
        if candidate.category == .fuel {
            return candidate.fuelTypes.map(fuelTypeTitle)
        }
        guard candidate.category == .charging, let station = candidate.chargingStation else { return [] }
        var details: [String] = []
        var capabilities: [String] = []
        if let power = station.maximumPowerKW {
            capabilities.append("\(Int(power.rounded())) kW")
        }
        if !station.connectorTypes.isEmpty {
            capabilities.append(station.connectorTypes.map(connectorTitle).joined(separator: " / "))
        }
        if !capabilities.isEmpty { details.append(capabilities.joined(separator: " · ")) }
        if let count = station.chargingPointCount { details.append(chargingPointCountTitle(count)) }
        if station.availability == .unavailable { details.append("Oznaczona jako niedziałająca w OSM") }
        details.append("Brak danych o wolnych stanowiskach na żywo")
        return details
    }

    private func chargingPointCountTitle(_ count: Int) -> String {
        let remainder = count % 100
        let suffix: String
        if (12...14).contains(remainder) {
            suffix = "punktów ładowania"
        } else {
            switch count % 10 {
            case 1: suffix = "punkt ładowania"
            case 2...4: suffix = "punkty ładowania"
            default: suffix = "punktów ładowania"
            }
        }
        return "\(count) \(suffix)"
    }

    private var categorySelector: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(categories) { value in
                    Button {
                        guard category != value else { return }
                        category = value
                        expandedRadius = false
                        nameQuery = ""
                        clearFilters()
                        navigationStore.state.nearbySuggestions = []
                        navigationStore.state.nearbyStatus = .searching
                    } label: {
                        AstraChip(title: value.title, symbol: value.symbol,
                                  tint: category == value ? .accentColor : Color.naviPOI(value.markerKind),
                                  selected: category == value)
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityAddTraits(category == value ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kategorie")
    }

    private var nearbyFilterControls: some View {
        HStack {
            Menu {
                if hasOpeningHoursData {
                    Toggle("Otwarte teraz", isOn: $openNowOnly)
                }
                if has24HourData {
                    Toggle("Całodobowe 24h", isOn: $open24HoursOnly)
                }
                if category == .fuel, !availableFuelTypes.isEmpty {
                    Picker("Rodzaj paliwa", selection: $selectedFuelType) {
                        Text("Dowolne").tag(Optional<String>.none)
                        ForEach(availableFuelTypes, id: \.self) { value in
                            Text(fuelTypeTitle(value)).tag(Optional<String>.some(value))
                        }
                    }
                }
                if category == .charging {
                    if !availablePowerThresholds.isEmpty {
                        Picker("Moc minimalna", selection: $minimumChargingPower) {
                            Text("Dowolna").tag(Optional<Double>.none)
                            ForEach(availablePowerThresholds, id: \.self) { value in
                                Text("Co najmniej \(Int(value)) kW").tag(Optional<Double>.some(value))
                            }
                        }
                    }
                    if !availableConnectors.isEmpty {
                        Picker("Złącze", selection: $selectedConnector) {
                            Text("Dowolne").tag(Optional<String>.none)
                            ForEach(availableConnectors, id: \.self) { value in
                                Text(connectorTitle(value)).tag(Optional<String>.some(value))
                            }
                        }
                    }
                }
                if !availableOperators.isEmpty {
                    Picker("Operator", selection: $selectedOperator) {
                        Text("Dowolny").tag(Optional<String>.none)
                        ForEach(availableOperators, id: \.self) { value in
                            Text(value).tag(Optional<String>.some(value))
                        }
                    }
                }
                if activeFilterCount > 0 {
                    Divider()
                    Button("Wyczyść filtry", systemImage: "xmark.circle", action: clearFilters)
                }
            } label: {
                AstraChip(title: activeFilterCount == 0 ? "Filtry" : "Filtry · \(activeFilterCount)",
                          symbol: "line.3.horizontal.decrease", selected: activeFilterCount > 0)
            }
            Spacer()
            if activeFilterCount > 0 {
                Button("Wyczyść", action: clearFilters)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                    .frame(minWidth: AstraGlass.target, minHeight: AstraGlass.target)
                    .accessibilityLabel("Wyczyść filtry miejsc")
            }
        }
    }

    private var fuelPriceControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Paliwo", selection: Binding(get: { priceFuel }, set: {
                        chosenPriceFuel = $0
                        lastPriceFuel = $0.rawValue
                    })) {
                        ForEach(StationFuel.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    AstraChip(title: "Ceny: \(priceFuel.title)", symbol: "fuelpump.fill")
                }
                .accessibilityHint("Wybierz paliwo, którego ceny chcesz porównać")
                Button { cheapestFirst.toggle() } label: {
                    AstraChip(title: "Najtańsze", symbol: "arrow.down", selected: cheapestFirst)
                }
                .buttonStyle(.astraPress)
                .disabled(fuelPriceStatus != .loaded)
                .accessibilityLabel("Najtańsze najpierw")
                .accessibilityAddTraits(cheapestFirst ? .isSelected : [])
                Spacer(minLength: 0)
            }
            switch fuelPriceStatus {
            case .loading:
                AstraLoadingRow(title: "Pobieranie cen…")
            case .failed:
                Button { fuelPriceRetry += 1 } label: {
                    AstraChip(title: "Nie udało się pobrać cen. Ponów", symbol: "arrow.clockwise", tint: .astraWarning)
                }
                .buttonStyle(.astraPress)
            case .loaded:
                AstraFootnote("Ceny zgłasza społeczność PaliwoMapa.pl. Potwierdź cenę na stacji.")
            }
        }
    }

    private func filterChip(_ title: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) { AstraChip(title: title, symbol: "xmark") }
            .buttonStyle(.astraPress)
            .accessibilityLabel("Usuń filtr: \(title)")
    }

    private var activeFilterChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if openNowOnly { filterChip("Otwarte teraz") { openNowOnly = false } }
                if open24HoursOnly { filterChip("Całodobowe") { open24HoursOnly = false } }
                if let selectedFuelType {
                    filterChip(fuelTypeTitle(selectedFuelType)) { self.selectedFuelType = nil }
                }
                if let selectedOperator {
                    filterChip(selectedOperator) { self.selectedOperator = nil }
                }
                if let minimumChargingPower {
                    filterChip("Od \(Int(minimumChargingPower)) kW") { self.minimumChargingPower = nil }
                }
                if let selectedConnector {
                    filterChip(connectorTitle(selectedConnector)) { self.selectedConnector = nil }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var searchDescription: String {
        if nearDestination {
            return "Parkingi w okolicy celu. Brak danych o wolnych miejscach parkingowych. Odległość pokazujemy po wyznaczeniu drogi."
        }
        if nearestSearch {
            return "\(category.title) w wybranym obszarze. Kolejność uwzględnia dostępne czasy trasy po drogach i ścieżkach."
        }
        return "Miejsca w obszarze pozostałej trasy. Czas objazdu pokazujemy po jego wyznaczeniu."
    }

    private var searchStatusTitle: String {
        if nearDestination { return "Szukam parkingów w okolicy celu…" }
        return nearestSearch ? "Szukam miejsc i sprawdzam dojazd…" : "Szukam miejsc wzdłuż trasy…"
    }

    private var navigationTitle: String {
        if nearDestination { return "Parking przy celu" }
        return nearestSearch ? "Szukaj w pobliżu" : "Miejsca po drodze"
    }

    private var searchRadius: Double {
        expandedRadius ? 15_000 : 5_000
    }

    private var searchResultLimit: Int {
        expandedRadius ? 50 : 25
    }

    private var canExpandSearchRadius: Bool {
        nearestSearch && !expandedRadius && navigationStore.state.nearbyStatus == .available
    }

    @ViewBuilder
    private var nearbyStatusContent: some View {
        switch navigationStore.state.nearbyStatus {
        case .idle, .searching:
            VStack(spacing: 14) {
                ProgressView().controlSize(.large)
                Text(searchStatusTitle)
                    .font(.headline)
                    .foregroundStyle(Color.naviTextSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        case .unavailable(let message):
            unavailableSearchContent(message: message)
        case .available:
            availableSearchContent
        }
    }

    private func unavailableSearchContent(message: String) -> some View {
        AstraEmptyState("Nie udało się wyszukać miejsc", message: message, symbol: "wifi.exclamationmark",
                        tint: .astraWarning) {
            AstraActionButton("Spróbuj ponownie", symbol: "arrow.clockwise") { retryID = UUID() }
        }
    }

    @ViewBuilder
    private var availableSearchContent: some View {
        if navigationStore.state.nearbySuggestions.isEmpty {
            AstraEmptyState("Brak miejsc w pobliżu",
                            message: nearestSearch
                                ? expandedRadius
                                    ? "Nie znaleziono miejsc do 15 km. Wybierz inną kategorię."
                                    : "Nie znaleziono miejsc do 5 km. Rozszerz zasięg lub wybierz inną kategorię."
                                : "Spróbuj innej kategorii lub ponów wyszukiwanie.",
                            symbol: category.symbol)
        } else if filteredSuggestions.isEmpty {
            AstraEmptyState("Brak pasujących miejsc",
                            message: "Zmień nazwę lub filtry, aby zobaczyć więcej znalezionych miejsc.",
                            symbol: "line.3.horizontal.decrease") {
                AstraActionButton("Pokaż wszystkie znalezione miejsca", kind: .secondary) {
                    nameQuery = ""
                    clearFilters()
                }
            }
        } else {
            AstraSectionHeader("Wyniki", subtitle: nearDestination ? "Przy celu"
                               : sortsByPrice ? "Od najniższej ceny \(priceFuel.title)"
                               : nearestSearch ? "Według dostępnego czasu trasy" : "Wzdłuż trasy") {
                AstraBadge(title: "\(filteredSuggestions.count)")
                    .monospacedDigit()
                    .accessibilityLabel("Liczba wyników: \(filteredSuggestions.count)")
            }
            nearbyResultsList
        }
    }

    private var sortsByPrice: Bool {
        category == .fuel && cheapestFirst && fuelPriceStatus == .loaded
    }

    private var nearbyResultsList: some View {
        let ranking = FuelPriceRanking(fuel: priceFuel, quotes: fuelQuotes)
        let suggestions = sortsByPrice ? ranking.sorted(filteredSuggestions, id: \.id) : filteredSuggestions
        return LazyVStack(spacing: 12) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                nearbyResultRow(suggestion, index: index, fuelPrice: fuelPriceLine(for: suggestion, ranking: ranking))
                    .astraCard(padding: 14)
            }
        }
        .id(category)
    }

    private func requestTravelEstimate(for id: String) {
        guard travelEstimateTasks[id] == nil else { return }
        let generation = travelEstimateGeneration
        travelEstimateTasks[id] = Task {
            defer { if travelEstimateGeneration == generation { travelEstimateTasks[id] = nil } }
            await navigationStore.estimateNearbyTravel(for: id)
        }
    }

    private func cancelTravelEstimates() {
        travelEstimateGeneration = UUID()
        for task in travelEstimateTasks.values { task.cancel() }
        travelEstimateTasks.removeAll()
    }

    private func nearbyResultRow(_ suggestion: RouteStopSuggestion, index: Int,
                                 fuelPrice: FuelPriceLine?) -> some View {
        let result = searchResult(suggestion)
        let details = supplementalDetails(for: suggestion.candidate)
        let operatorName = suggestion.candidate.operatorOrBrand
        let remainingDetails = operatorName == nil ? details : Array(details.dropFirst())
        let shouldEstimateOnExpand = nearestSearch
            && suggestion.estimateStatus != .calculating
            && (suggestion.travelTime == nil || suggestion.travelDistance == nil)
        let estimateOnExpand: (() -> Void)? = shouldEstimateOnExpand
            ? { requestTravelEstimate(for: suggestion.id) }
            : nil
        let navigationActive = navigationStore.state.status == .navigating || navigationStore.state.status == .rerouting
        let primaryActionTitle = nearDestination
            ? "Wybierz parking"
            : navigationActive ? "Dodaj przystanek" : "Jedź"

        return PlaceSearchResultRow(
            result: result,
            index: index + 1,
            isSaved: savedPlaces.contains {
                $0.kind == .favorite && $0.destination.coordinate == result.destination.coordinate
            },
            onSave: { onSave(result.navigationDestination) },
            onRemove: { onRemoveSaved(result.destination) },
            onRename: { onRenameSaved(result.destination, $0) },
            onSelect: {
                onSelect(result.navigationDestination)
                dismiss()
            },
            isNavigating: navigationActive,
            primaryActionTitle: primaryActionTitle,
            supplementalDetails: remainingDetails,
            expandedDetails: expandedDetails(for: suggestion.candidate),
            showsSourceSubtitle: false,
            primaryMetaLine: operatorName,
            fuelPrice: fuelPrice,
            onExpand: estimateOnExpand,
            onEstimate: estimateOnExpand,
            showsQuickRouteAction: true)
    }

    @ViewBuilder
    private var searchRadiusExpansionControl: some View {
        if canExpandSearchRadius {
            Button {
                expandedRadius = true
            } label: {
                Label("Powiększ obszar wyszukiwania", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.headline)
                    .foregroundStyle(Color.astraOnAccent)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 52)
                    .contentShape(Capsule())
                    .astraGlass(Capsule(), tint: .accentColor, interactive: true)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 8)
        }
    }

    private var searchContextTitle: String {
        if nearDestination { return navigationStore.state.destination?.name ?? "Przy celu podróży" }
        return nearestSearch ? "Wokół Twojej lokalizacji" : "Na dalszej części trasy"
    }

    private var nameSearchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.naviTextSecondary)
            TextField("Filtruj wyniki po nazwie", text: $nameQuery)
                .textFieldStyle(.plain)
                .submitLabel(.search)
            if !nameQuery.isEmpty {
                Button { nameQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.naviTextSecondary)
                        .frame(width: AstraGlass.target, height: AstraGlass.target)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Wyczyść nazwę")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, nameQuery.isEmpty ? 16 : 2)
        .frame(minHeight: 50)
        .astraPlate(in: Capsule())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if categories.count > 1 { categorySelector }
                    AstraNotice(searchContextTitle, message: searchDescription,
                                symbol: nearDestination ? "flag.fill" : nearestSearch ? "location.fill" : "point.topleft.down.to.point.bottomright.curvepath",
                                tint: .accentColor)
                    if navigationStore.state.nearbyStatus == .available {
                        VStack(spacing: 10) {
                            nameSearchField
                            if category == .fuel, !navigationStore.state.nearbySuggestions.isEmpty { fuelPriceControls }
                            if hasApplicableFilters { nearbyFilterControls }
                            if activeFilterCount > 0 { activeFilterChips }
                        }
                    }
                    nearbyStatusContent
                }
                .padding(18)
                .astraReadableColumn()
            }
            .astraScreen()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(navigationTitle)
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .secondaryAction) {
                    Button("Odśwież", systemImage: "arrow.clockwise") { retryID = UUID() }
                        .disabled(navigationStore.state.nearbyStatus == .searching)
                }
            }
            .onDisappear(perform: cancelTravelEstimates)
            .task(id: nearbySearchRefreshKey) {
                cancelTravelEstimates()
                await navigationStore.searchNearbyPlaces(
                    category,
                    nearDestination: nearDestination,
                    searchRadius: searchRadius,
                    resultLimit: searchResultLimit)
            }
            .task(id: fuelPriceRefreshKey) {
                await refreshFuelPrices()
            }
            .task(id: openingHoursRefreshKey) {
                await refreshOpeningHours()
            }
            .safeAreaInset(edge: .bottom) {
                searchRadiusExpansionControl
            }
        }
    }

    private func searchResult(_ suggestion: RouteStopSuggestion) -> SearchResult {
        let candidate = suggestion.candidate
        let poi = candidate.destination.poi
        let category: String = switch candidate.category {
        case .fuel: "fuel"
        case .food: "restaurant"
        case .parking, .restArea: "parking"
        case .charging: "charging_station"
        case .parcels: "parcel_pickup"
        }
        let osmID: String?
        if poi?.provider == .openStreetMap {
            osmID = poi?.osmID
        } else if poi == nil {
            osmID = candidate.id.replacingOccurrences(of: "-", with: ":")
        } else {
            osmID = nil
        }

        return SearchResult(destination: candidate.destination, street: nil, houseNumber: nil,
                            city: nil, countryCode: candidate.countryCode, isPOI: true,
                            osmID: osmID,
                            providerID: candidate.providerID,
                            placeProvider: poi?.provider ?? .openStreetMap,
                            category: poi?.category ?? candidate.osmCategory ?? category,
                            brand: poi?.brand ?? candidate.brand,
                            operatorName: poi?.operatorName ?? candidate.operatorName,
                            openingHours: candidate.openingHours,
                            timeZoneIdentifier: candidate.timeZoneIdentifier,
                            travelTime: suggestion.travelTime, travelDistance: suggestion.travelDistance,
                            detour: suggestion.detourSeconds, travelEstimateStatus: suggestion.estimateStatus,
                            requiresRouteEstimate: true)
    }

}
