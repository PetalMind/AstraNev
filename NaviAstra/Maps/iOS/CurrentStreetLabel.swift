import MapLibre
import QuartzCore
import UIKit

/// Nazwa ulicy, po której jedzie użytkownik. Trasa ma pierwszeństwo, a pobrane drogi OSM
/// uzupełniają odcinki bez nazwy i jazdę poza trasą.
@MainActor
enum CurrentStreetResolver {
    static func name(in state: NavigationState) -> String? {
        guard let location = state.location, (0...50).contains(location.accuracy) else { return nil }
        if let predicted = state.predictedRouteDistance { return predictedStreet(in: state, at: predicted) }
        return routeStreet(in: state, at: location) ?? mappedRoad(in: state, at: location)
    }

    private static func routeStreet(in state: NavigationState, at location: NavigationLocation) -> String? {
        guard state.deviationState == .onRoute || state.deviationState == .suspicious,
              let route = state.route, let match = state.routeMatch, match.routeID == route.id,
              !match.isAmbiguous, match.match.confidence >= 0.4,
              match.match.projection.distanceFromRoute <= 35,
              abs(match.locationTimestamp.timeIntervalSince(location.timestamp)) <= 5 else { return nil }
        let segment = match.match.projection.segment
        // Koniec odcinka przy postoju i początek następnego mają ten sam punkt; liczy się ten drugi.
        return route.maneuvers.last { $0.shapeIndex <= segment }.flatMap { preferredName($0.streetNames) }
    }

    /// Bez GPS ulica wynika z szacowanego miejsca na trasie.
    private static func predictedStreet(in state: NavigationState, at distance: Double) -> String? {
        guard let route = state.route else { return nil }
        let positions = RouteProgressGeometry(route).cumulativeDistances
        return route.maneuvers.last {
            positions.indices.contains($0.shapeIndex) && positions[$0.shapeIndex] <= distance
        }.flatMap { preferredName($0.streetNames) }
    }

    private static func mappedRoad(in state: NavigationState, at location: NavigationLocation) -> String? {
        guard location.accuracy <= 20, let roads = state.roadAlertRoadSegments, !roads.isEmpty,
              let context = RoadAlertRoadResolver.context(at: location.coordinate, roads: roads,
                                                          requireDirection: false),
              let position = MapMatcher.project(location.coordinate, onto: context.road),
              position.distanceFromRoute <= 12,
              context.road.indices.contains(position.segment + 1),
              let road = roads.first(where: { $0.id == context.roadID }) else { return nil }
        if location.speed >= 2, (0..<360).contains(location.course) {
            // Przecznica mijana na skrzyżowaniu bywa bliżej niż własna jezdnia.
            let radians = location.course * .pi / 180
            let ahead = Coordinate(latitude: location.coordinate.latitude + cos(radians) * 0.0001,
                                   longitude: location.coordinate.longitude + sin(radians) * 0.0001
                                       / max(0.1, cos(location.coordinate.latitude * .pi / 180)))
            guard RoadGeometryAlignment.isAligned(location.coordinate, ahead, context.road[position.segment],
                                                  context.road[position.segment + 1]) else { return nil }
        }
        let references = (road.tags["ref"] ?? "").split(separator: ";").map(String.init)
        return preferredName([road.tags["name:pl"], road.tags["name"]].compactMap { $0 } + references)
    }

    /// „aleja Włókniarzy” mówi kierowcy więcej niż „91”; numer zostaje dla dróg bez nazwy.
    private static func preferredName(_ names: [String]) -> String? {
        let names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return names.first { VoiceGuidancePhrases.roadNumber($0) == nil } ?? names.first
    }
}

/// Etykieta pod strzałką. Jest częścią widoku znacznika, więc porusza się razem z nim.
@MainActor
final class CurrentStreetLabel {
    private struct Fix: Equatable {
        let location: Date
        let match: Date?
        let routeID: UUID?
        let deviation: RouteDeviationState
        let hasRoads: Bool
        let predictedDistance: Double?
    }
    private struct Appearance: Equatable {
        let name: String
        let markerSize: CGSize
        let maximumWidth: CGFloat
        let dark: Bool
    }

    private static let height: CGFloat = 28
    private static let markerCanvas: CGFloat = 64
    private let badge = StreetBadge()
    private var fix: Fix?
    private var resolvedName: String?
    private var lastName: String?
    private var lastNameTime: CFTimeInterval = 0
    private var appearance: Appearance?

    /// Nazwa widoczna teraz pod strzałką.
    private(set) var visibleName: String?

    func frame(in map: UIView) -> CGRect? {
        guard visibleName != nil, let parent = badge.superview, parent.window != nil else { return nil }
        return parent.convert(badge.frame, to: map)
    }

    func update(in markerView: UIView, markerSize: CGSize, on map: MLNMapView, state: NavigationState,
                padding: CameraPadding, dark: Bool) {
        visibleName = nil
        defer { badge.isHidden = visibleName == nil }
        guard state.status == .navigating || state.status == .rerouting, state.transportMode != .transit,
              let location = state.location else {
            fix = nil
            resolvedName = nil
            lastName = nil
            return
        }
        guard let name = stableName(in: state, location: location) else { return }

        let top = markerSize.height / 2 + 23 * markerSize.height / Self.markerCanvas
        if state.cameraState.usesNavigationPerspective {
            // Kamera zostawia pod strzałką do 56 pt, a przy rozwiniętym panelu mniej.
            let available = map.bounds.height - CGFloat(padding.top + padding.bottom)
            guard top - markerSize.height / 2 + Self.height <= min(56, available / 2) + 4 else { return }
        } else if map.zoomLevel < 14 {
            return
        }
        // Po prawej stronie stoi kolumna przycisków mapy.
        let maximumWidth = min(220, map.bounds.width - 160)
        guard maximumWidth >= 80 else { return }

        if badge.superview !== markerView { markerView.addSubview(badge) }
        let next = Appearance(name: name, markerSize: markerSize, maximumWidth: maximumWidth, dark: dark)
        if appearance != next {
            appearance = next
            let width = min(maximumWidth, StreetBadge.width(of: name, current: true))
            badge.frame = CGRect(x: ((markerSize.width - width) / 2).rounded(), y: top.rounded(),
                                 width: width, height: Self.height)
            badge.render(name: name, current: true, dark: dark, anchor: .zero)
        }
        visibleName = name
    }

    /// Pozycję sprawdzamy raz na odczyt GPS. Krótka niepewność, zwykle w środku skrętu,
    /// nie gasi nazwy.
    private func stableName(in state: NavigationState, location: NavigationLocation) -> String? {
        let current = Fix(location: location.timestamp, match: state.routeMatch?.locationTimestamp,
                          routeID: state.route?.id, deviation: state.deviationState,
                          hasRoads: state.roadAlertRoadSegments?.isEmpty == false,
                          predictedDistance: state.predictedRouteDistance)
        if fix != current {
            fix = current
            resolvedName = CurrentStreetResolver.name(in: state)
        }
        let now = CACurrentMediaTime()
        let isCurrent = state.predictedRouteDistance != nil && state.gpsQuality != .noSignal
            || abs(Date().timeIntervalSince(location.timestamp)) <= 10
        if let resolvedName, isCurrent {
            lastName = resolvedName
            lastNameTime = now
            return resolvedName
        }
        return now - lastNameTime <= 3 ? lastName : nil
    }
}
