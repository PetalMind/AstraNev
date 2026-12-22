#if os(iOS)
import SwiftUI

struct IOSTripPlaceSearch: View {
    @Bindable var draft: IOSPlannedTripDraft
    let places: [SavedPlace]
    let recentPlaces: [Destination]
    let onBack: () -> Void
    let onMap: () -> Void
    let onSelect: (Destination, IOSTripPointRole) -> Void
    @FocusState private var focused: Bool
    @State private var scope: IOSTripPlaceSearchModel.Scope = .places
    @State private var model = IOSTripPlaceSearchModel()
    @State private var submittedRevision = 0
    private var query: String { draft.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var request: IOSTripPlaceSearchModel.Request {
        .init(query: query, scope: scope, revision: submittedRevision,
              origin: draft.origin?.coordinate ?? draft.currentOrigin?.coordinate,
              area: draft.mapState.searchMapCenter, mode: draft.mode)
    }
    private var resultsAreCurrent: Bool { model.resultsRequest == request }
    private var recentSuggestions: [Destination] {
        var suggestions: [Destination] = []
        for place in recentPlaces {
            guard !places.contains(where: { IOSTripPlaceSearchModel.samePlace($0.navigationDestination, place) }),
                  !suggestions.contains(where: { IOSTripPlaceSearchModel.samePlace($0, place) }) else { continue }
            suggestions.append(place)
            if suggestions.count == 10 { break }
        }
        return suggestions
    }

    var body: some View {
        let localMatches = scope == .places
            ? IOSTripPlaceSearchModel.localMatches(query: query, destinations: places.map(\.navigationDestination) + recentPlaces)
            : []
        let remoteResults = model.results.filter { result in
            !localMatches.contains(where: { IOSTripPlaceSearchModel.samePlace($0, result.destination) })
        }
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AstraIconButton("Wróć do szkicu", symbol: "chevron.left") { focused = false; model.cancel(); onBack() }
                    Text(draft.selectedRole.title).font(.title2.weight(.bold))
                        .foregroundStyle(Color.naviTextPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.headline).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                    TextField(scope == .places ? "Wpisz adres lub nazwę miejsca" : "Wpisz nazwę przystanku", text: $draft.searchQuery)
                        .focused($focused).submitLabel(.search).autocorrectionDisabled()
                        .accessibilityLabel(scope == .places ? "Adres lub nazwa miejsca" : "Nazwa przystanku")
                        .onSubmit { submitSearch() }
                    if !draft.searchQuery.isEmpty {
                        Button { draft.searchQuery = ""; focused = true } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
                            .accessibilityLabel("Wyczyść adres")
                    }
                }
                .padding(.leading, 18).padding(.trailing, draft.searchQuery.isEmpty ? 18 : 4)
                .frame(minHeight: 54)
                .astraPlate(in: Capsule())
                AstraActionButton("Wybierz na mapie", symbol: "mappin.and.ellipse", kind: .secondary) {
                    focused = false; model.cancel(); onMap()
                }
                if draft.mode == .transit {
                    Picker("Wyszukaj", selection: $scope) {
                        ForEach(IOSTripPlaceSearchModel.Scope.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented)
                }
            }.padding(.horizontal, 18).padding(.vertical, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let message = draft.message { Text(message).foregroundStyle(Color.astraDanger).font(.subheadline) }
                    if query.isEmpty {
                        if let current = draft.currentOrigin {
                            sectionTitle("Bieżące miejsce")
                            locationRow(current, symbol: "location.fill", subtitle: "Zapisz ten punkt jako miejsce podróży")
                        }
                        if !places.isEmpty {
                            sectionTitle("Zapisane miejsca")
                            ForEach(places) { place in locationRow(place.navigationDestination, symbol: place.icon.symbol, subtitle: place.destination.address ?? place.kind.title) }
                        }
                        if !recentSuggestions.isEmpty {
                            sectionTitle("Ostatnie miejsca")
                            ForEach(recentSuggestions) { place in
                                locationRow(place, symbol: "clock.arrow.circlepath", subtitle: place.address)
                            }
                        }
                        if places.isEmpty && recentPlaces.isEmpty && draft.currentOrigin == nil {
                            Text("Wpisz miejscowość i adres albo wybierz punkt na mapie. Lokalizacja GPS nie jest potrzebna do zapisania wybranego miejsca.")
                                .font(.subheadline).foregroundStyle(Color.naviTextSecondary)
                        }
                    } else if scope == .places {
                        if !localMatches.isEmpty {
                            sectionTitle("Zapisane i ostatnie miejsca")
                            ForEach(localMatches) { place in locationRow(place, symbol: "star", subtitle: place.address) }
                        }
                        if query.count >= 2 { resultsHeading }
                        ForEach(remoteResults, id: \.id) { result in
                            locationRow(result.navigationDestination, symbol: result.isPOI ? "mappin" : "building.2",
                                subtitle: result.destination.address ?? [result.street, result.houseNumber, result.city].compactMap { $0 }.joined(separator: " "))
                                .disabled(!resultsAreCurrent)
                                .opacity(resultsAreCurrent ? 1 : 0.55)
                        }
                    } else {
                        if query.count >= 2 { resultsHeading }
                        ForEach(model.stops) { stop in
                            locationRow(Destination(name: stop.name, coordinate: stop.coordinate, address: stop.address),
                                symbol: "tram.fill", subtitle: stop.address)
                                .disabled(!resultsAreCurrent)
                                .opacity(resultsAreCurrent ? 1 : 0.55)
                        }
                    }
                    if let errorMessage = model.errorMessage {
                        AstraNotice(errorMessage, symbol: "wifi.exclamationmark", tint: .astraWarning) {
                            AstraActionButton("Spróbuj ponownie", symbol: "arrow.clockwise", kind: .secondary, action: submitSearch)
                        }
                    } else if model.completed && !model.loading && model.results.isEmpty && model.stops.isEmpty && localMatches.isEmpty {
                        AstraEmptyState("Nie znaleziono miejsca",
                                        message: "Dopisz miejscowość lub numer budynku albo wybierz punkt na mapie.",
                                        symbol: "mappin.slash")
                    } else if !query.isEmpty && query.count < 2 && localMatches.isEmpty {
                        Text("Wpisz co najmniej dwa znaki.").font(.footnote).foregroundStyle(Color.naviTextSecondary)
                    }
                }.padding(18)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .scrollDismissesKeyboard(.interactively)
        }
        .astraReadableColumn()
        .environment(\.locale, PolishRegionalFormat.locale)
        .onAppear { focused = true }
        .onDisappear { model.cancel() }
        .task(id: request) {
            let request = self.request
            let context = SearchContext(origin: request.origin,
                area: request.area, route: draft.mapState.route?.coordinates ?? [],
                mode: request.mode, preferences: draft.preferences,
                localDestinations: places.map(\.navigationDestination) + recentPlaces)
            await model.search(request, context: context,
                transitSearchCenter: request.origin ?? request.area,
                transitProvider: draft.session.transitDataProvider)
        }
    }

    private func submitSearch() {
        focused = false
        submittedRevision += 1
    }

    private var resultsHeading: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                sectionTitle(scope == .places ? "Wyniki wyszukiwania" : "Stacje i przystanki")
                Spacer(minLength: 0)
                ProgressView()
                    .controlSize(.small)
                    .opacity(model.loading ? 1 : 0)
                    .accessibilityHidden(true)
            }
            Text(resultsStatus)
                .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var resultsStatus: String {
        if model.loading {
            if model.results.isEmpty && model.stops.isEmpty { return "Szukam miejsc…" }
            return resultsAreCurrent ? "Uzupełniam wyniki…" : "Aktualizuję wyniki…"
        }
        return "Wybierz miejsce, aby dodać je do planu."
    }

    private func sectionTitle(_ title: String) -> some View { AstraSectionHeader(title) }
    private func locationRow(_ place: Destination, symbol: String, subtitle: String?) -> some View {
        Button { focused = false; model.cancel(); onSelect(place, draft.selectedRole) } label: {
            AstraRow(place.name, subtitle: subtitle?.isEmpty == false ? subtitle : nil, symbol: symbol)
                .astraCard(padding: 12, radius: AstraGlass.Radius.tile)
        }
        .buttonStyle(.astraPress)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Użyj tego miejsca w planie podróży")
    }

}
#endif
