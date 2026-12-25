import Foundation
import Observation

@MainActor @Observable
final class NavigationState {
    var searchMapCenter: Coordinate?
    var routeOriginMapSelectionActive = false
    var searchResults: [SearchResult] = []
    var arrivalLocation: NavigationLocation?
    var location: NavigationLocation?
    var isLocationAuthorized = false
    var cameraLocation: NavigationLocation?
    var deviceHeading: Double?
    var route: NavigationRoute? {
        didSet {
            guard oldValue?.id != route?.id else { return }
            speedLimitRemainingMeters = nil
            signalLossPrediction = .none
            predictedRouteDistance = nil
            alternativeMarkers = []
            routeOffer = nil
        }
    }
    var transportMode: TransportMode = .car
    var journeyTimeMode: JourneyTimeMode = .now
    var journeyTargetTime = Date()
    var laterTransitRoutes: [NavigationRoute] = []
    var isLoadingLaterTransitRoutes = false
    var didSearchLaterTransitRoutes = false
    // Keep provider order stable when the selected route changes.
    var routeOptions: [NavigationRoute] = []
    var alternatives: [NavigationRoute] {
        routeOptions.filter { $0.id != route?.id }
    }
    /// Podczas jazdy mapa pokazuje tylko warianty, na które można jeszcze skręcić.
    var visibleAlternatives: [NavigationRoute] {
        guard status == .navigating || status == .rerouting else { return alternatives }
        let reachable = Set(alternativeMarkers.map(\.routeID))
        return alternatives.filter { reachable.contains($0.id) }
    }
    var alternativeMarkers: [RouteAlternativeMarker] = []
    var routeOffer: RouteOffer?
    var destinationCard: DestinationCard?
    var routeGeometryProgress: Double {
        guard let route, progress?.geometryRouteID == route.id else { return 0 }
        return progress?.geometryProgress ?? 0
    }
    var routeOrigin: RoutePoint?
    var routePlan: RoutePlan? {
        guard let destination,
              let origin = routeOrigin ?? location.map({
                  RoutePoint(Destination(name: "Twoja lokalizacja", coordinate: $0.coordinate),
                             source: .currentLocation)
              }) else { return nil }
        return RoutePlan(origin: origin,
                         destination: RoutePoint(destination, source: destination.poi == nil ? .search : .poi))
    }
    var destination: Destination?
    var arrivalHours: ArrivalHoursNotice?
    var destinationParking: DestinationParkingSuggestions?
    var parkingChoice: DestinationParkingChoice?
    /// Właściwy cel, gdy trasa prowadzi na wybrany parking.
    var placeBeyondParking: Destination? {
        parkingChoice.flatMap { $0.parkingID == destination?.id ? $0.place : nil }
    }
    var arrivalHoursNotice: ArrivalHoursNotice? {
        arrivalHours.flatMap { $0.placeID == (placeBeyondParking ?? destination)?.id ? $0 : nil }
    }
    var destinationParkingSuggestions: DestinationParkingSuggestions? {
        destinationParking.flatMap { $0.destinationID == destination?.id ? $0 : nil }
    }
    var navigationTarget: POINavigationTarget?
    var waypoints: [Destination] = []
    var evChargingStops: [Destination] = []
    var evEstimatedBatteryPercent: Double?
    var evEstimatedRangeKilometers: Double?
    var waypointNavigationTargets: [UUID: POINavigationTarget] = [:]
    var pendingWaypointIDs: [UUID] = []
    var routingPreferences = RoutingPreferences()
    var progress: RouteProgress?
    var mapMatchingResult: MapMatchingResult?
    var deviationState: RouteDeviationState = .onRoute
    var routeReliability: RouteReliability?
    var etaConfidence: ETAConfidence?
    var laneGuidance: LaneGuidance?
    var guidanceQuality: GuidanceQuality?
    var routeMatch: NavigationRouteMatch?
    var transitProgress: TransitNavigationProgress?
    var transitPlanningPhase: TransitPlanningPhase?
    var status: NavigationStatus = .idle
    var cameraState: NavigationCameraState = .browse
    var cameraIntent: CameraIntent?
    var cameraCommandID = 0
    var routeRevealProgress = 1.0
    var weakGPS = false
    var signalLossPrediction = SignalLossPrediction.none
    /// Szacowane miejsce na trasie od ostatniego odczytu GPS, na przykład w tunelu.
    var predictedRouteDistance: Double?
    /// GPS milczy dłużej niż zwykle i nie ma na czym oprzeć szacowania pozycji.
    var isPositionLost: Bool { weakGPS && predictedRouteDistance == nil }
    var gpsQuality: GPSQuality = .noSignal
    var estimatedArrival: Date?
    var lastTrip: TripRecord?
    var errorMessage: String?
    var voicePreferences = VoiceGuidancePreferences.load() {
        didSet { voicePreferences.save() }
    }
    var voiceEnabled: Bool {
        get { voicePreferences.isEnabled }
        set {
            var updated = voicePreferences
            updated.isEnabled = newValue
            voicePreferences = updated
        }
    }
    var speedLimitKph: Int? {
        didSet { if oldValue != speedLimitKph { speedLimitRemainingMeters = nil } }
    }
    var speedLimitRemainingMeters: Double?
    var speedLimitSource: SpeedLimitSource?
    var speedLimitMessage: String?
    var roadSafetyAlerts: [RoadSafetyAlert] = []
    var roadSafetyStatus: RoadSafetyStatus = .idle
    var roadAlertRoadSegments: [OSMRoadSpeedSegment]?
    /// Whether the map and warnings show the signs; steady through short gaps in road matching.
    var routeAlertsVisible = false
    // Alert positions are measured on the polyline, independently of provider route distance.
    var roadAlertRouteDistance: Double {
        guard status == .navigating || status == .rerouting,
              let route, let routeMatch, routeMatch.routeID == route.id else { return 0 }
        return routeMatch.match.projection.alongRoute
    }
    var traffic: TrafficSnapshot?
    var trafficStatus: TrafficStatus = .notConfigured
    var trafficLightTileURLTemplate: String?
    var trafficDarkTileURLTemplate: String?
    var trafficLightIncidentTileURLTemplate: String?
    var trafficDarkIncidentTileURLTemplate: String?
    var nearbySuggestions: [RouteStopSuggestion] = []
    var nearbyStatus: NearbySearchStatus = .idle
    /// Part of the route could not be checked, so the list may be incomplete.
    var nearbySearchIsIncomplete = false
    var transitVehicles: [TransitVehicle] = []
    var transitVehiclesUpdatedAt: Date?
    var transitStops: [TransitStop] = []
    var transitBackgroundLocationAvailable = false
}

enum TrafficStatus: Equatable {
    case notConfigured, updating, available, unavailable(String)
}

enum NearbySearchStatus: Equatable {
    case idle, searching, available, unavailable(String)
}

enum EVPlanningError: LocalizedError {
    case rangeNotConfigured, consumptionNotConfigured, chargersUnavailable, batteryDepleted

    var errorDescription: String? {
        switch self {
        case .rangeNotConfigured:
            "Wpisz szacowany zasięg EV w ustawieniach, aby uwzględnić postoje na ładowanie."
        case .consumptionNotConfigured:
            "Wpisz zużycie energii oraz maksymalną moc ładowania auta w ustawieniach EV."
        case .chargersUnavailable:
            "Nie znaleziono wystarczającej liczby publicznych ładowarek ze znanym złączem i mocą w danych OpenStreetMap."
        case .batteryDepleted:
            "Szacowany zasięg baterii został wykorzystany. Potwierdź aktualny poziom baterii w ustawieniach EV, aby przeliczyć trasę."
        }
    }
}
