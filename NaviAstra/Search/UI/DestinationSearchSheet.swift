import SwiftUI

struct DestinationSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var categoryMinimumWidth = 98.0

    let navigationStore: NavigationStore
    @Bindable var searchStore: SearchStore
    let selectingRouteOrigin: Bool
    var addingWaypoint = false
    let places: [SavedPlace]
    let recentDestinations: [Destination]
    let recentSearches: [SearchHistoryEntry]
    let quickEstimates: [String: PlaceRouteEstimate]
    let pointSelectionHint: String
    let onRemoveFavorite: (Destination) -> Bool
    let onRenameFavorite: (Destination, String) -> Bool
    let onRefreshContactPlace: (String, Destination) -> Bool
    let onSavePlaceAs: (Destination, PlaceKind, String?) -> Bool
    let onSaveCurrentLocation: (PlaceKind) async -> Bool
    let onChooseOnMap: (PlaceKind) -> Void
    let onSelectTransitStop: (TransitStop) -> Void
    let onSelectTransitLine: (TransitLineSearchResult) -> Void
    let onSelectDestination: (Destination, Bool) -> Void

    @State private var savingKind: PlaceKind?
    @State private var savedPlaceNotice: String?
    @State private var saveAlertMessage = ""
    @State private var showSaveAlert = false
    @State private var contactsAccessStatus = ContactsAccessStatus.current()
    @State private var isRequestingContactsAccess = false
    @State private var speechInput = SearchSpeechInput()
    @FocusState private var isSearchFocused: Bool
    @State private var activeSearchContext: SearchContext?
    @State private var previousQuery = ""
    @State private var previousScope: DestinationSearchScope = .places
    @State private var showAllSavedPlaces = false
    @State private var showAllRecentPlaces = false

    private var query: String {
        get { searchStore.query }
        nonmutating set { searchStore.query = newValue }
    }

    private var searchScope: DestinationSearchScope {
        get { searchStore.scope }
        nonmutating set { searchStore.scope = newValue }
    }

    private var results: [SearchResult] {
        get { searchStore.results }
        nonmutating set { searchStore.results = newValue }
    }

    private var transitResults: TransitSearchResults {
        get { searchStore.transitResults }
        nonmutating set { searchStore.transitResults = newValue }
    }

    private var isTransitSearching: Bool {
        get { searchStore.isTransitSearching }
        nonmutating set { searchStore.isTransitSearching = newValue }
    }

    private var searchError: SearchError? {
        get { searchStore.searchError }
        nonmutating set { searchStore.searchError = newValue }
    }

    private var didCompleteSearchWithNoResults: Bool {
        get { searchStore.didCompleteSearchWithNoResults }
        nonmutating set { searchStore.didCompleteSearchWithNoResults = newValue }
    }

    private var isSearching: Bool {
        get { searchStore.isSearching }
        nonmutating set { searchStore.isSearching = newValue }
    }

    private var searchArea: Coordinate? {
        get { searchStore.searchArea }
        nonmutating set { searchStore.searchArea = newValue }
    }

    private var alongRoute: Bool {
        get { searchStore.alongRoute }
        nonmutating set { searchStore.alongRoute = newValue }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var localMatches: [LocalSearchSuggestion] {
        let needle = normalized(trimmedQuery)
        guard !needle.isEmpty else { return [] }
        let intent = QueryClassifier().classify(trimmedQuery)
        // Category and brand queries share the engine's geographic and POI
        // validation; history must not insert a distant match above that pool.
        // A phrase that may be a proper name still matches the user's own places.
        guard (intent.intent != .category && intent.intent != .brand) || intent.namedPlaceText != nil else { return [] }

        var matches: [LocalSearchSuggestion] = []
        for place in places where matchesLocalQuery(needle, name: place.displayName, address: place.destination.address) {
            append(place.navigationDestination, subtitle: place.destination.address ?? place.kind.title, symbol: place.icon.symbol, to: &matches)
        }
        for destination in recentDestinations where matchesLocalQuery(needle, name: destination.name, address: destination.address) {
            append(destination, subtitle: destination.address ?? (selectingRouteOrigin ? "Ostatnie miejsce" : "Ostatni cel"),
                   symbol: "clock.arrow.circlepath", to: &matches)
        }
        for item in recentSearches where matchesLocalQuery(needle, name: item.destination.name, address: item.destination.address) {
            append(item.destination, subtitle: item.destination.address ?? "Ostatnie wyszukiwanie", symbol: "magnifyingglass", to: &matches)
        }
        return Array(matches.prefix(5))
    }

    private var visibleRemoteResults: [SearchResult] {
        let local = localMatches
        return results.filter { result in
            !result.isContact && !local.contains { sameDestination($0.destination, result.destination) }
        }
    }

    private var visibleContactResults: [SearchResult] {
        results.filter(\.isContact)
    }

    private var contactResultActionTitle: String {
        if savingKind != nil { return "Zapisz" }
        if selectingRouteOrigin { return "Start" }
        if selectsRouteStop { return "Dodaj" }
        return "Trasa"
    }

    private var contactResultActionSymbol: String {
        if savingKind != nil { return "plus" }
        if selectingRouteOrigin { return "location" }
        if selectsRouteStop { return "plus" }
        return "arrow.turn.down.right"
    }

    private var contactResultActionHint: String {
        if let savingKind { return "Zapisz ten adres jako \(savingKind.title.lowercased())." }
        if selectingRouteOrigin { return "Użyj tego adresu jako punktu startowego." }
        if selectsRouteStop {
            return "Dodaj ten adres jako przystanek do trasy."
        }
        return "Wyznacz trasę do tego adresu kontaktu."
    }

    private var hasResultsForCurrentScope: Bool {
        switch searchScope {
        case .places:
            !results.isEmpty || !localMatches.isEmpty
        case .transit:
            !transitResults.stops.isEmpty || !transitResults.lines.isEmpty
        }
    }

    private var searchScopePicker: some View {
        Picker("Rodzaj wyszukiwania", selection: $searchStore.scope) {
            ForEach(DestinationSearchScope.allCases) { scope in
                Text(scope == .places ? "Miejsca" : "Komunikacja").tag(scope)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var hasActiveRoute: Bool {
        navigationStore.state.status == .navigating || navigationStore.state.status == .rerouting
    }

    private var selectsRouteStop: Bool {
        !selectingRouteOrigin && savingKind == nil
            && (addingWaypoint || (hasActiveRoute && (alongRoute || QueryClassifier().classify(query).alongRoute)))
    }

    private var resultActionTitle: String {
        if savingKind != nil { return "Zapisz miejsce" }
        if selectingRouteOrigin { return "Ustaw punkt startowy" }
        return selectsRouteStop ? "Dodaj przystanek" : "Wybierz miejsce"
    }

    private var searchAreaTitle: String {
        if alongRoute && hasActiveRoute && searchScope == .places { return "Po trasie" }
        if searchArea != nil { return "Obszar mapy" }
        if SearchLocationContext.coordinate(in: navigationStore.state) != nil { return "Blisko mnie" }
        return "Wybierz obszar"
    }

    private var searchAreaControls: some View {
        HStack(spacing: 10) {
            Menu {
                Button("Blisko mnie", systemImage: "location.fill") {
                    searchArea = nil
                    alongRoute = false
                    navigationStore.refreshSearchLocation()
                    startSearch(query, immediately: true)
                }
                if let center = navigationStore.state.searchMapCenter {
                    Button("W widocznym obszarze mapy", systemImage: "map") {
                        searchArea = center
                        alongRoute = false
                        startSearch(query, immediately: true)
                    }
                }
                if hasActiveRoute && searchScope == .places && !selectingRouteOrigin {
                    Button("Po trasie", systemImage: "point.topleft.down.to.point.bottomright.curvepath") {
                        searchArea = nil
                        alongRoute = true
                        startSearch(query, immediately: true)
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: searchAreaSymbol).foregroundStyle(Color.accentColor)
                    Text(searchAreaTitle).foregroundStyle(Color.naviTextPrimary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.naviTextSecondary)
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 15)
                .frame(minHeight: AstraGlass.target)
                .astraPlate(in: Capsule())
                .contentShape(Capsule())
            }
            .accessibilityLabel("Obszar wyszukiwania: \(searchAreaTitle)")
            Spacer(minLength: 0)
            if !trimmedQuery.isEmpty, isSearching || isTransitSearching {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text("Aktualizuję wyniki…")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.naviTextSecondary)
                }
                .accessibilityElement(children: .combine)
                .transition(.opacity)
            }
        }
    }

    private var searchAreaSymbol: String {
        if alongRoute && searchScope == .places { return "point.topleft.down.to.point.bottomright.curvepath" }
        return searchArea != nil ? "map.fill" : "location.fill"
    }

    @ViewBuilder
    private var searchResultSections: some View {
        if trimmedQuery.isEmpty {
            if searchScope == .places {
                if !selectingRouteOrigin {
                    quickPlacesSection
                    categoryShortcuts
                }
                savedDestinations
            } else {
                AstraEmptyState("Szukaj pociągu, stacji lub linii",
                                message: "Wpisz numer pociągu lub linii albo nazwę stacji i przystanku w Polsce.",
                                symbol: "tram.fill")
                    .padding(.top, 20)
            }
        } else if searchScope == .places {
            matchingDestinations
            if !visibleContactResults.isEmpty {
                contactsResultsSection
                    .disabled(searchStore.isShowingPreviousResults)
                    .opacity(searchStore.isShowingPreviousResults ? 0.5 : 1)
            }
            searchStatus
            remoteResults
                .disabled(searchStore.isShowingPreviousResults)
                .opacity(searchStore.isShowingPreviousResults ? 0.5 : 1)
            if visibleContactResults.isEmpty { contactsResultsSection }
        } else {
            transitResultsSection
                .disabled(searchStore.isShowingPreviousResults)
                .opacity(searchStore.isShowingPreviousResults ? 0.5 : 1)
            searchStatus
        }
    }

    private var searchResultsScrollView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AstraGlass.Space.section) {
                searchResultSections
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 28)
            .astraReadableColumn()
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var searchMainContent: some View {
        searchResultsScrollView
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                #if !os(iOS)
                HStack(spacing: 12) {
                    Text(searchNavigationTitle)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.naviTextPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.naviTextSecondary)
                            .frame(width: 44, height: 44)
                            .background(Color.primary.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zamknij wyszukiwanie")
                }
                #endif
                searchField
                if speechInput.isListening {
                    searchHint("Słucham… Powiedz nazwę miejsca lub przystanku.", symbol: "waveform", tint: .accentColor)
                }
                if let message = speechInput.errorMessage {
                    searchHint(message, symbol: "exclamationmark.triangle.fill", tint: .astraWarning)
                }
                if let savedPlaceNotice {
                    searchHint(savedPlaceNotice, symbol: "checkmark.circle.fill", tint: .astraSuccess)
                        .transition(.opacity)
                }
                if let savingKind {
                    AstraRow("Zapisujesz jako: \(savingKind.title)", symbol: savingKind.defaultIcon.symbol, filledIcon: true) {
                        Button("Anuluj") { self.savingKind = nil }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .buttonStyle(.plain)
                            .frame(minWidth: AstraGlass.target, minHeight: AstraGlass.target)
                    }
                }
                if !selectingRouteOrigin && !addingWaypoint && savingKind == nil { searchScopePicker }
                searchAreaControls
            }
            .padding(12)
            .astraPanel(radius: AstraGlass.Radius.sheet, density: 0.4)
            .frame(maxWidth: AstraGlass.readableWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .astraScreen()
    }

    private func searchHint(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(Color.naviTextPrimary)
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
    }

    private var searchNavigationTitle: String {
        if selectingRouteOrigin { return "Skąd zaczynasz?" }
        if let savingKind { return "Dodaj \(savingKind.title.lowercased())" }
        if addingWaypoint { return "Dodaj przystanek" }
        return "Dokąd jedziemy?"
    }

    private func prepareSearchPresentation() {
        contactsAccessStatus = ContactsAccessStatus.current()
        searchStore.resetForPresentation(selectingRouteOrigin: selectingRouteOrigin)
        if !hasActiveRoute { alongRoute = false }
        if addingWaypoint { searchScope = .places }
        previousQuery = ""
        previousScope = searchScope
        navigationStore.refreshSearchLocation()
    }

    private func handleLocationChange() {
        // A fresh fix can replace a stale fix at exactly the same coordinate.
        // Retry only the search that had no usable origin, not every GPS update.
        if activeSearchContext?.origin == nil,
           SearchLocationContext.coordinate(in: navigationStore.state) != nil,
           !trimmedQuery.isEmpty {
            startSearch(query)
        }
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .background {
            if speechInput.isStarting || speechInput.isListening {
                speechInput.stop(keepAudioSessionActive: navigationStore.state.status == .navigating)
            }
            return
        }
        guard phase == .active, !isRequestingContactsAccess else { return }
        navigationStore.refreshSearchLocation()
        let previousStatus = contactsAccessStatus
        contactsAccessStatus = ContactsAccessStatus.current()
        if previousStatus != contactsAccessStatus, !trimmedQuery.isEmpty {
            startSearch(query)
        }
    }

    private func cleanUpSearch() {
        speechInput.stop(keepAudioSessionActive: navigationStore.state.status == .navigating)
        searchStore.cancelSearches()
        let closingSearchID = searchStore.currentRequestID
        Task { @MainActor in
            await Task.yield()
            guard searchStore.isCurrentRequest(closingSearchID) else { return }
            navigationStore.state.searchResults = []
        }
    }

    var body: some View {
        NavigationStack {
            searchMainContent
                #if os(iOS)
                .navigationTitle(searchNavigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Zamknij", systemImage: "xmark") { dismiss() }
                            .accessibilityLabel("Zamknij wyszukiwanie")
                    }
                }
                #endif
                .alert("Nie udało się dodać miejsca", isPresented: $showSaveAlert) {
                    Button("OK", role: .cancel) { }
                } message: {
                    Text(saveAlertMessage)
                }
                .onAppear(perform: prepareSearchPresentation)
                .task {
                    do {
                        try await Task.sleep(for: .milliseconds(200))
                        try Task.checkCancellation()
                        isSearchFocused = true
                    } catch { }
                }
                .onChange(of: navigationStore.state.location?.timestamp) { _, _ in
                    handleLocationChange()
                }
                .onChange(of: navigationStore.state.isLocationAuthorized) { _, _ in
                    if !trimmedQuery.isEmpty { startSearch(query, immediately: true) }
                }
                .onChange(of: searchScope) { _, scope in
                    if scope == .transit { alongRoute = false }
                    startSearch(query)
                }
                .onChange(of: scenePhase) { _, phase in
                    handleScenePhaseChange(phase)
                }
                .onDisappear(perform: cleanUpSearch)
        }
        .environment(\.locale, Locale(identifier: "pl_PL"))
    }

    private func startSearch(_ value: String, includeUUGFallback: Bool = false, immediately: Bool = false) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedQuery = normalized(trimmed)
        let previous = normalized(previousQuery)
        let canSearch = trimmed.count >= 2 || (searchScope == .transit && trimmed.count == 1 && trimmed.allSatisfy(\.isNumber))
        let preservesResults = canSearch && previousScope == searchScope && !previous.isEmpty
            && (normalizedQuery.hasPrefix(previous) || previous.hasPrefix(normalizedQuery))
        let requestID = searchStore.beginRequest(preservingResults: preservesResults)
        activeSearchContext = nil
        previousQuery = trimmed
        previousScope = searchScope
        navigationStore.state.searchResults = []
        guard canSearch else { return }
        if SearchLocationContext.coordinate(in: navigationStore.state) == nil {
            navigationStore.refreshSearchLocation()
        }

        if searchScope == .transit {
            isTransitSearching = true
            let task = Task {
                do {
                    if !immediately { try await Task.sleep(for: .milliseconds(250)) }
                } catch {
                    return
                }
                guard !Task.isCancelled, searchStore.isCurrentRequest(requestID) else { return }
                let center = searchArea ?? SearchLocationContext.coordinate(in: navigationStore.state)
                let matches = await searchStore.searchTransit(trimmed, near: center)
                guard !Task.isCancelled, searchStore.isCurrentRequest(requestID) else { return }
                searchStore.publishTransitResults(matches)
                isTransitSearching = false
                didCompleteSearchWithNoResults = matches.stops.isEmpty && matches.lines.isEmpty
            }
            searchStore.setTransitSearchTask(task)
            return
        }

        isSearching = true
        let task = Task {
            do {
                if !immediately { try await Task.sleep(for: .milliseconds(250)) }
                guard !Task.isCancelled, searchStore.isCurrentRequest(requestID) else { return }
                let state = navigationStore.state
                let context = await searchStore.searchContext(
                    navigation: state, places: places, recentSearches: recentSearches)
                try Task.checkCancellation()
                guard searchStore.isCurrentRequest(requestID) else { return }
                activeSearchContext = context
                searchStore.configureEstimateRanking(query: trimmed, context: context)
                let isParcelReferenceSearch = QueryClassifier().classify(trimmed).parcelQuery?.reference != nil
                let found = try await searchStore.searchPlaces(
                    trimmed, context: context, includeUUGFallback: includeUUGFallback,
                    routingServerAddress: UserDefaults.standard.string(forKey: "routingServer")
                        ?? "https://valhalla1.openstreetmap.de",
                    routeEstimator: { origin, destination, mode in
                        try await navigationStore.estimatedSearchRoute(from: origin, to: destination, mode: mode)
                    }) { partial in
                    guard !Task.isCancelled, searchStore.isCurrentRequest(requestID) else { return }
                    searchStore.publishResults(partial)
                    navigationStore.state.searchResults = results
                }
                guard !Task.isCancelled, searchStore.isCurrentRequest(requestID) else { return }
                searchStore.publishResults(found)
                navigationStore.state.searchResults = results
                if isParcelReferenceSearch, found.count == 1, let point = found.first,
                   navigationStore.state.status != .navigating,
                   navigationStore.state.status != .rerouting {
                    navigationStore.focusMap(on: point.destination.coordinate, zoom: 17)
                }
                isSearching = false
                didCompleteSearchWithNoResults = found.isEmpty
                var didRefreshSavedContact = false
                for result in found {
                    guard let contactReference = contactIdentifier(for: result),
                          places.contains(where: { $0.sourceContactIdentifier == contactReference }) else { continue }
                    if onRefreshContactPlace(contactReference, result.navigationDestination) {
                        didRefreshSavedContact = true
                    }
                }
                if didRefreshSavedContact {
                    savedPlaceNotice = "Zaktualizowano zapisany adres z Kontaktów."
                }
            } catch {
                guard !Task.isCancelled, searchStore.isCurrentRequest(requestID) else { return }
                isSearching = false
                searchStore.discardPreviousResults()
                searchError = SearchError.classify(error)
            }
        }
        searchStore.setPlaceSearchTask(task)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .padding(.trailing, 5)
                .foregroundStyle(Color.accentColor)
            TextField(searchScope == .places
                      ? (savingKind.map { "Adres lub miejsce dla \($0.title.lowercased())" }
                         ?? "Adres, miejsce lub kontakt")
                      : "Linia lub przystanek", text: $searchStore.query)
                .focused($isSearchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onChange(of: query) { _, value in startSearch(value) }
                .onSubmit {
                    isSearchFocused = false
                    speechInput.stop(keepAudioSessionActive: hasActiveRoute)
                    startSearch(query, includeUUGFallback: true, immediately: true)
                }
                .accessibilityLabel(searchScope == .places ? "Szukaj miejsca lub adresu" : "Szukaj linii lub przystanku")

            if !query.isEmpty {
                Button {
                    speechInput.stop(keepAudioSessionActive: hasActiveRoute)
                    query = ""
                    isSearchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.naviTextSecondary)
                        .frame(width: AstraGlass.target, height: AstraGlass.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Wyczyść wyszukiwanie")
            }

            Button(action: toggleSpeechInput) {
                Group {
                    if speechInput.isStarting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: speechInput.isListening ? "stop.fill" : "mic.fill")
                            .foregroundStyle(speechInput.isListening
                                ? Color.astraOnAccent : Color.accentColor)
                            .symbolEffect(.pulse, isActive: speechInput.isListening && !reduceMotion)
                    }
                }
                .frame(width: AstraGlass.target, height: AstraGlass.target)
                .background(speechInput.isListening ? Color.astraDanger : Color.accentColor.opacity(0.14), in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(speechInput.isListening || speechInput.isStarting
                                ? "Zatrzymaj wyszukiwanie głosowe" : "Wyszukaj głosowo")
            .accessibilityHint("Wypowiedz nazwę miejsca, adresu, linii lub przystanku.")
        }
        .font(.body.weight(.medium))
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .frame(minHeight: 56)
        .astraPlate(in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.accentColor.opacity(isSearchFocused ? 0.6 : 0), lineWidth: 1.5)
        }
    }

    private func toggleSpeechInput() {
        isSearchFocused = false
        if speechInput.isListening || speechInput.isStarting {
            speechInput.stop(keepAudioSessionActive: navigationStore.state.status == .navigating)
        } else {
            speechInput.start(keepAudioSessionActive: navigationStore.state.status == .navigating) { transcript in
                query = transcript
            }
        }
    }

    private var quickPlacesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader("Szybkie miejsca") { addPlaceMenu }
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach([PlaceKind.home, .work], id: \.self) { kind in
                        if let place = places.first(where: { $0.kind == kind }) {
                            quickPlaceCard(place)
                        } else {
                            Button {
                                beginAddressSave(as: kind)
                            } label: {
                                quickPlaceTile(title: "Dodaj \(kind.title.lowercased())", subtitle: "Wyszukaj adres",
                                               symbol: "plus", filled: false)
                            }
                            .buttonStyle(.astraPress)
                        }
                    }
                    ForEach(pinnedFavoritePlaces) { place in quickPlaceCard(place) }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    private var categoryShortcuts: some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraSectionHeader(alongRoute ? "Znajdź po trasie" : "Co jest w pobliżu?")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: categoryMinimumWidth), spacing: 10)], spacing: 10) {
                categoryShortcut("Paliwo", query: "stacja paliw", symbol: "fuelpump.fill", tint: .astraWarning)
                categoryShortcut("Ładowanie", query: "stacja ładowania", symbol: "bolt.car.fill", tint: .astraSuccess)
                categoryShortcut("Parking", query: "parking", symbol: "parkingsign.circle.fill", tint: .astraLocation)
                categoryShortcut("Jedzenie", query: "restauracja", symbol: "fork.knife", tint: .astraDanger)
                categoryShortcut("Kawa", query: "kawa", symbol: "cup.and.saucer.fill", tint: .astraWarning)
                categoryShortcut("Paczkomaty", query: "paczkomaty i punkty odbioru", symbol: "shippingbox.fill", tint: .accentColor)
            }
        }
    }

    private func categoryShortcut(_ title: String, query value: String, symbol: String, tint: Color) -> some View {
        Button {
            isSearchFocused = false
            query = value
        } label: {
            AstraTileLabel(title: title, symbol: symbol, tint: tint)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Wyszukaj: \(title)")
    }

    private var pinnedFavoritePlaces: [SavedPlace] {
        var seen = Set<String>()
        return places.filter { place in
            guard place.kind == .favorite, place.isPinned else { return false }
            let coordinate = place.destination.coordinate
            let key = "\(coordinate.latitude),\(coordinate.longitude)"
            return seen.insert(key).inserted
        }.prefix(6).map { $0 }
    }

    private func quickPlaceCard(_ place: SavedPlace) -> some View {
        Button {
            handleDestination(place.navigationDestination, contactIdentifier: place.sourceContactIdentifier)
        } label: {
            quickPlaceTile(title: place.displayName,
                           subtitle: quickEstimates[place.id.uuidString].map {
                               "\(TravelDurationFormatter.string(minutes: $0.minutes)) · \(formattedRouteDistance($0.distanceMeters))"
                           } ?? place.destination.address ?? "Zapisane miejsce",
                           symbol: place.icon.symbol, filled: true)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel("Pokaż miejsce \(place.displayName)")
    }

    private func quickPlaceTile(title: String, subtitle: String, symbol: String, filled: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AstraIconTile(symbol: symbol, size: 40, filled: filled)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.naviTextPrimary)
                Text(subtitle)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.naviTextSecondary)
            }
            .lineLimit(1)
        }
        .frame(width: 142, alignment: .leading)
        .astraCard(padding: 14, radius: AstraGlass.Radius.tile)
        .frame(maxWidth: 172)
        .contentShape(Rectangle())
    }

    private var addPlaceMenu: some View {
        Menu {
            Menu("Wyszukaj adres", systemImage: "magnifyingglass") {
                ForEach([PlaceKind.home, .work, .favorite], id: \.self) { kind in
                    Button(kind.title, systemImage: kind.defaultIcon.symbol) { beginAddressSave(as: kind) }
                }
            }
            Menu("Moja lokalizacja", systemImage: "location.fill") {
                ForEach([PlaceKind.home, .work, .favorite], id: \.self) { kind in
                    Button(kind.title, systemImage: kind.defaultIcon.symbol) { saveCurrentLocation(as: kind) }
                }
            }
            Menu("Wybierz na mapie", systemImage: "mappin.and.ellipse") {
                ForEach([PlaceKind.home, .work, .favorite], id: \.self) { kind in
                    Button(kind.title, systemImage: kind.defaultIcon.symbol) {
                        onChooseOnMap(kind)
                        dismiss()
                    }
                }
            }
            Menu("Adres kontaktu", systemImage: "person.crop.circle") {
                ForEach([PlaceKind.home, .work, .favorite], id: \.self) { kind in
                    Button(kind.title, systemImage: kind.defaultIcon.symbol) { beginContactSave(as: kind) }
                }
            }
        } label: {
            AstraChip(title: "Dodaj", symbol: "plus")
        }
        .accessibilityLabel("Dodaj zapisane miejsce")
    }

    private func beginAddressSave(as kind: PlaceKind) {
        savingKind = kind
        searchScope = .places
        alongRoute = false
        savedPlaceNotice = nil
        isSearchFocused = true
    }

    private func beginContactSave(as kind: PlaceKind) {
        beginAddressSave(as: kind)
        if contactsAccessStatus == .notDetermined {
            requestContactsAccess()
        } else if !contactsAccessStatus.canReadContacts {
            saveAlertMessage = "Włącz dostęp do Kontaktów w Ustawieniach, aby wyszukać zapisany adres."
            showSaveAlert = true
        }
    }

    private func saveCurrentLocation(as kind: PlaceKind) {
        Task {
            let saved = await onSaveCurrentLocation(kind)
            if saved {
                withAnimation(.easeInOut(duration: 0.18)) {
                    savedPlaceNotice = kind == .favorite
                        ? "Zapisano ulubione miejsce i przypięto je do szybkich skrótów."
                        : "Zapisano \(kind.title.lowercased()) z bieżącej lokalizacji."
                }
            } else {
                saveAlertMessage = "Bieżąca lokalizacja jest niedostępna. Spróbuj ponownie, gdy mapa ustali Twoją pozycję."
                showSaveAlert = true
            }
        }
    }

    private func formattedRouteDistance(_ meters: Double) -> String {
        let kilometers = NumberFormatter()
        kilometers.locale = Locale(identifier: "pl_PL")
        kilometers.minimumFractionDigits = 1
        kilometers.maximumFractionDigits = 1
        return "\(kilometers.string(from: NSNumber(value: meters / 1_000)) ?? "—") km"
    }

    @ViewBuilder
    private var contactsResultsSection: some View {
        if !visibleContactResults.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading("Kontakty")
                ForEach(visibleContactResults, id: \.id) { result in
                    #if os(iOS)
                    iosSearchResultRow(result)
                    #else
                    Button {
                        selectResult(result)
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 38, height: 38)
                                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(result.destination.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Color.naviTextPrimary)
                                Text(result.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Color.naviTextSecondary)
                                    .lineLimit(2)
                                if let summary = result.travelSummary {
                                    Text(summary)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Color.naviTextSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            Label(contactResultActionTitle, systemImage: contactResultActionSymbol)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(contactResultActionHint)
                    #endif
                }
            }
        } else if !trimmedQuery.isEmpty && contactsAccessStatus == .notDetermined && !isSearching {
            Button(action: requestContactsAccess) {
                AstraRow("Szukaj w Kontaktach",
                         subtitle: "NaviAstra użyje zapisanych nazw i adresów, aby znaleźć cel nawigacji.",
                         symbol: "person.crop.circle.badge.plus")
                    .astraCard(padding: 14)
            }
            .buttonStyle(.astraPress)
        }
    }

    private func requestContactsAccess() {
        Task {
            isRequestingContactsAccess = true
            let status = await ContactsSearchProvider().requestAccess()
            isRequestingContactsAccess = false
            contactsAccessStatus = status
            if contactsAccessStatus.canReadContacts {
                startSearch(query)
            }
        }
    }

    private var additionalSavedPlaces: [SavedPlace] {
        guard !selectingRouteOrigin else { return places }
        let quickIDs = Set(pinnedFavoritePlaces.map(\.id))
        return places.filter { $0.kind != .home && $0.kind != .work && !quickIDs.contains($0.id) }
    }

    private var unifiedRecentPlaces: [Destination] {
        var unique: [Destination] = []
        let quickIDs = Set(pinnedFavoritePlaces.map(\.id))
        let quick = selectingRouteOrigin ? [] : places.filter {
            $0.kind == .home || $0.kind == .work || quickIDs.contains($0.id)
        }.map(\.navigationDestination)
        for destination in recentSearches.map(\.destination) + recentDestinations {
            guard !quick.contains(where: { sameDestination($0, destination) }),
                  !unique.contains(where: { sameDestination($0, destination) }) else { continue }
            unique.append(destination)
        }
        return unique
    }

    @ViewBuilder
    private var savedDestinations: some View {
        if !additionalSavedPlaces.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AstraSectionHeader("Zapisane miejsca") {
                    if additionalSavedPlaces.count > 4 { expandButton($showAllSavedPlaces) }
                }
                destinationGroup(Array(additionalSavedPlaces.prefix(showAllSavedPlaces ? additionalSavedPlaces.count : 4)).map {
                    LocalSearchSuggestion(destination: $0.navigationDestination,
                                          subtitle: $0.destination.address ?? $0.kind.title,
                                          symbol: $0.icon.symbol)
                })
            }
        }
        if !unifiedRecentPlaces.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AstraSectionHeader("Ostatnio wybierane") {
                    if unifiedRecentPlaces.count > 5 { expandButton($showAllRecentPlaces) }
                }
                destinationGroup(Array(unifiedRecentPlaces.prefix(showAllRecentPlaces ? unifiedRecentPlaces.count : 5)).map {
                    LocalSearchSuggestion(destination: $0, subtitle: $0.address ?? "Ostatnio wybrane miejsce",
                                          symbol: "clock.arrow.circlepath")
                })
            }
        }
        if places.isEmpty && recentDestinations.isEmpty && recentSearches.isEmpty {
            AstraNotice(pointSelectionHint, symbol: "hand.tap.fill", tint: .astraInfo)
        }
    }

    private func expandButton(_ isExpanded: Binding<Bool>) -> some View {
        Button(isExpanded.wrappedValue ? "Zwiń" : "Wszystkie") {
            withAnimation(reduceMotion ? nil : AstraGlass.spring) { isExpanded.wrappedValue.toggle() }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.accentColor)
        .buttonStyle(.plain)
        .frame(minWidth: AstraGlass.target, minHeight: AstraGlass.target)
    }

    private func destinationGroup(_ items: [LocalSearchSuggestion]) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 { AstraRowDivider() }
                destinationRow(item.destination, subtitle: item.subtitle, symbol: item.symbol)
            }
        }
        .astraCard(padding: 14)
    }

    @ViewBuilder
    private var matchingDestinations: some View {
        if !localMatches.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading("Zapisane i ostatnie")
                destinationGroup(localMatches)
            }
        }
    }

    @ViewBuilder
    private var searchStatus: some View {
        if trimmedQuery.count == 1 && !hasResultsForCurrentScope && !isTransitSearching
            && !(searchScope == .transit && trimmedQuery.allSatisfy(\.isNumber)) {
            SearchFeedbackView(state: .minimumQuery)
        } else if isSearching && !hasResultsForCurrentScope {
            SearchFeedbackView(state: .loading(hasResults: false))
        } else if let searchError, results.isEmpty,
                  transitResults.stops.isEmpty, transitResults.lines.isEmpty, !isTransitSearching {
            SearchFeedbackView(state: .failure(message: searchError.localizedDescription,
                                               canRetry: searchError.canRetry), onRetry: {
                startSearch(query, immediately: true)
            })
        } else if didCompleteSearchWithNoResults, !hasResultsForCurrentScope,
                  !isSearching, !isTransitSearching {
            SearchFeedbackView(state: .noResults(query: trimmedQuery), onEditQuery: { isSearchFocused = true })
        }
    }

    @ViewBuilder
    private var remoteResults: some View {
        if !visibleRemoteResults.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                AstraSectionHeader("Wyniki") {
                    AstraBadge(title: "\(visibleRemoteResults.count)")
                        .monospacedDigit()
                        .accessibilityLabel("Liczba wyników: \(visibleRemoteResults.count)")
                }
                ForEach(Array(visibleRemoteResults.enumerated()), id: \.element.id) { index, result in
                    #if os(iOS)
                    iosSearchResultRow(result)
                    #else
                    PlaceSearchResultRow(
                        result: result,
                        index: index + 1,
                        isSaved: places.contains { $0.kind == .favorite && $0.destination.coordinate == result.destination.coordinate },
                        onSave: {
                            onSavePlaceAs(result.navigationDestination, .favorite,
                                          contactIdentifier(for: result))
                        },
                        onRemove: { onRemoveFavorite(result.destination) },
                        onRename: { onRenameFavorite(result.destination, $0) },
                        onSelect: { selectResult(result) },
                        isNavigating: alongRoute || QueryClassifier().classify(query).alongRoute,
                        primaryActionTitle: savingKind != nil ? "Zapisz miejsce" : selectingRouteOrigin ? "Ustaw punkt startowy" : alongRoute || QueryClassifier().classify(query).alongRoute ? "Dodaj przystanek" : "Wyznacz trasę",
                        onExpand: { isSearchFocused = false },
                        showsQuickRouteAction: true,
                        showsOpeningHours: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
                    #endif
                }
            }
        }
    }

    @ViewBuilder
    private var transitResultsSection: some View {
        if isTransitSearching && transitResults.stops.isEmpty && transitResults.lines.isEmpty {
            AstraLoadingRow(title: "Szukam przystanków i lokalnych linii…")
        }
        if !transitResults.lines.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading("Linie")
                VStack(spacing: 10) {
                    ForEach(Array(transitResults.lines.enumerated()), id: \.element.id) { index, line in
                        if index > 0 { AstraRowDivider(inset: 0) }
                        transitLineRow(line)
                    }
                }
                .astraCard(padding: 14)
            }
        }
        if !transitResults.stops.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeading("Stacje i przystanki")
                VStack(spacing: 10) {
                    ForEach(Array(transitResults.stops.enumerated()), id: \.element.id) { index, stop in
                        if index > 0 { AstraRowDivider() }
                        Button {
                            isSearchFocused = false
                            onSelectTransitStop(stop)
                            dismiss()
                        } label: {
                            AstraRow(stop.name,
                                     subtitle: stop.lines.isEmpty ? nil : stop.lines.prefix(6).joined(separator: " · "),
                                     symbol: "tram.fill")
                        }
                        .buttonStyle(.astraPress)
                    }
                }
                .astraCard(padding: 14)
            }
        }
    }

    private func transitLineRow(_ line: TransitLineSearchResult) -> some View {
        Button {
            isSearchFocused = false
            onSelectTransitLine(line)
            dismiss()
        } label: {
            HStack(spacing: 13) {
                AstraLineBadge(line: line.name, color: mapTransitColor(line.colorHex), large: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.mode == "RAIL" ? "Pociąg" : line.mode == "TRAM" ? "Tramwaj" : "Autobus")
                        .font(.body.weight(.semibold)).foregroundStyle(Color.naviTextPrimary)
                    if !line.directions.isEmpty {
                        Text(line.directions).font(.subheadline).foregroundStyle(Color.naviTextSecondary).lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                AstraChevron()
            }
            .frame(minHeight: AstraGlass.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.astraPress)
    }

    private var travelEstimateOrigin: Coordinate? { activeSearchContext?.origin }

    private func retryTravelEstimate(_ result: SearchResult) {
        guard let context = activeSearchContext, let origin = context.origin else { return }
        isSearchFocused = false
        let mode = context.mode
        searchStore.retryTravelEstimate(for: result, estimator: { destination in
            try await navigationStore.estimatedSearchRoute(from: origin, to: destination, mode: mode)
        }, onUpdate: { updated in
            navigationStore.state.searchResults = updated
        })
    }

    #if os(iOS)
    private func iosSearchResultRow(_ result: SearchResult) -> some View {
        IOSDestinationResultRow(
            result: result, query: trimmedQuery,
            isSaved: places.contains { $0.kind == .favorite && $0.destination.coordinate == result.destination.coordinate },
            actionTitle: resultActionTitle, isStop: selectsRouteStop,
            onSelect: { selectResult(result) }, onExpand: { isSearchFocused = false },
            onSave: { onSavePlaceAs(result.navigationDestination, .favorite, contactIdentifier(for: result)) },
            onRemove: { onRemoveFavorite(result.destination) },
            onRename: { onRenameFavorite(result.destination, $0) },
            onEstimate: travelEstimateOrigin == nil ? nil : { retryTravelEstimate(result) },
            recoveryMessage: searchStore.travelRecoveryMessages[result.id])
    }
    #endif

    private func selectResult(_ result: SearchResult) {
        guard !searchStore.isShowingPreviousResults else { return }
        searchStore.cancelSearches()
        speechInput.stop(keepAudioSessionActive: hasActiveRoute)
        isSearchFocused = false
        if let kind = savingKind {
            saveDestination(result.navigationDestination, as: kind,
                            contactIdentifier: contactIdentifier(for: result))
            return
        }
        let asStop = selectsRouteStop
        onSelectDestination(result.navigationDestination, asStop)
        if selectingRouteOrigin { return }
        if !asStop, QueryClassifier().classify(query).intent == .coordinates,
           navigationStore.state.destination?.id == result.destination.id {
            let destinationID = result.destination.id
            Task {
                guard let address = await GUGiKAddressProvider().reverseGeocode(result.destination.coordinate),
                      let current = navigationStore.state.destination,
                      current.id == destinationID else { return }
                navigationStore.state.destination = Destination(id: current.id, name: current.name,
                                                       coordinate: current.coordinate, address: address)
            }
            return
        }
        guard result.isAddress else { return }
        Task {
            let precise = await GUGiKAddressProvider().preciseDestination(for: result)
            if let precise,
               navigationStore.state.status == .destinationPreview || navigationStore.state.status == .routeCalculating ||
                navigationStore.state.status == .routePreview || navigationStore.state.status == .error,
               navigationStore.state.destination?.id == result.destination.id {
                navigationStore.selectDestination(precise)
                await navigationStore.planRoute()
            }
        }
    }

    private func destinationRow(_ destination: Destination, subtitle: String, symbol: String) -> some View {
        Button {
            isSearchFocused = false
            handleDestination(destination, contactIdentifier: nil)
        } label: {
            AstraRow(destination.name, subtitle: subtitle, symbol: symbol)
        }
        .buttonStyle(.astraPress)
    }

    private func handleDestination(_ destination: Destination, contactIdentifier: String?) {
        isSearchFocused = false
        speechInput.stop(keepAudioSessionActive: hasActiveRoute)
        searchStore.cancelSearches()
        searchStore.discardPreviousResults()
        guard let kind = savingKind else {
            onSelectDestination(destination, selectsRouteStop)
            return
        }
        saveDestination(destination, as: kind, contactIdentifier: contactIdentifier)
    }

    private func saveDestination(_ destination: Destination, as kind: PlaceKind,
                                 contactIdentifier: String?) {
        guard onSavePlaceAs(destination, kind, contactIdentifier) else {
            saveAlertMessage = "Miejsce nie zostało zapisane na urządzeniu. Spróbuj ponownie."
            showSaveAlert = true
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            savingKind = nil
            savedPlaceNotice = kind == .favorite
                ? "Dodano do Ulubionych i przypięto do szybkich skrótów."
                : "Dodano do \(kind.title)."
        }
        query = ""
        results = []
        searchError = nil
        didCompleteSearchWithNoResults = false
        navigationStore.state.searchResults = []
        isSearchFocused = false
    }

    private func contactIdentifier(for result: SearchResult) -> String? {
        guard result.isContact, let providerID = result.providerID,
              providerID.hasPrefix("contact-") else { return nil }
        return providerID
    }

    private func sectionHeading(_ title: String) -> some View {
        AstraSectionHeader(title)
    }

    private func append(_ destination: Destination, subtitle: String, symbol: String,
                        to suggestions: inout [LocalSearchSuggestion]) {
        guard !suggestions.contains(where: { sameDestination($0.destination, destination) }) else { return }
        suggestions.append(LocalSearchSuggestion(destination: destination, subtitle: subtitle, symbol: symbol))
    }

    private func sameDestination(_ lhs: Destination, _ rhs: Destination) -> Bool {
        lhs.coordinate.distance(to: rhs.coordinate) < 5
            && SearchRanking.normalizedIdentity(lhs.name) == SearchRanking.normalizedIdentity(rhs.name)
    }

    private func matchesLocalQuery(_ needle: String, name: String, address: String?) -> Bool {
        let haystack = normalized(name + " " + (address ?? ""))
        return needle.split(whereSeparator: { $0.isWhitespace }).allSatisfy { haystack.contains($0) }
    }

    private func normalized(_ value: String) -> String {
        QueryClassifier.normalize(value)
    }


}

private struct LocalSearchSuggestion: Identifiable {
    let destination: Destination
    let subtitle: String
    let symbol: String
    var id: UUID { destination.id }
}
