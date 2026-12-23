import Foundation

enum SearchIntent { case address, brand, category, place, coordinates, unknown }

struct ClassifiedQuery {
    var intent: SearchIntent
    var text: String
    var location: String? = nil
    var filter: String? = nil
    var photonTag: String? = nil
    var coordinate: Coordinate? = nil
    var alongRoute = false
    var parcelQuery: ParcelPOI.Query? = nil
    /// The whole phrase, set when the words after a category or a brand may be
    /// a proper name ("Hotel Europejski") instead of a locality ("hotel Kraków").
    /// `location` then holds only a candidate that still has to be confirmed.
    var namedPlaceText: String? = nil
}

struct QueryClassifier {
    nonisolated static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pl_PL"))
            .replacingOccurrences(of: "ł", with: "l")
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Recovers the spelling typed by the user, including Polish letters, for a
    /// fragment of the normalized query. Services and messages should receive it.
    nonisolated static func original(_ fragment: String, in raw: String) -> String {
        let source = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let normalized = normalize(source)
        guard !fragment.isEmpty, source.count == normalized.count,
              let range = normalized.range(of: fragment, options: .backwards) else { return fragment }
        let start = normalized.distance(from: normalized.startIndex, to: range.lowerBound)
        let length = normalized.distance(from: range.lowerBound, to: range.upperBound)
        let lower = source.index(source.startIndex, offsetBy: start)
        return String(source[lower..<source.index(lower, offsetBy: length)])
    }

    func classify(_ raw: String) -> ClassifiedQuery {
        let text = Self.normalize(raw)
        for prefix in ["najblizsza ", "najblizsze ", "najblizszy ", "najblizszej ", "najblizszych "]
            where text.hasPrefix(prefix) {
            let nearby = classify(String(text.dropFirst(prefix.count)))
            if nearby.intent == .category || nearby.intent == .brand { return nearby }
        }
        if let coordinate = CoordinateQueryParser.coordinate(in: raw) {
            return ClassifiedQuery(intent: .coordinates, text: raw, coordinate: coordinate)
        }
        let along = text.hasSuffix(" po trasie")
        let clean = along ? String(text.dropLast(" po trasie".count)) : text
        if let postOffice = classifyPostOffice(clean, alongRoute: along) { return postOffice }
        if let parcel = classifyParcel(clean, alongRoute: along) { return parcel }
        for brand in SearchVocabulary.brands {
            guard let alias = brand.aliases.first(where: { Self.hasWordPrefix(clean, $0) }) else { continue }
            let pattern = NSRegularExpression.escapedPattern(for: brand.title)
                .replacingOccurrences(of: " ", with: "[ -]?")
            let suffix = suffixScope(after: alias, in: clean)
            return ClassifiedQuery(intent: .brand, text: brand.title, location: suffix.location,
                                   filter: "[~\"^(brand|name|operator)$\"~\"^\(pattern)($|[ ;])\",i]",
                                   photonTag: "brand:\(brand.title)", alongRoute: along,
                                   namedPlaceText: suffix.namedPlace)
        }
        for category in SearchVocabulary.categories {
            guard let alias = category.aliases.first(where: { Self.hasWordPrefix(clean, $0) }) else { continue }
            let suffix = suffixScope(after: alias, in: clean)
            return ClassifiedQuery(intent: .category, text: alias, location: suffix.location,
                                   filter: category.filter, photonTag: category.tag, alongRoute: along,
                                   namedPlaceText: suffix.namedPlace)
        }
        let address = PhotonSearchProvider.houseNumber(in: clean) != nil || clean.hasPrefix("ul.") || clean.hasPrefix("ulica ")
        return ClassifiedQuery(intent: clean.isEmpty ? .unknown : address ? .address : .place, text: clean, alongRoute: along)
    }

    private static func hasWordPrefix(_ text: String, _ prefix: String) -> Bool {
        text == prefix || text.hasPrefix(prefix + " ") || text.hasPrefix(prefix + ",") || text.hasPrefix(prefix + ";")
    }

    /// A comma or a preposition states a location. Bare words after a category
    /// can equally be the name of a business and are confirmed before use.
    private func suffixScope(after alias: String, in text: String) -> (location: String?, namedPlace: String?) {
        let suffix = String(text.dropFirst(alias.count))
        let location = locationSuffix(suffix)
        guard !location.isEmpty else { return (nil, nil) }
        let words = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        let statesLocation = words.hasPrefix(",") || words.hasPrefix(";")
            || Self.locationPrepositions.contains { words.hasPrefix($0) }
        return (location, statesLocation ? nil : text)
    }

    private static let locationPrepositions = ["w ", "we ", "przy ", "obok ", "kolo ", "blisko ", "niedaleko "]
    private static let nearbyPhrases: Set<String> = [
        "w tym obszarze", "w poblizu", "w okolicy", "w mojej okolicy", "near me", "tutaj", "tu", "obok",
        "blisko", "niedaleko", "blisko mnie", "niedaleko mnie", "obok mnie", "kolo mnie", "przy mnie", "najblizej"
    ]

    private func locationSuffix(_ suffix: String) -> String {
        var value = suffix.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
        if Self.nearbyPhrases.contains(value) { return "" }
        for prefix in Self.locationPrepositions where value.hasPrefix(prefix) {
            value.removeFirst(prefix.count)
            break
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func classifyPostOffice(_ text: String, alongRoute: Bool) -> ClassifiedQuery? {
        let names = ["poczta polska", "poczty polskiej", "urzad pocztowy", "urzedu pocztowego",
                     "placowka pocztowa", "placowki pocztowej", "poczta", "poczty"]
        guard let name = names.first(where: {
            text == $0 || text.hasPrefix($0 + " ") || text.hasPrefix($0 + ",")
        }) else { return nil }
        let suffix = String(text.dropFirst(name.count))
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
        // A postal office is not a parcel locker or a pickup service in a shop.
        // Explicit parcel requests retain the existing carrier/scope classifier.
        if suffix.range(of: #"^(paczkomat|paczkopunkt|automat|punkt odbioru|punkty odbioru)"#,
                        options: .regularExpression) != nil { return nil }
        let branded = name == "poczta polska" || name == "poczty polskiej"
        let location = locationSuffix(suffix)
        let brandFilter = branded ? "[~\"^(brand|name|operator)$\"~\"Poczta[ _-]+Polska\",i]" : ""
        return ClassifiedQuery(intent: branded ? .brand : .category,
                               text: branded ? "Poczta Polska" : "poczta",
                               location: location.isEmpty ? nil : location,
                               filter: "[amenity=post_office]" + brandFilter,
                               photonTag: "amenity:post_office", alongRoute: alongRoute)
    }

    private func classifyParcel(_ text: String, alongRoute: Bool) -> ClassifiedQuery? {
        if let reference = ParcelPOI.reference(in: text) {
            return ClassifiedQuery(intent: .category, text: reference, alongRoute: alongRoute,
                                   parcelQuery: ParcelPOI.Query(reference: reference))
        }
        let categories: [(String, ParcelPOI.Scope)] = [
            ("paczkomaty i punkty odbioru", .all), ("automaty paczkowe", .lockers),
            ("automat paczkowy", .lockers), ("punkty odbioru", .pickup),
            ("punkt odbioru", .pickup),
            ("paczkomaty", .lockers), ("paczkomat", .lockers),
            ("paczkopunkty", .pickup), ("paczkopunkt", .pickup)
        ]
        func hasPrefix(_ value: String, _ prefix: String) -> Bool {
            value == prefix || value.hasPrefix(prefix + " ") || value.hasPrefix(prefix + ",")
        }
        let category = categories.first { hasPrefix(text, $0.0) }
        let remainder = category.map {
            String(text.dropFirst($0.0.count)).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
        } ?? text
        for carrier in ParcelPOI.operators {
            guard let alias = carrier.aliases.first(where: { hasPrefix(remainder, $0) }) else { continue }
            var suffix = String(remainder.dropFirst(alias.count))
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;")))
            var scope = category?.1 ?? .all
            if category == nil {
                if alias.range(of: "station|box|automat|locker|packstation", options: .regularExpression) != nil { scope = .lockers }
                else if alias.range(of: "punkt|pop|parcelshop|access point", options: .regularExpression) != nil { scope = .pickup }
            }
            if let trailingCategory = categories.first(where: { hasPrefix(suffix, $0.0) }) {
                scope = trailingCategory.1
                suffix = String(suffix.dropFirst(trailingCategory.0.count))
            }
            let reference = ParcelPOI.reference(in: suffix, explicitOperator: true)
            let location = reference == nil ? locationSuffix(suffix) : ""
            return ClassifiedQuery(intent: .brand, text: carrier.title,
                                   location: location.isEmpty ? nil : location, alongRoute: alongRoute,
                                   parcelQuery: ParcelPOI.Query(scope: scope, operatorPattern: carrier.pattern,
                                                               reference: reference))
        }
        guard let category else { return nil }
        let reference = ParcelPOI.reference(in: remainder, explicitOperator: true)
        let location = reference == nil ? locationSuffix(remainder) : ""
        let title = category.1 == .lockers ? "Paczkomaty" : category.1 == .pickup ? "Punkty odbioru" : "Paczkomaty i punkty odbioru"
        return ClassifiedQuery(intent: .category, text: title,
                               location: location.isEmpty ? nil : location, alongRoute: alongRoute,
                               parcelQuery: ParcelPOI.Query(scope: category.1, reference: reference))
    }
}

struct SearchContext {
    var origin: Coordinate?
    var area: Coordinate? = nil
    var route: [Coordinate] = []
    var routeTarget: Coordinate? = nil
    var mode: TransportMode = .car
    var preferences = RoutingPreferences()
    var localDestinations: [Destination] = []
}

@MainActor
private final class SearchCandidatePublicationState {
    var hasLocalPlaces = false
    var hasPublishedResults = false
}

struct SearchEngine {
    var photon = PhotonSearchProvider()
    var poi = POISearchProvider()
    var matrix: ValhallaRouteProvider

    func search(_ query: String, context: SearchContext, includeUUGFallback: Bool = false,
                includeContacts: Bool = true,
                routeEstimator: SearchRouteEstimator = { _, _, _ in nil },
                onUpdate: @escaping @MainActor ([SearchResult]) -> Void = { _ in }) async throws -> [SearchResult] {
        let classified = QueryClassifier().classify(query)
        if classified.alongRoute && context.route.count < 2 { throw SearchError.noActiveRoute }
        let scope = try await resolveScope(of: classified, query: query, near: context.area ?? context.origin)
        let intent = scope.intent
        let searchCenter = scope.center
        // A map center or a geocoded city scopes places, but cannot stand in for
        // the actual departure point when presenting a route distance or time.
        let routeOrigin = context.origin
        let identities = SearchResultIdentityRegistry()
        let usesLocalEstimates = OfflineRoutingStore.shared.preferOffline || OfflineRoutingStore.shared.networkUnavailable
        let progressive: ProgressiveSearchEstimates?
        if (intent.intent == .brand || intent.intent == .category), !intent.alongRoute,
           context.mode != .transit, let origin = routeOrigin {
            progressive = ProgressiveSearchEstimates(intent: intent, context: context, resolver: { targets in
                // The matrix endpoint has no local implementation. Use the same
                // bounded single-route recovery immediately when routing offline.
                guard !usesLocalEstimates else { return [:] }
                var coordinates: [Coordinate] = []
                for result in targets {
                    let destination = result.navigationDestination
                    let access = await POIAccessResolver.shared.cachedTarget(for: destination, mode: context.mode)
                    coordinates.append(access?.coordinate ?? destination.coordinate)
                }
                let rows = try await matrix.searchMatrix(sources: [origin], targets: coordinates,
                    mode: context.mode, preferences: context.preferences)
                guard let row = rows.first else { return [:] }
                var values: [String: ProgressiveSearchEstimates.Estimate] = [:]
                for index in targets.indices where row.indices.contains(index) {
                    if let time = row[index].time, let distance = row[index].distance {
                        values[targets[index].placeIdentity.cacheKey] = .init(time: time, distance: distance * 1_000)
                    }
                }
                return values
            }, fallbackResolver: { result in
                let destination = result.navigationDestination
                let target = await POIAccessResolver.shared.cachedTarget(for: destination, mode: context.mode)?.coordinate
                    ?? destination.coordinate
                try Task.checkCancellation()
                guard let estimate = try await matrix.searchRouteEstimate(from: origin, to: target,
                    mode: context.mode, preferences: context.preferences) else { return nil }
                return .init(time: estimate.travelTime, distance: estimate.distanceMeters)
            }, onUpdate: onUpdate)
        } else { progressive = nil }
        defer { progressive?.cancel() }
        // The suffix is part of the request, not only a geocoding hint. Searching
        // just "BP" loses the street even when the provider knows its address.
        // Keep the user's spelling: normalized text has no Polish letters.
        let providerQuery = [
            QueryClassifier.original(intent.text, in: query),
            intent.location.map { SearchLocality.nominative(of: $0) ?? QueryClassifier.original($0, in: query) }
        ].compactMap { $0 }.joined(separator: ", ")
        let publicationState = SearchCandidatePublicationState()
        // Publish provider replies before waiting for other sources or route estimates.
        let publishCandidates: ([SearchResult]) -> Void = { candidates in
            let scoped = SearchDeduplicator.mergeAndRank(
                candidates, intent: intent, context: context,
                searchCenter: searchCenter, routeOrigin: routeOrigin,
                allowsExpansion: false)
            let ranked = identities.stabilize(SearchRanking.routeEstimateCandidates(scoped,
                intent: intent, context: context, searchCenter: searchCenter,
                limit: progressive == nil ? 8 : 16))
            publicationState.hasLocalPlaces = publicationState.hasLocalPlaces || ranked.contains { !$0.isContact }
            if ranked.isEmpty, publicationState.hasPublishedResults { return }
            publicationState.hasPublishedResults = publicationState.hasPublishedResults || !ranked.isEmpty
            if let progressive { progressive.publish(ranked) }
            else { onUpdate(ranked) }
        }
        var candidates: [SearchResult]
        if let coordinate = intent.coordinate {
            candidates = [SearchResult(
                destination: Destination(name: CoordinateQueryParser.title(for: query, coordinate: coordinate),
                                         coordinate: coordinate),
                street: nil, houseNumber: nil, city: nil, countryCode: nil)]
        } else if let parcelQuery = intent.parcelQuery, let reference = parcelQuery.reference {
            var requests: [SearchProviderBatch.Request] = []
            if InPostPointProvider.canSearch(reference, query: parcelQuery) {
                requests.append(.init(authoritative: true) {
                    let results = try await InPostPointProvider().search(reference)
                    return results.filter { parcelQuery.matches($0) }
                })
            }
            requests.append(.init {
                try await poi.search(intent, near: searchCenter, route: intent.alongRoute ? context.route : [])
            })
            candidates = try await SearchProviderBatch.search(requests, onUpdate: publishCandidates)
        } else if intent.intent == .address {
            candidates = try await AddressSearchProvider().search(providerQuery, near: searchCenter,
                                                                  includeUUGFallback: includeUUGFallback,
                                                                  includeContacts: includeContacts,
                                                                  onUpdate: publishCandidates)
        } else {
            // Photon indexes principal tags only. A secondary tag such as a
            // cuisine would filter out every place instead of narrowing the list.
            let photonTag = (intent.intent == .category || intent.photonTag == "amenity:post_office")
                && intent.photonTag?.hasPrefix("cuisine:") != true ? intent.photonTag : nil
            var requests: [SearchProviderBatch.Request] = []
            if intent.intent == .brand || intent.intent == .category {
                guard let searchCenter else { throw SearchError.locationRequired }
                // Keep local OSM coverage, but never block faster sources on Overpass.
                requests.append(.init {
                    try await poi.search(intent, near: searchCenter, route: intent.alongRoute ? context.route : [],
                                         mayExpand: { !publicationState.hasLocalPlaces })
                })
            }
            requests.append(.init {
                if let searchCenter, PhotonCategorySearchProvider.supports(intent, endpoint: photon.endpoint) {
                    return try await PhotonCategorySearchProvider(endpoint: photon.endpoint)
                        .search(intent, near: searchCenter)
                }
                return try await photon.search(providerQuery, near: searchCenter, addressesOnly: false, osmTag: photonTag)
            })
            if intent.intent == .place || intent.intent == .unknown, !intent.alongRoute,
               PhotonSearchProvider.houseNumber(in: providerQuery) == nil {
                requests.append(.init { try await photon.towns(providerQuery, near: searchCenter) })
            }
            if let searchCenter, MapKitCategorySearchProvider.supports(intent) {
                requests.append(.init {
                    try await MapKitCategorySearchProvider().search(intent, near: searchCenter)
                })
            }
            requests.append(.init {
                if let searchCenter, intent.photonTag == "amenity:fuel",
                   MapKitCategorySearchProvider.supports(intent) {
                    return try await MapKitCategorySearchProvider().searchTextFallback(intent, near: searchCenter)
                }
                return try await MapKitSearchProvider().search(providerQuery, near: searchCenter)
            })
            if includeContacts, intent.intent != .category, ContactsAccessStatus.current().canReadContacts {
                requests.append(.init {
                    try await ContactsSearchProvider().search(query, near: searchCenter)
                })
            }
            do {
                candidates = try await SearchProviderBatch.search(requests, onUpdate: publishCandidates)
            } catch {
                try Task.checkCancellation()
                guard includeUUGFallback, intent.intent == .place else { throw error }
                let fallback = await GUGiKAddressProvider().search(providerQuery)
                guard !fallback.isEmpty else { throw error }
                candidates = fallback
            }
            if includeUUGFallback, intent.intent == .place, candidates.isEmpty {
                candidates = await GUGiKAddressProvider().search(providerQuery)
            }
        }
        try Task.checkCancellation()
        // Along-route road searches retain extra candidates to compare detours.
        // Transit needs a full journey plan per result, so only plan the visible rows.
        let candidateLimit = intent.alongRoute && context.mode != .transit ? 20 : progressive == nil ? 8 : 16
        let scoped = SearchDeduplicator.mergeAndRank(
            candidates, intent: intent, context: context,
            searchCenter: searchCenter, routeOrigin: routeOrigin)
        var results = identities.stabilize(SearchRanking.routeEstimateCandidates(scoped,
            intent: intent, context: context, searchCenter: searchCenter, limit: candidateLimit))
        if let progressive {
            results = await progressive.complete(results)
        } else if let origin = routeOrigin, !results.isEmpty {
            onUpdate(Array(results.prefix(8)))
            if context.mode == .transit {
                for index in results.indices {
                    try Task.checkCancellation()
                    do {
                        if let estimate = try await routeEstimator(
                            origin, results[index].navigationDestination, context.mode),
                           estimate.travelTime.isFinite, estimate.travelTime >= 0,
                           estimate.distanceMeters.isFinite, estimate.distanceMeters >= 0 {
                            results[index].travelTime = estimate.travelTime
                            results[index].travelDistance = estimate.distanceMeters
                            results[index].travelEstimateStatus = .notRequested
                        } else {
                            results[index].travelEstimateStatus = .unavailable
                        }
                    } catch {
                        try Task.checkCancellation()
                        results[index].travelEstimateStatus = .unavailable
                    }
                    onUpdate(Array(results.prefix(8)))
                }
            } else {
                // List estimates use known access points only. Fetch entrances/parking when
                // a destination is selected, instead of serializing Overpass for every row.
                var routedTargets: [(index: Int, coordinate: Coordinate)] = []
                for index in results.indices {
                    try Task.checkCancellation()
                    let destination = results[index].navigationDestination
                    let target = await POIAccessResolver.shared.cachedTarget(for: destination, mode: context.mode)
                    routedTargets.append((index, target?.coordinate ?? destination.coordinate))
                }
                if !routedTargets.isEmpty {
                    let coordinates = routedTargets.map { $0.coordinate }
                    let rows: [[ValhallaRouteProvider.MatrixCell]]?
                    do {
                        if usesLocalEstimates {
                            rows = nil
                        } else {
                            rows = try await matrix.searchMatrix(sources: [origin], targets: coordinates,
                                mode: context.mode, preferences: context.preferences)
                        }
                    } catch {
                        try Task.checkCancellation()
                        rows = nil
                    }
                    var missingTargets: [(index: Int, coordinate: Coordinate)] = []
                    for (rowIndex, target) in routedTargets.enumerated() {
                        let cell: ValhallaRouteProvider.MatrixCell?
                        if let firstRow = rows?.first, firstRow.indices.contains(rowIndex) {
                            cell = firstRow[rowIndex]
                        } else {
                            cell = nil
                        }
                        if let time = cell?.time, time.isFinite, time >= 0,
                           let distance = cell?.distance, distance.isFinite, distance >= 0 {
                            results[target.index].travelTime = time
                            results[target.index].travelDistance = distance * 1_000
                            results[target.index].travelEstimateStatus = .notRequested
                        } else {
                            results[target.index].travelEstimateStatus = .unavailable
                            missingTargets.append(target)
                        }
                        onUpdate(Array(results.prefix(8)))
                    }
                    // Recover at most two visible results with single routes. Good
                    // matrix cells remain visible and a failed row is never retried.
                    let recovery = Array(missingTargets.filter { $0.index < 8 }.prefix(2))
                    for target in recovery { results[target.index].travelEstimateStatus = .calculating }
                    if !recovery.isEmpty { onUpdate(Array(results.prefix(8))) }
                    for target in recovery {
                        try Task.checkCancellation()
                        do {
                            if let estimate = try await matrix.searchRouteEstimate(from: origin, to: target.coordinate,
                                mode: context.mode, preferences: context.preferences) {
                                try Task.checkCancellation()
                                results[target.index].travelTime = estimate.travelTime
                                results[target.index].travelDistance = estimate.distanceMeters
                                results[target.index].travelEstimateStatus = .notRequested
                            } else {
                                results[target.index].travelEstimateStatus = .unavailable
                            }
                        } catch {
                            try Task.checkCancellation()
                            results[target.index].travelEstimateStatus = .unavailable
                        }
                        onUpdate(Array(results.prefix(8)))
                    }
                    if intent.alongRoute, rows != nil, let routeTarget = context.routeTarget {
                        // Compare the same routing model on both sides; never subtract a stale live ETA.
                        do {
                            let onward = try await matrix.searchMatrix(sources: [origin] + coordinates,
                                targets: [routeTarget], mode: context.mode, preferences: context.preferences)
                            if let baseline = onward.first?.first?.time, baseline.isFinite, baseline >= 0 {
                                for (rowIndex, target) in routedTargets.enumerated() where onward.indices.contains(rowIndex + 1) {
                                    if let first = results[target.index].travelTime,
                                       let second = onward[rowIndex + 1].first?.time, second.isFinite, second >= 0 {
                                        results[target.index].detour = max(0, first + second - baseline)
                                    }
                                }
                            }
                        } catch {
                            try Task.checkCancellation()
                            // An optional detour estimate must never discard places and
                            // travel times already obtained from the first matrix.
                        }
                    }
                }
            }
        }
        try Task.checkCancellation()
        results.sort { a, b in
            SearchRanking.precedes(a, b, intent: intent, context: context, withTravelEstimates: true)
        }
        let visibleResults = Array(results.prefix(8))
        onUpdate(visibleResults)
        return visibleResults
    }

    /// Decides what the words after a category or a brand mean before searching.
    private func resolveScope(of intent: ClassifiedQuery, query: String,
                              near center: Coordinate?) async throws -> (intent: ClassifiedQuery, center: Coordinate?) {
        guard let location = intent.location else { return (intent, center) }
        let spelling = QueryClassifier.original(location, in: query)
        guard let phrase = intent.namedPlaceText else {
            return (intent, try await resolve(location, spelling: spelling, near: center))
        }
        let named = ClassifiedQuery(intent: .place, text: phrase, alongRoute: intent.alongRoute)
        let phraseSpelling = QueryClassifier.original(phrase, in: query)
        async let townReply = try? photon.towns(SearchLocality.nominative(of: location) ?? spelling, near: center)
        async let areaReply = try? photon.search(spelling, near: center, addressesOnly: false)
        async let appleReply = try? MapKitSearchProvider().search(phraseSpelling, near: center)
        async let placeReply = try? photon.search(phraseSpelling, near: center, addressesOnly: false)
        let towns = await townReply ?? []
        let areas = await towns + (areaReply ?? [])
        let places = await (placeReply ?? []) + (appleReply ?? [])
        try Task.checkCancellation()
        let matching = areas.filter { !$0.isPOI && SearchLocality.names($0, location: location) }
        // "hotel Kraków" is a city even when a hotel of that name exists elsewhere.
        let bestRank = matching.map { SearchLocality.scopeRank($0) }.max() ?? 0
        if bestRank > 0, let town = SearchLocality.nearest(
            matching.filter { SearchLocality.scopeRank($0) == bestRank }, to: center) {
            return (intent, town)
        }
        let hasNamedPlace = places.contains { place in
            guard place.isPOI, SearchLocality.containsWords(of: phrase, in: place.destination.name) else { return false }
            return center.map { $0.distance(to: place.destination.coordinate) <= 60_000 } ?? true
        }
        if !hasNamedPlace {
            let nearby = matching.filter { area in
                center.map { $0.distance(to: area.destination.coordinate) <= 60_000 } ?? true
            }
            // A distant street says nothing, but a distant village is a real destination.
            if let area = SearchLocality.nearest(nearby, to: center)
                ?? SearchLocality.nearest(matching.filter { SearchLocality.isTown($0) }, to: center) {
                return (intent, area)
            }
        }
        return (named, center)
    }

    private func resolve(_ location: String, spelling: String, near center: Coordinate?) async throws -> Coordinate {
        let lookup = SearchLocality.nominative(of: location) ?? spelling
        let requests: [SearchProviderBatch.Request] = [
            .init {
                try await photon.towns(lookup, near: center)
            },
            .init {
                try await photon.search(lookup, near: center, addressesOnly: false)
            },
            .init {
                try await MapKitSearchProvider().search(lookup, near: center)
            }
        ]
        let results = try await SearchProviderBatch.search(requests, onUpdate: { _ in })
        // A street name can exist in several cities. Wait for both sources and
        // prefer matching nearby locations instead of whichever provider wins.
        let ranked = results.map { result in
            (result: result, match: SearchRanking.locationMatch(result, location: lookup),
             area: !result.isPOI, named: SearchLocality.names(result, location: lookup),
             town: SearchLocality.scopeRank(result))
        }.sorted { lhs, rhs in
            if lhs.match != rhs.match { return lhs.match > rhs.match }
            // The requested area must not become a shop that only mentions it.
            if lhs.named != rhs.named { return lhs.named }
            if lhs.area != rhs.area { return lhs.area }
            if lhs.named, lhs.town != rhs.town { return lhs.town > rhs.town }
            if let center {
                let leftDistance = center.distance(to: lhs.result.destination.coordinate)
                let rightDistance = center.distance(to: rhs.result.destination.coordinate)
                if leftDistance != rightDistance { return leftDistance < rightDistance }
            }
            return SearchRanking.normalizedIdentity(lhs.result.destination.name)
                < SearchRanking.normalizedIdentity(rhs.result.destination.name)
        }
        guard let coordinate = ranked.first?.result.destination.coordinate else {
            throw SearchError.locationNotFound(spelling)
        }
        return coordinate
    }
}

struct POISearchProvider {
    var endpoint = MapRoadPOIEndpoint.url

    func search(_ intent: ClassifiedQuery, near center: Coordinate?, route: [Coordinate],
                mayExpand: @MainActor () -> Bool = { true }) async throws -> [SearchResult] {
        var results: [SearchResult] = []
        let radii: [Int]
        if intent.parcelQuery?.reference != nil {
            radii = [0]
        } else if !route.isEmpty {
            radii = [1500]
        } else {
            radii = SearchGeographicScope.radii(for: intent).map { Int($0) }
        }
        let searchesRoute = !route.isEmpty && intent.parcelQuery?.reference == nil
        // Bound the entire radius expansion, not each of three requests independently.
        // A long route needs several requests, one for each part.
        let deadline = Date().addingTimeInterval(searchesRoute ? 24 : 12)
        let geometry = route.isEmpty ? nil : RouteProgressGeometry(coordinates: route)
        for (index, radius) in radii.enumerated() {
            try Task.checkCancellation()
            // Faster providers may already have found local matches. Expanding
            // Overpass then adds latency and distant branches with no benefit.
            if index > 0, !mayExpand() { break }
            let remaining = deadline.timeIntervalSinceNow
            guard remaining >= 1 else { throw SearchError.timeout }
            let elements: [Element]
            if searchesRoute {
                elements = try await RouteSearchCorridor.load(route, maximumDuration: remaining) { part, duration in
                    try await self.elements(for: intent, around: RouteSearchCorridor.around(part, radius: Double(radius)),
                                            serverTimeout: 10, maximumDuration: duration)
                }.values
            } else {
                let around: String
                if intent.parcelQuery?.reference != nil {
                    around = ""
                } else {
                    guard let center else { throw SearchError.locationRequired }
                    around = "around:\(radius),\(center.latitude),\(center.longitude)"
                }
                elements = try await self.elements(for: intent, around: around, serverTimeout: 6, maximumDuration: remaining)
            }
            var known = Set<String>()
            results = elements.compactMap { element in
                guard known.insert("\(element.type):\(element.id)").inserted else { return nil }
                guard let lat = element.lat ?? element.center?.lat, let lon = element.lon ?? element.center?.lon,
                      (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
                let coordinate = Coordinate(latitude: lat, longitude: lon)
                if intent.parcelQuery?.reference != nil {
                    if let geometry {
                        guard let projection = geometry.nearestProjection(to: coordinate),
                              projection.distanceFromRoute <= 1_500 else { return nil }
                    }
                } else if route.isEmpty {
                    guard let center else { return nil }
                    guard coordinate.distance(to: center) <= Double(radius) else { return nil }
                } else {
                    guard let projection = geometry?.nearestProjection(to: coordinate), projection.distanceFromRoute <= Double(radius) else { return nil }
                }
                let tags = element.tags ?? [:]
                let street = tags["addr:street"], number = tags["addr:housenumber"]
                let city = tags["addr:city"] ?? tags["addr:place"]
                let address = PostalAddressText.line(street: street, houseNumber: number, place: tags["addr:place"],
                                                     postcode: tags["addr:postcode"], city: tags["addr:city"])
                return SearchResult(destination: Destination(name: ParcelPOI.name(tags: tags, fallback: SearchVocabulary.fallbackName(for: intent), includePickupServices: intent.parcelQuery != nil),
                                                              coordinate: coordinate, address: address),
                                    street: street, houseNumber: number, city: city, countryCode: tags["addr:country"],
                                    isPOI: true, osmID: "\(element.type):\(element.id)", category: ParcelPOI.category(tags: tags, includePickupServices: intent.parcelQuery != nil) ?? OSMPlaceCategory.value(in: tags),
                                    brand: ParcelPOI.brand(tags: tags, includePickupServices: intent.parcelQuery != nil), operatorName: ParcelPOI.operatorName(tags: tags, includePickupServices: intent.parcelQuery != nil),
                                    parcelReferences: ParcelPOI.category(tags: tags) == nil ? [] : ParcelPOI.references(tags: tags),
                                    openingHours: ParcelPOI.openingHours(tags: tags, includePickupServices: intent.parcelQuery != nil),
                                    phone: tags["contact:phone"] ?? tags["phone"] ?? tags["contact:mobile"] ?? tags["mobile"],
                                    website: tags["contact:website"] ?? tags["website"] ?? tags["url"] ?? tags["contact:url"])
            }
            if let parcelQuery = intent.parcelQuery {
                results = results.filter { parcelQuery.matches($0) }
            }
            let namesByID = Dictionary(results.compactMap { result in
                result.osmID.map { ($0, result.destination.name) }
            }, uniquingKeysWith: { first, _ in first })
            await OpenStreetMapPlaceDetailsProvider.cacheSearchDetails(elements.compactMap { element in
                let id = "\(element.type):\(element.id)"
                guard let tags = element.tags, let name = namesByID[id] else { return nil }
                return (id: id, name: name, tags: tags)
            })
            // Expand only when this area is empty; a later network failure must not
            // discard nearby shops already found in the first radius.
            if !results.isEmpty { break }
        }
        return results
    }

    private func elements(for intent: ClassifiedQuery, around: String, serverTimeout: Int,
                          maximumDuration: TimeInterval) async throws -> [Element] {
        let timeout = max(1, min(serverTimeout, Int(maximumDuration) - 1))
        let selectors = intent.parcelQuery?.selectors(around: around)
            ?? "nwr\(intent.filter ?? "")(\(around));"
        let query = "[out:json][timeout:\(timeout)];\(selectors)out center tags;"
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = min(Double(timeout) + 2, maximumDuration)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = [URLQueryItem(name: "data", value: query)]
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await OSMRequestTransport.shared.data(for: request, priority: true,
                                                                      maximumDuration: maximumDuration)
        guard let http = response as? HTTPURLResponse else { throw SearchError.unavailable }
        guard (200...299).contains(http.statusCode) else { throw SearchError.httpStatus(http.statusCode) }
        let decoded = try await Self.decode(data)
        if let remark = decoded.remark {
            let message = remark.lowercased()
            throw message.contains("timeout") || message.contains("timed out")
                ? SearchError.timeout : SearchError.unavailable
        }
        return decoded.elements
    }

    @concurrent private static func decode(_ data: Data) async throws -> Reply {
        try JSONDecoder().decode(Reply.self, from: data)
    }

    nonisolated private struct Reply: Decodable { let elements: [Element]; let remark: String? }
    nonisolated private struct Element: Decodable {
        let type: String; let id: Int64; let lat: Double?; let lon: Double?; let center: Center?; let tags: [String: String]?
    }
    nonisolated private struct Center: Decodable { let lat: Double; let lon: Double }
}

extension ValhallaRouteProvider {
    struct MatrixCell: Decodable { let time: Double?; let distance: Double? }
    private struct MatrixReply: Decodable { let sources_to_targets: [[MatrixCell]] }

    func searchMatrix(sources: [Coordinate], targets: [Coordinate], mode: TransportMode,
                      preferences: RoutingPreferences) async throws -> [[MatrixCell]] {
        guard endpoint.scheme == "https", mode != .transit else { throw RoutingError.invalidEndpoint }
        var request = URLRequest(url: endpoint.appendingPathComponent("sources_to_targets"))
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("NaviAstra", forHTTPHeaderField: "X-Client-Id")
        var payload: [String: Any] = ["sources": sources.map { ["lat": $0.latitude, "lon": $0.longitude] },
                                      "targets": targets.map { ["lat": $0.latitude, "lon": $0.longitude] },
                                      "costing": mode.valhallaCosting, "units": "kilometers", "verbose": true]
        if mode == .car {
            var options: [String: Any] = [:]
            if preferences.avoidTolls { options["use_tolls"] = 0.0 }
            if preferences.avoidHighways { options["use_highways"] = 0.0 }
            if preferences.avoidFerries { options["use_ferry"] = 0.0 }
            if preferences.avoidUnpaved { options["exclude_unpaved"] = true }
            payload["costing_options"] = ["auto": options]
        }
        try preferences.applyValhallaOptions(to: &payload, mode: mode)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        try await ValhallaRequestGate.shared.waitUntilAllowed(for: endpoint)
        let (data, response) = try await URLSession.shared.data(for: request)
        try ValhallaServices.validate(data: data, response: response)
        let rows = try JSONDecoder().decode(MatrixReply.self, from: data).sources_to_targets
        guard rows.count == sources.count, rows.allSatisfy({ $0.count == targets.count }) else { throw RoutingError.invalidResponse }
        return rows
    }
}
