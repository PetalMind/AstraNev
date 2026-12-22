import SwiftUI
import MapKit
#if os(macOS)
import AppKit
#endif
#if os(iOS)
import UIKit
#endif

enum PlaceDetailsPresentation: Equatable {
    case compact
    case medium
    case full
}

struct PlaceDetailsView: View {
    let result: SearchResult
    private let isFavoriteFromParent: Bool
    let onSave: () -> Bool
    let onRemove: (() -> Bool)?
    let onRename: ((String) -> Bool)?
    let onPlanRoute: () -> Void
    let onRouteFromPlace: (() -> Void)?
    let isNavigating: Bool
    let primaryActionTitle: String
    let supplementalDetails: [String]
    let presentation: PlaceDetailsPresentation
    let embeddedInBottomSheet: Bool
    let showsPrimaryAction: Bool
    let onExpandDetails: (() -> Void)?
    let onAddFuelEntry: ((PlaceIdentity) -> Void)?
    let onOpeningHoursUpdate: ((PlaceDetails) -> Void)?

    @State private var details: PlaceDetails?
    @State private var isSaved: Bool
    @State private var favoriteFeedback: FavoriteFeedback?
    @State private var saveError: String?
    @State private var showRemoveConfirmation = false
    @State private var showRenamePrompt = false
    @State private var savedName = ""
    @State private var favoritePulseScale: CGFloat = 1
    @State private var isLoading = false
    @State private var isLoadingSupplementalHours = false
    @State private var loadError: String?
    @State private var retry = 0
    @State private var showHours = false
    @State private var loadedAt: Date?
    @State private var placePhoto: PlacePhoto?
    @State private var loadedPhotoImage: Image?
    @State private var loadedPhotoURL: URL?
    @State private var placePhotos: [PlacePhoto] = []
    @State private var placePhotoLoadFailed = false
    @State private var lookAroundPreview: PlaceLookAroundPreview?
    @State private var isLoadingPlacePhoto = false
    @State private var showLookAround = false
    @State private var failedPhotoURLs: Set<URL> = []
    @State private var hasAppleDetails = false
    @State private var appleDetailsSnapshot: PlaceDetails?
    private let provider = OpenStreetMapPlaceDetailsProvider()

    init(result: SearchResult, isSaved: Bool, onSave: @escaping () -> Bool,
         isNavigating: Bool = false, primaryActionTitle: String = "Wyznacz trasę",
         presentation: PlaceDetailsPresentation = .full,
         embeddedInBottomSheet: Bool = false,
         showsPrimaryAction: Bool = true,
         onExpandDetails: (() -> Void)? = nil,
         supplementalDetails: [String] = [],
         onRouteFromPlace: (() -> Void)? = nil,
         onRemove: (() -> Bool)? = nil,
         onRename: ((String) -> Bool)? = nil,
         onAddFuelEntry: ((PlaceIdentity) -> Void)? = nil,
         onOpeningHoursUpdate: ((PlaceDetails) -> Void)? = nil,
         onPlanRoute: @escaping () -> Void) {
        self.result = result
        self.isFavoriteFromParent = isSaved
        self.onSave = onSave
        self.onPlanRoute = onPlanRoute
        self.onRouteFromPlace = onRouteFromPlace
        self.onRemove = onRemove
        self.onRename = onRename
        self.onAddFuelEntry = onAddFuelEntry
        self.onOpeningHoursUpdate = onOpeningHoursUpdate
        self.isNavigating = isNavigating
        self.primaryActionTitle = primaryActionTitle
        self.presentation = presentation
        self.embeddedInBottomSheet = embeddedInBottomSheet
        self.showsPrimaryAction = showsPrimaryAction
        self.onExpandDetails = onExpandDetails
        self.supplementalDetails = supplementalDetails
        _details = State(initialValue: PlaceDetails.partial(for: result))
        _isSaved = State(initialValue: isSaved)
        _savedName = State(initialValue: result.destination.name)
        _isLoading = State(initialValue: result.isPOI)
    }

    private var placeDetailsContent: some View {
        VStack(alignment: .leading, spacing: presentation == .compact ? 12 : 18) {
            HStack(alignment: .top, spacing: 12) {
                PlaceDetailsHeroSummary(
                    title: details?.name ?? result.destination.name,
                    symbol: PlaceCategoryPresentation.symbol(for: details?.category ?? result.category ?? ""),
                    showsPOIIcon: result.isPOI,
                    categoryTitle: (details?.category ?? result.category).map(PlaceCategoryPresentation.title),
                    travelSummary: travelSummary)

                PlaceDetailsFavoriteButton(
                    isSaved: isSaved, pulseScale: favoritePulseScale,
                    canRemove: onRemove != nil, onToggle: toggleSavedState)
            }

            // The same essentials stay above photos in every presentation.
            compactDetailsSummary()
            detailsLoadStatus

            if showsPrimaryAction || (onRouteFromPlace != nil && !isNavigating) {
                placeDetailsActionBar
            }

            if favoriteFeedback != nil {
                FavoriteFeedbackOverlay(feedback: $favoriteFeedback)
            }
            if let saveError {
                AstraNotice(saveError, symbol: "exclamationmark.triangle.fill", tint: .astraDanger)
            }

            if presentation != .compact, let details,
               details.phoneURL != nil || details.websiteURL != nil || details.emailURL != nil {
                PlaceDetailsQuickContact(details: details, showsPhoneNumber: presentation == .full)
            }

            if presentation == .medium, let onExpandDetails {
                Button(action: onExpandDetails) {
                    AstraRow("Wszystkie szczegóły", symbol: "list.bullet.rectangle") {
                        AstraChevron(symbol: "chevron.up")
                    }
                }
                .buttonStyle(.astraPress)
                .accessibilityHint("Rozwiń panel, aby zobaczyć pełne informacje o miejscu")
            }

            if presentation != .compact, result.isPOI,
               PaliwoMapaFuelPriceProvider.isFuelStation(category: details?.category ?? result.category) {
                if let onAddFuelEntry {
                    AstraActionButton("Dodaj tankowanie", symbol: "fuelpump.fill", kind: .secondary) {
                        onAddFuelEntry(fuelPriceIdentity)
                    }
                    .accessibilityHint("Zapisz tankowanie na wybranej stacji")
                }
                PlaceFuelPricesSection(identity: fuelPriceIdentity)
            }

            if presentation == .full {
                if !supplementalDetails.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(supplementalDetails, id: \.self) { detail in
                            Label(detail, systemImage: "info.circle")
                                .font(.subheadline)
                                .foregroundStyle(Color.naviTextPrimary)
                        }
                    }
                    .astraCard(padding: 14, radius: AstraGlass.Radius.tile)
                }
                if let details {
                    PlaceDetailsAttributesSection(details: details, showHours: $showHours)
                }

                if showsPlacePhoto {
                    VStack(alignment: .leading, spacing: 12) {
                        AstraSectionHeader(placePhoto?.role == .brandLogo ? "Marka" : "Zdjęcia i okolica")
                        placePhotoSection
                    }
                }
            }

            if presentation == .full {
                if let loadedAt {
                    let sourceTitle = details?.source.title ?? "OpenStreetMap"
                    let sources = hasAppleDetails && details?.source != .mapKit ? "Apple Maps + " + sourceTitle : sourceTitle
                    Text("\(sources) · pobrano \(loadedAt.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month(.abbreviated).year().hour().minute()))")
                        .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                } else if let details {
                    Text(details.source.title).font(.caption2).foregroundStyle(Color.naviTextSecondary)
                }
                ForEach([details?.supplementalSource, details?.websiteHoursSource].compactMap { $0 }, id: \.url) { source in
                    if let url = URL(string: source.url) {
                        Link("Uzupełnienie: \(source.title) · \(source.fields.joined(separator: ", "))", destination: url)
                            .font(.caption2)
                        Text("Pobrano \(source.fetchedAt.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month(.abbreviated).year().hour().minute()))")
                            .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                        if let modified = source.modifiedAt {
                            Text("Edycja rekordu: \(modified.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month(.abbreviated).year())). Nie potwierdza aktualności godzin.")
                                .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var placeDetailsActionBar: some View {
        PlaceDetailsActionBar(
            primaryActionTitle: primaryActionTitle,
            isNavigating: isNavigating,
            showsPrimaryAction: showsPrimaryAction,
            onPlanRoute: onPlanRoute,
            onRouteFromPlace: onRouteFromPlace)
    }

    private var fuelPriceIdentity: PlaceIdentity {
        var identity = result.placeIdentity
        identity.brand = details?.brand ?? identity.brand
        identity.operatorName = details?.operatorName ?? identity.operatorName
        identity.countryCode = details?.countryCode ?? identity.countryCode
        return identity
    }

    private func compactDetailsSummary() -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let address = details?.address ?? result.destination.address, !address.isEmpty {
                Label(address, systemImage: "mappin.and.ellipse")
                    .font(.body)
                    .foregroundStyle(Color.naviTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if result.isPOI, let details {
                PlaceDetailsCompactAttributesSection(details: details,
                                                     isLoading: isLoading || isLoadingSupplementalHours,
                                                     showHours: $showHours)
                if isLoadingSupplementalHours, details.openingHours == nil {
                    AstraLoadingRow(title: "Sprawdzam godziny otwarcia…")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var detailsLoadStatus: some View {
        if isLoading {
            AstraLoadingRow(title: "Uzupełnianie informacji…")
        } else if let loadError {
            AstraNotice(loadError, symbol: "wifi.exclamationmark", tint: .astraWarning) {
                AstraActionButton("Spróbuj ponownie", symbol: "arrow.clockwise", kind: .secondary) { retry += 1 }
            }
        } else if result.isPOI, details?.hasAdditionalInformation != true, supplementalDetails.isEmpty {
            AstraNotice("Brak dodatkowych informacji o tym miejscu.", symbol: "info.circle", tint: .astraInfo) {
                AstraActionButton("Sprawdź ponownie", symbol: "arrow.clockwise", kind: .secondary) { retry += 1 }
            }
        }
    }

    var body: some View {
        placeDetailsContent
        .confirmationDialog("Usunąć z Ulubionych?", isPresented: $showRemoveConfirmation,
                            titleVisibility: .visible) {
            Button("Usuń", role: .destructive) {
                if onRemove?() == true {
                    isSaved = false
                } else {
                    saveError = "Nie udało się usunąć miejsca z Ulubionych."
                }
            }
            Button("Anuluj", role: .cancel) { }
        } message: {
            Text(result.destination.name)
        }
        .alert("Zmień nazwę", isPresented: $showRenamePrompt) {
            TextField("Nazwa miejsca", text: $savedName)
            Button("Zapisz") {
                if onRename?(savedName) != true {
                    saveError = "Nie udało się zmienić nazwy miejsca."
                }
            }
            Button("Anuluj", role: .cancel) { }
        }
#if os(iOS)
        .lookAroundViewer(isPresented: $showLookAround,
                          initialScene: lookAroundPreview?.scene)
#endif
        .background {
            // Keep image loading alive without reserving space in the place card.
            if !isNavigating, let photo = placePhoto {
                AsyncImage(url: photo.imageURL) { phase in
                    Color.clear
                        .frame(width: 0, height: 0)
                        .task(id: photo.imageURL.absoluteString + imagePhaseKey(phase)) {
                            guard !Task.isCancelled else { return }
                            switch phase {
                            case .success(let image):
                                loadedPhotoImage = image
                                loadedPhotoURL = photo.imageURL
                            case .failure:
                                loadedPhotoImage = nil
                                loadedPhotoURL = nil
                                if photo.role == .brandLogo {
                                    placePhoto = nil
                                } else {
                                    await handlePlacePhotoFailure()
                                }
                            default:
                                break
                            }
                        }
                }
                .id(detailsRefreshKey + photo.imageURL.absoluteString)
                .frame(width: 0, height: 0)
                .clipped()
            }
        }
        .task(id: detailsRefreshKey) {
            await loadPlaceDetails()
        }
        .task(id: photoRefreshKey) {
            placePhoto = nil
            loadedPhotoImage = nil
            loadedPhotoURL = nil
            placePhotos = []
            failedPhotoURLs = []
            placePhotoLoadFailed = false
            lookAroundPreview = nil
            isLoadingPlacePhoto = false
            guard result.isPOI, !isNavigating, let current = details else { return }
            await loadPlacePhoto(for: current, forceRefresh: retry > 0)
        }
        .task(id: supplementalRefreshKey) {
            isLoadingSupplementalHours = false
            guard result.isPOI, let original = details,
                  original.wikidataID != nil || original.website != nil ||
                    [original.brand, original.name].compactMap({ $0 }).contains(where: {
                        OfficialStoreHoursParser.normalized($0) == "biedronka"
                    }) else { return }
            // Known website/branch facts can load while unrelated OSM and Apple
            // attributes are still pending. Never wait for those to start hours.
            isLoadingSupplementalHours = original.openingHours == nil
            defer { if !Task.isCancelled { isLoadingSupplementalHours = false } }
            let key = result.placeIdentity.cacheKey
            _ = await provider.supplementalDetails(original, for: result.placeIdentity, forceRefresh: retry > 0) { enriched in
                guard !Task.isCancelled, key == result.placeIdentity.cacheKey,
                      details?.fetchedAt == original.fetchedAt else { return }
                let timeZone = details?.timeZoneIdentifier
                let countryCode = details?.countryCode
                details = enriched
                if details?.timeZoneIdentifier == nil { details?.timeZoneIdentifier = timeZone }
                if details?.countryCode == nil { details?.countryCode = countryCode }
                if let updated = details, updated.openingHours != nil {
                    isLoadingSupplementalHours = false
                    onOpeningHoursUpdate?(updated)
                }
            }
        }
        .task(id: timeZoneRefreshKey) {
            guard result.isPOI, details?.timeZoneIdentifier == nil || details?.countryCode == nil else { return }
            if (details?.countryCode ?? result.countryCode)?.lowercased() == "pl" {
                // Poland has one time zone; opening status need not wait for geocoding.
                if details?.countryCode == nil { details?.countryCode = "pl" }
                if details?.timeZoneIdentifier == nil { details?.timeZoneIdentifier = "Europe/Warsaw" }
                return
            }
            let key = result.placeIdentity.cacheKey
            let context = await PlaceTimeZoneResolver.context(for: result.destination.coordinate)
            guard !Task.isCancelled, key == result.placeIdentity.cacheKey, let context else { return }
            if details?.timeZoneIdentifier == nil { details?.timeZoneIdentifier = context.timeZoneIdentifier }
            if details?.countryCode == nil { details?.countryCode = context.countryCode }
        }
        .onChange(of: isFavoriteFromParent) { _, newValue in
            isSaved = newValue
        }
    }

    @MainActor
    private func loadPlaceDetails() async {
        details = PlaceDetails.partial(for: result)
        loadedAt = nil
        hasAppleDetails = false
        appleDetailsSnapshot = nil
        loadError = nil
        guard result.isPOI else { return }
        isLoading = true
        if result.placeProvider == .inPost {
            defer { finishLoadingPlaceDetails() }
            do {
                let loaded = try await InPostPointProvider().details(for: result.placeIdentity)
                guard !Task.isCancelled else { return }
                details = loaded
                loadedAt = loaded?.fetchedAt
                if loaded == nil { loadError = "Ten punkt InPost nie jest obecnie dostępny." }
            } catch {
                guard !Task.isCancelled else { return }
                loadError = "Nie udało się odświeżyć punktu InPost. Pokazujemy dostępne dane."
            }
            return
        }
        defer { finishLoadingPlaceDetails() }
        if let cached = await provider.cachedDetails(for: result.placeIdentity) {
            guard !Task.isCancelled else { return }
            let freshCached = PlaceSearchOpeningHours.removingExpiredHours(from: cached)
            details = details?.merging(freshCached) ?? freshCached
            if let raw = result.openingHours, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let merged = details {
                details = PlaceSearchOpeningHours.applyingSearchHours(raw, to: merged)
            }
            loadedAt = cached.fetchedAt
        }
        let needsAppleContact = result.placeProvider == .mapKit &&
            (details?.phone == nil || details?.website == nil || details?.countryCode == nil || details?.timeZoneIdentifier == nil)
        let refreshKey = detailsRefreshKey
        async let native: Void = loadApplePlaceDetails(needed: needsAppleContact, refreshKey: refreshKey)
        async let osm: Bool = loadOSMPlaceDetails(refreshKey: refreshKey)
        let (_, wasUnmatched) = await (native, osm)
        // Missing OSM data is worth a warning only when nothing else was found.
        guard wasUnmatched, !Task.isCancelled, refreshKey == detailsRefreshKey,
              details?.phone == nil, details?.website == nil, details?.openingHours == nil else { return }
        loadError = PlaceDetailsError.notMatched.errorDescription
    }

    @MainActor
    private func loadApplePlaceDetails(needed: Bool, refreshKey: String) async {
        guard needed else { return }
        let native = try? await MapKitPlaceDetailsProvider().details(for: result.placeIdentity)
        guard !Task.isCancelled, refreshKey == detailsRefreshKey, let native else { return }
        appleDetailsSnapshot = native
        // Keep already-published OSM hours while filling Apple's contact fields.
        details = details.map { native.merging($0) } ?? native
        hasAppleDetails = true
        if loadedAt == nil { loadedAt = native.fetchedAt }
    }

    /// Returns `true` when OSM answered but holds no confident match.
    @MainActor
    private func loadOSMPlaceDetails(refreshKey: String) async -> Bool {
        do {
            let loaded = try await provider.details(for: result.placeIdentity, forceRefresh: retry > 0)
            guard !Task.isCancelled, refreshKey == detailsRefreshKey else { return false }
            // The search result already holds Apple's contact data when no
            // separate Apple request was needed; OSM only complements it.
            var appleBase = appleDetailsSnapshot
            if appleBase == nil, result.placeProvider == .mapKit {
                appleBase = PlaceDetails.partial(for: result)
                appleBase?.openingHours = nil
            }
            if let loaded {
                // A fresh response replaces stale fields; removed hours/contact data must disappear.
                let timeZone = details?.timeZoneIdentifier
                let countryCode = details?.countryCode
                if let appleBase {
                    details = appleBase.merging(loaded)
                } else {
                    details = loaded
                }
                if details?.timeZoneIdentifier == nil { details?.timeZoneIdentifier = timeZone }
                if details?.countryCode == nil { details?.countryCode = countryCode }
                loadedAt = loaded.fetchedAt
                if let details, details.openingHours != nil { onOpeningHoursUpdate?(details) }
            } else {
                // An identified object that disappeared must not keep displaying its old cached hours.
                details = appleBase ?? PlaceDetails.partial(for: result.placeIdentity)
                loadedAt = appleDetailsSnapshot?.fetchedAt
            }
            return false
        } catch {
            guard !Task.isCancelled, refreshKey == detailsRefreshKey else { return false }
            if case PlaceDetailsError.notMatched = error { return true }
            loadError = (error as? PlaceDetailsError)?.errorDescription
                ?? "Nie udało się odświeżyć informacji. Pokazujemy dostępne dane; mogą być nieaktualne."
            return false
        }
    }

    private func finishLoadingPlaceDetails() {
        guard !Task.isCancelled else { return }
        isLoading = false
        if let details, details.openingHours != nil { onOpeningHoursUpdate?(details) }
    }

    private func toggleSavedState() {
        if isSaved {
            showRemoveConfirmation = true
            return
        }
        guard onSave() else {
            saveError = nil
            favoriteFeedback = FavoriteFeedback(message: "Nie udało się zapisać miejsca",
                                                symbol: "exclamationmark.triangle.fill")
            return
        }
        isSaved = true
        saveError = nil
        favoriteFeedback = FavoriteFeedback(
            message: "Dodano do Ulubionych",
            detail: "Przypięto do szybkich skrótów",
            undoAction: onRemove.map { remove in
                {
                    if remove() {
                        isSaved = false
                        saveError = nil
                        favoriteFeedback = FavoriteFeedback(message: "Cofnięto dodanie")
                    } else {
                        favoriteFeedback = FavoriteFeedback(message: "Nie udało się cofnąć zapisu",
                                                             symbol: "exclamationmark.triangle.fill")
                    }
                }
            },
            secondaryAction: onRename.map { _ in
                { showRenamePrompt = true; savedName = result.destination.name }
            })
        withAnimation(.spring(response: 0.15, dampingFraction: 0.52)) {
            favoritePulseScale = 1.18
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.spring(response: 0.19, dampingFraction: 0.8)) {
                favoritePulseScale = 1
            }
        }
#if os(iOS)
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.prepare()
        haptic.impactOccurred()
#endif
    }

    private var showsPlacePhoto: Bool {
        guard !isNavigating else { return false }
        return lookAroundPreview != nil ||
            (loadedPhotoImage != nil && loadedPhotoURL == placePhoto?.imageURL)
    }

    private func imagePhaseKey(_ phase: AsyncImagePhase) -> String {
        switch phase {
        case .empty: "/loading"
        case .success: "/loaded"
        case .failure: "/failed"
        @unknown default: "/unknown"
        }
    }

    private func handlePlacePhotoFailure() async {
        if let url = placePhoto?.imageURL { failedPhotoURLs.insert(url) }
        if let next = placePhotos.first(where: { !failedPhotoURLs.contains($0.imageURL) }) {
            placePhoto = next
            placePhotoLoadFailed = false
        } else {
            placePhotoLoadFailed = true
            await loadLookAroundFallback()
        }
    }

    private var detailsRefreshKey: String {
        let placeKey = result.placeIdentity.cacheKey
        let retryAttempt = String(retry)
        return placeKey + "/" + retryAttempt
    }

    private var photoRefreshKey: String {
        [detailsRefreshKey, String(isNavigating), details?.category ?? "", result.category ?? "", details?.imageURL ?? "",
         details?.imageAttribution ?? "", details?.imageLicense ?? "",
         details?.wikimediaCommons ?? "", details?.wikidataID ?? "",
         details?.brandWikidataID ?? ""].joined(separator: "|")
    }

    private var supplementalRefreshKey: String {
        detailsRefreshKey + "/" + String(isLoading) + "/" + (details?.wikidataID ?? "") + "/" +
            String(details?.fetchedAt.timeIntervalSince1970 ?? 0)
    }

    private var timeZoneRefreshKey: String {
        detailsRefreshKey + "/" + (details?.timeZoneIdentifier ?? "unknown") + "/" + (details?.countryCode ?? "unknown")
    }

    private var placePhotoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let image = loadedPhotoImage, loadedPhotoURL == placePhoto?.imageURL {
                placePhotoPresentation(imagePhase: .success(image))
            } else if lookAroundPreview != nil {
                placePhotoPresentation(imagePhase: nil)
            }
            if placePhotos.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(placePhotos, id: \.imageURL) { photo in
                            Button {
                                placePhoto = photo
                                placePhotoLoadFailed = false
                            } label: {
                                AsyncImage(url: photo.imageURL) { phase in
                                    if let image = phase.image {
                                        image.resizable().scaledToFill()
                                    } else {
                                        Image(systemName: "photo").frame(maxWidth: .infinity, maxHeight: .infinity)
                                    }
                                }
                                .frame(width: 84, height: 64)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous)
                                        .strokeBorder(placePhoto?.imageURL == photo.imageURL ? Color.accentColor : Color.clear, lineWidth: 3)
                                }
                            }
                            .buttonStyle(.astraPress)
                            .accessibilityLabel("Pokaż zdjęcie miejsca: \(photo.attribution)")
                            .accessibilityAddTraits(placePhoto?.imageURL == photo.imageURL ? .isSelected : [])
                        }
                    }
                    .padding(2)
                }
            }
        }
    }

    private func placePhotoPresentation(imagePhase: AsyncImagePhase?) -> some View {
        PlaceDetailsPhotoSection(
            photo: placePhoto,
            imagePhase: imagePhase,
            lookAroundImage: lookAroundPreview.map { platformImage($0.image) },
            placePhotoLoadFailed: placePhotoLoadFailed,
            isLoadingPlacePhoto: isLoadingPlacePhoto,
            isLoadingDetails: isLoading,
            category: details?.category ?? result.category ?? "",
            brandName: details?.brand ?? result.brand ?? result.destination.name,
            photoHeight: 220,
            onRetry: { retry += 1 },
            onOpenLookAround: { showLookAround = true },
            onPlacePhotoLoadFailure: { await handlePlacePhotoFailure() })
    }

    private func loadPlacePhoto(for details: PlaceDetails, forceRefresh: Bool) async {
        isLoadingPlacePhoto = true
        defer {
            if !Task.isCancelled { isLoadingPlacePhoto = false }
        }
        let photos = await PlacePhotoResolver.gallery(for: details, identity: result.placeIdentity,
                                                      forceRefresh: forceRefresh)
        guard !Task.isCancelled else { return }
        placePhotos = photos
        placePhoto = photos.first
        if photos.isEmpty {
            await loadLookAroundFallback(forceRefresh: forceRefresh)
        }
        guard !Task.isCancelled else { return }
        if placePhoto == nil && lookAroundPreview == nil {
            let brandLogo = await PlacePhotoResolver.resolveBrandLogo(for: details, identity: result.placeIdentity,
                                                                       forceRefresh: forceRefresh)
            guard !Task.isCancelled else { return }
            placePhoto = brandLogo
        }
    }

    private func loadLookAroundFallback(forceRefresh: Bool = false) async {
        guard lookAroundPreview == nil, !Task.isCancelled else { return }
        let eligible = PlacePhotoResolver.isEligible(category: details?.category)
            || PlacePhotoResolver.isEligible(category: result.category)
        let preview: PlaceLookAroundPreview?
        if eligible {
            preview = await PlaceLookAroundProvider.preview(at: result.destination.coordinate)
        } else {
            preview = nil
        }
        guard !Task.isCancelled else { return }
        lookAroundPreview = preview
        guard preview == nil,
              let details,
              let brandLogo = await PlacePhotoResolver.resolveBrandLogo(for: details,
                                                                         identity: result.placeIdentity,
                                                                         forceRefresh: forceRefresh),
              !Task.isCancelled else { return }
        placePhoto = brandLogo
        placePhotoLoadFailed = false
    }

    private func platformImage(_ image: PlacePhotoPlatformImage) -> Image {
#if os(macOS)
        Image(nsImage: image)
#else
        Image(uiImage: image)
#endif
    }

    private var travelSummary: String? {
        result.travelSummary
    }
}

private extension PlaceDetails {
    var hasAdditionalInformation: Bool {
        address != nil || openingHours != nil || phone != nil || website != nil ||
            imageURL != nil || wikimediaCommons != nil || wikidataID != nil || brandWikidataID != nil ||
            wheelchair != nil || parking != nil || osmParking != nil || driveThrough != nil
            || internetAccess != nil || takeaway != nil || delivery != nil || outdoorSeating != nil
    }
}

struct PlaceSearchResultRow: View {
    @Environment(\.scenePhase) private var hoursScenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let result: SearchResult
    let index: Int
    let isSaved: Bool
    let onSave: () -> Bool
    var onRemove: (() -> Bool)? = nil
    var onRename: ((String) -> Bool)? = nil
    let onSelect: () -> Void
    var isNavigating = false
    var primaryActionTitle = "Wyznacz trasę"
    var supplementalDetails: [String] = []
    var expandedDetails: [String]? = nil

    @State private var isExpanded = false
    var showsSourceSubtitle = true
    var primaryMetaLine: String? = nil
    var fuelPrice: FuelPriceLine? = nil
    var onExpand: (() -> Void)? = nil
    var onEstimate: (() -> Void)? = nil
    var showsQuickRouteAction = false
    var showsOpeningHours = false

    @State private var savedOverride: Bool? = nil
    @State private var favoriteFeedback: FavoriteFeedback? = nil
    @State private var showRemoveFavoriteConfirmation = false
    @State private var showRenamePrompt = false
    @State private var savedName = ""
    @State private var listHours: OpeningHoursPresentation?
    @State private var arrivalHours: OpeningHoursPresentation?
    @State private var hoursSource: String?

    private var showsAsSaved: Bool { savedOverride ?? isSaved }

    private var allSupplementalDetails: [String] {
        expandedDetails ?? supplementalDetails
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Button {
                    let expands = !isExpanded
                    withAnimation(reduceMotion ? nil : AstraGlass.spring) { isExpanded = expands }
                    if expands { onExpand?() }
                } label: {
                    HStack(alignment: .top, spacing: 13) {
                        Text("\(index)")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.astraOnAccent)
                            .frame(minWidth: 32, minHeight: 32)
                            .background(Color.accentColor.gradient, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.destination.name)
                                .font(.headline)
                                .foregroundStyle(Color.naviTextPrimary)
                            if showsSourceSubtitle {
                                Text(result.subtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.naviTextSecondary)
                            }
                            if let primaryMetaLine {
                                Text(primaryMetaLine)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.naviTextSecondary)
                                    .lineLimit(1)
                            }
                            if let summary = result.travelSummary {
                                Text(summary)
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Color.accentColor)
                            }
                            if let fuelPrice { fuelPriceView(fuelPrice) }
                            if showsOpeningHours, result.isPOI, !result.isContact {
                                Text(listHours?.statusText ?? "Brak danych o godzinach")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(listHours?.isOpen == true ? Color.astraSuccess
                                        : listHours?.isOpen == false ? Color.astraWarning : Color.naviTextSecondary)
                                if let arrivalHours {
                                    Text(arrivalHours.isOpen == true ? "Przy dojeździe: otwarte"
                                        : arrivalHours.isOpen == false ? "Przy dojeździe: zamknięte" : "Przy dojeździe: brak danych")
                                        .font(.caption)
                                        .foregroundStyle(Color.naviTextSecondary)
                                }
                                if let hoursSource {
                                    Text("Godziny: \(hoursSource)").font(.caption2)
                                        .foregroundStyle(Color.naviTextSecondary).lineLimit(1)
                                }
                            }
                            ForEach(supplementalDetails, id: \.self) { detail in
                                Text(detail)
                                    .font(.footnote)
                                    .foregroundStyle(Color.naviTextSecondary)
                                    .lineLimit(2)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        AstraChevron(symbol: isExpanded ? "chevron.up" : "chevron.down")
                            .padding(.top, 5)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.astraPress)
                .accessibilityHint(isExpanded ? "Ukryj szczegóły miejsca" : "Pokaż szczegóły miejsca")

                if showsQuickRouteAction {
                    Button(action: onSelect) {
                        Image(systemName: isNavigating ? "plus" : "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.headline)
                            .foregroundStyle(Color.astraOnAccent)
                            .frame(width: AstraGlass.target, height: AstraGlass.target)
                            .background(Color.accentColor.gradient, in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel("\(primaryActionTitle): \(result.destination.name)")
                    .accessibilityHint("Wyznacza trasę bez rozwijania szczegółów miejsca")
                }

                if !isExpanded {
                    Button(action: toggleFavorite) {
                        AstraIconLabel(symbol: showsAsSaved ? "heart.fill" : "heart",
                                       tint: showsAsSaved ? .astraDanger : .naviTextPrimary)
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel(showsAsSaved ? "Usuń z Ulubionych" : "Dodaj do Ulubionych")
                    .accessibilityHint(showsAsSaved ? "Wymaga potwierdzenia" : "Zapisz to miejsce na później")
                    .disabled(showsAsSaved && onRemove == nil)
                }
            }

            #if os(iOS)
            if result.needsTravelEstimate, result.travelEstimateStatus != .calculating {
                Button(action: onEstimate ?? onSelect) {
                    AstraChip(title: onEstimate == nil ? primaryActionTitle : "Sprawdź dojazd",
                              symbol: "arrow.triangle.turn.up.right.diamond")
                }
                .buttonStyle(.astraPress)
                .padding(.leading, 45)
                .padding(.top, 10)
                .accessibilityHint(onEstimate == nil ? primaryActionTitle : "Oblicz czas i odległość dla tego miejsca")
            }
            #endif

            if favoriteFeedback != nil {
                FavoriteFeedbackOverlay(feedback: $favoriteFeedback)
            }

            if isExpanded {
                PlaceDetailsView(result: result, isSaved: showsAsSaved, onSave: onSave,
                                 isNavigating: isNavigating, primaryActionTitle: primaryActionTitle,
                                 supplementalDetails: allSupplementalDetails,
                                 onRemove: onRemove, onRename: onRename,
                                 onPlanRoute: onSelect)
                    .id(result.placeIdentity.cacheKey)
                    .padding(.top, 16)
                    .transition(.opacity)
            }
        }
        .confirmationDialog("Usunąć z Ulubionych?", isPresented: $showRemoveFavoriteConfirmation,
                            titleVisibility: .visible) {
            Button("Usuń", role: .destructive) {
                if onRemove?() == true {
                    savedOverride = false
                    favoriteFeedback = FavoriteFeedback(message: "Usunięto z Ulubionych")
                } else {
                    favoriteFeedback = FavoriteFeedback(message: "Nie udało się usunąć miejsca",
                                                        symbol: "exclamationmark.triangle.fill")
                }
            }
            Button("Anuluj", role: .cancel) { }
        } message: {
            Text(result.destination.name)
        }
        .alert("Zmień nazwę", isPresented: $showRenamePrompt) {
            TextField("Nazwa miejsca", text: $savedName)
            Button("Zapisz") {
                if onRename?(savedName) != true {
                    favoriteFeedback = FavoriteFeedback(message: "Nie udało się zmienić nazwy miejsca")
                }
            }
            Button("Anuluj", role: .cancel) { }
        }
        .onChange(of: isSaved) { _, _ in
            savedOverride = nil
        }
        .task(id: listHoursRefreshKey) {
            guard showsOpeningHours, hoursScenePhase == .active, result.isPOI, !result.isContact else { return }
            while !Task.isCancelled {
                guard var details = await PlaceSearchOpeningHours.seed(result), !Task.isCancelled else { return }
                await applyListHours(details)
                if details.openingHours == nil {
                    details = await PlaceSearchOpeningHours.enrich(details, result: result)
                    guard !Task.isCancelled else { return }
                    await applyListHours(details)
                }
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }

    private func fuelPriceView(_ price: FuelPriceLine) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(price.text)
                    .font(price.age == nil ? .footnote : .subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(price.age == nil ? Color.naviTextSecondary : Color.naviTextPrimary)
                if price.isCheapest {
                    AstraBadge(title: "Najtaniej", symbol: "arrow.down", tint: .astraSuccess)
                }
            }
            if let age = price.age {
                Text(age)
                    .font(.caption)
                    .foregroundStyle(price.isRecent ? Color.naviTextSecondary : Color.astraWarning)
            }
        }
    }

    private var listHoursRefreshKey: String {
        let eta = result.travelTime.flatMap { $0.isFinite && (0...31_536_000).contains($0) ? Int($0 / 60) : nil }
        return "\(result.placeIdentity.cacheKey)|\(result.openingHours ?? "")|\(eta ?? -1)|\(hoursScenePhase == .active)"
    }

    @MainActor private func applyListHours(_ details: PlaceDetails) async {
        let values = await PlaceSearchOpeningHours.presentations(details, travelTime: result.travelTime)
        guard !Task.isCancelled else { return }
        listHours = values.now; arrivalHours = values.arrival
        hoursSource = details.openingHours == nil ? nil : details.websiteHoursSource?.title ?? details.supplementalSource?.title
    }

    private func toggleFavorite() {
        if showsAsSaved {
            showRemoveFavoriteConfirmation = true
            return
        }
        guard onSave() else {
            favoriteFeedback = FavoriteFeedback(message: "Nie udało się zapisać miejsca",
                                                symbol: "exclamationmark.triangle.fill")
            return
        }
        savedOverride = true
        favoriteFeedback = FavoriteFeedback(
            message: "Dodano do Ulubionych",
            detail: "Przypięto do szybkich skrótów",
            undoAction: onRemove.map { remove in
                {
                    if remove() {
                        savedOverride = false
                        favoriteFeedback = FavoriteFeedback(message: "Cofnięto dodanie")
                    } else {
                        favoriteFeedback = FavoriteFeedback(message: "Nie udało się cofnąć zapisu",
                                                             symbol: "exclamationmark.triangle.fill")
                    }
                }
            },
            secondaryAction: onRename.map { _ in
                { savedName = result.destination.name; showRenamePrompt = true }
            })
    }
}

struct FavoriteFeedback: Identifiable {
    let id = UUID()
    let message: String
    var symbol: String = "checkmark.circle.fill"
    var detail: String? = nil
    var undoAction: (() -> Void)? = nil
    var secondaryAction: (() -> Void)? = nil
}

struct FavoriteFeedbackOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var feedback: FavoriteFeedback?

    var body: some View {
        if let feedback {
            let isWarning = feedback.symbol == "exclamationmark.triangle.fill"
            HStack(spacing: 12) {
                Image(systemName: feedback.symbol)
                    .font(.title3)
                    .foregroundStyle(isWarning ? Color.astraWarning : Color.astraSuccess)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(feedback.message)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                    if let detail = feedback.detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let undoAction = feedback.undoAction { action("Cofnij", perform: undoAction) }
                if let secondaryAction = feedback.secondaryAction { action("Zmień", perform: secondaryAction) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 56)
            .astraPanel(radius: AstraGlass.Radius.card, density: 0.5)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            .zIndex(20)
            .accessibilityElement(children: .contain)
            .task(id: feedback.id) {
                let feedbackID = feedback.id
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, self.feedback?.id == feedbackID else { return }
                withAnimation(reduceMotion ? nil : AstraGlass.snappy) { self.feedback = nil }
            }
        }
    }

    private func action(_ title: String, perform: @escaping () -> Void) -> some View {
        Button(title) {
            withAnimation(reduceMotion ? nil : AstraGlass.snappy) { feedback = nil }
            perform()
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Color.accentColor)
        .buttonStyle(.plain)
        .frame(minWidth: AstraGlass.target, minHeight: AstraGlass.target)
    }
}
