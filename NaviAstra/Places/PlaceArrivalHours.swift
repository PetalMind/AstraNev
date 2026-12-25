import Foundation

/// Godziny otwarcia celu trasy: z pamięci, z OpenStreetMap, a potem ze strony miejsca.
enum PlaceArrivalHours {
    /// `success(nil)` oznacza, że źródła odpowiedziały, ale godzin nie ma.
    static func schedule(for place: Destination) async -> Result<PlaceOpeningHours?, any Error> {
        guard let poi = place.poi else { return .success(nil) }
        let osmObject = poi.provider == .openStreetMap ? OpenStreetMapObjectID(poi.osmID) : nil
        let identity = PlaceIdentity(provider: poi.provider, externalID: osmObject?.value.description ?? poi.osmID,
                                     providerID: poi.providerID, osmType: osmObject?.type,
                                     coordinate: place.coordinate, name: place.name, category: poi.category,
                                     address: place.address, brand: poi.brand, operatorName: poi.operatorName)
        if poi.provider == .inPost {
            do { return .success(await hours(from: try await InPostPointProvider().details(for: identity), at: place)) }
            catch { return .failure(error) }
        }
        let provider = OpenStreetMapPlaceDetailsProvider()
        if let cached = await provider.cachedDetails(for: identity),
           let found = await hours(from: PlaceSearchOpeningHours.removingExpiredHours(from: cached), at: place) {
            return .success(found)
        }
        var details: PlaceDetails?
        var failure: (any Error)?
        do { details = try await provider.details(for: identity) }
        catch PlaceDetailsError.notMatched { details = nil }
        catch { failure = error }
        guard !Task.isCancelled else { return .failure(CancellationError()) }
        if let found = await hours(from: details, at: place) { return .success(found) }
        let enriched = await provider.supplementalDetails(details ?? .partial(for: identity), for: identity, hoursOnly: true)
        if let found = await hours(from: enriched, at: place) { return .success(found) }
        if let failure { return .failure(failure) }
        return .success(nil)
    }

    private static func hours(from details: PlaceDetails?, at place: Destination) async -> PlaceOpeningHours? {
        guard let details, let raw = details.openingHours,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var country = details.countryCode
        var zone = details.timeZoneIdentifier ?? (country?.lowercased() == "pl" ? "Europe/Warsaw" : nil)
        if zone == nil || country == nil {
            let context = await PlaceTimeZoneResolver.context(for: place.coordinate)
            zone = zone ?? context?.timeZoneIdentifier
            country = country ?? context?.countryCode
        }
        guard let zone else { return nil }
        return PlaceOpeningHours(rawValue: raw, coordinate: details.coordinate ?? place.coordinate,
                                 countryCode: country, timeZoneIdentifier: zone)
    }
}
