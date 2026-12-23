import Foundation
import Observation

struct RouteWeatherSample: Identifiable, Equatable {
    var id: Int { index }
    let index: Int
    let startDistance: Double
    let endDistance: Double
    let sampleDistance: Double
    let coordinates: [Coordinate]
    let weather: WeatherVisualState
}

/// Forecast points spread evenly over the remaining route and the part each one describes.
nonisolated struct WeatherRoutePlan: Sendable {
    static let spacing = 15_000.0
    /// Enough for about 600 km at the full density; longer routes get wider gaps.
    static let maximumPoints = 41

    let start: Double
    let length: Double
    var distances: [Double] = []
    var points: [Coordinate] = []
    var ranges: [ClosedRange<Double>] = []
    var segments: [[Coordinate]] = []

    @concurrent static func make(for coordinates: [Coordinate], progress: Double) async -> Self {
        let geometry = RouteProgressGeometry(coordinates: coordinates)
        let length = geometry.length
        let start = min(length, max(0, progress * length))
        var plan = Self(start: start, length: length)
        let remaining = length - start
        guard remaining >= 100 else { return plan }
        let count = min(maximumPoints, max(2, Int(ceil(remaining / spacing)) + 1))
        plan.distances = (0..<count).map { start + remaining * Double($0) / Double(count - 1) }
        plan.points = plan.distances.compactMap(geometry.coordinate(at:))
        plan.ranges = plan.distances.indices.map { index in
            let lower = index == 0 ? start : (plan.distances[index - 1] + plan.distances[index]) / 2
            let upper = index == count - 1 ? length : (plan.distances[index] + plan.distances[index + 1]) / 2
            return lower...upper
        }
        plan.segments = plan.ranges.map { geometry.corridor(from: $0.lowerBound, through: $0.upperBound) }
        return plan
    }
}

@MainActor @Observable
final class WeatherStore {
    var current: WeatherVisualState?
    var samples: [RouteWeatherSample] = []
    var routeID: UUID?
    var updatedAt: Date?
    var status = "Pogoda oczekuje na lokalizację"
    static let refreshInterval: TimeInterval = 600
    private static let lifetime: TimeInterval = 1_800
    @ObservationIgnored private let provider: any WeatherProviding
    @ObservationIgnored private var currentSource: (location: Coordinate, date: Date)?
    @ObservationIgnored private var routeForecast: (date: Date, arrival: Date, complete: Bool)?

    init(provider: any WeatherProviding = OpenMeteoWeatherProvider()) { self.provider = provider }

    func clear() {
        current = nil; samples = []; routeID = nil; updatedAt = nil
        currentSource = nil; routeForecast = nil
        status = "Pogoda jest wyłączona"
    }

    /// Returns false when the download failed and should be repeated soon.
    @discardableResult
    func refresh(location: Coordinate?, route: NavigationRoute?, progress: Double,
                 remainingTime: TimeInterval?, departure: Date) async -> Bool {
        if routeID != route?.id { samples = []; routeID = route?.id; routeForecast = nil }
        // Weather from another region or from half an hour ago is not the current weather.
        if let source = currentSource, let location, source.location.distance(to: location) <= 25_000,
           Date().timeIntervalSince(source.date) < Self.lifetime {} else { current = nil; currentSource = nil }
        guard let location else {
            samples = []; routeForecast = nil; status = "Pogoda niedostępna — brak lokalizacji"; return true
        }
        if current == nil { status = "Pobieranie pogody…" }
        let duration = max(0, remainingTime ?? route?.expectedTravelTime ?? 0)
        let arrival = departure.addingTimeInterval(duration)
        // Driving to the next area needs only its current weather, not the whole route again.
        let routeIsFresh = routeForecast.map {
            Date().timeIntervalSince($0.date) < Self.refreshInterval - 5 && abs(arrival.timeIntervalSince($0.arrival)) <= 900
        } ?? false
        do {
            var plan: WeatherRoutePlan?
            if let route, !routeIsFresh { plan = await WeatherRoutePlan.make(for: route.coordinates, progress: progress) }
            try Task.checkCancellation()
            let forecasts = try await provider.forecasts(for: [location] + (plan?.points ?? []))
            try Task.checkCancellation()
            current = forecasts.first?.at(Date(), currentConditions: true)
            currentSource = current == nil ? nil : (location, Date())
            if let plan {
                samples = plan.points.indices.compactMap { index in
                    let eta = departure.addingTimeInterval(duration * (plan.distances[index] - plan.start)
                                                           / max(1, plan.length - plan.start))
                    guard let weather = forecasts[index + 1].at(eta) else { return nil }
                    return RouteWeatherSample(index: index, startDistance: plan.ranges[index].lowerBound,
                                              endDistance: plan.ranges[index].upperBound,
                                              sampleDistance: plan.distances[index],
                                              coordinates: plan.segments[index], weather: weather)
                }
                routeForecast = (Date(), arrival, samples.count == plan.points.count)
            }
            if route == nil || plan != nil { updatedAt = Date() }
            status = current == nil ? "Brak danych o bieżącej pogodzie" : "Prognoza"
            if routeForecast?.complete == false { status += " · niepełna prognoza trasy" }
            return true
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return true }
            // The last forecast is still useful until it expires.
            if updatedAt.map({ Date().timeIntervalSince($0) < Self.lifetime }) != true {
                samples = []; updatedAt = nil; routeForecast = nil
            }
            status = current == nil && samples.isEmpty
                ? "Pogoda chwilowo niedostępna" : "Prognoza · nie udało się jej odświeżyć"
            return false
        }
    }

    func upcoming(progress: Double, route: NavigationRoute?, remainingTime: TimeInterval?) -> String? {
        guard let route, route.id == routeID, let updatedAt, Date().timeIntervalSince(updatedAt) < 1800 else { return nil }
        let length = RouteProgressGeometry(route).length
        let position = max(0, min(1, progress)) * length
        guard let sample = samples.first(where: { $0.endDistance > position && $0.weather.condition.isHazard }) else { return nil }
        let distance = max(0, sample.startDistance - position)
        let minutes = max(1, Int(ceil((remainingTime ?? route.expectedTravelTime) * distance / max(1, length - position) / 60)))
        let span = max(1, Int(((sample.endDistance - max(position, sample.startDistance)) / 1000).rounded()))
        if distance < 500 { return "\(sample.weather.condition.title) na tym odcinku · około \(span) km · prognoza" }
        return "\(sample.weather.condition.title) za około \(max(1, Int((distance / 1000).rounded()))) km · ~\(minutes) min · prognoza"
    }
}
