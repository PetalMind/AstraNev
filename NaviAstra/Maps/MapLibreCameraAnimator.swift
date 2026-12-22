#if os(iOS)
import MapLibre
import UIKit

enum MapLibreCameraAnimator {
    @discardableResult
    static func apply(_ intent: CameraIntent, state: NavigationCameraState, to map: MLNMapView,
                      continuousFollow: Bool = false,
                      completionHandler: (() -> Void)? = nil) -> Bool {
        guard isValid(intent.target), intent.zoom.isFinite, intent.pitch.isFinite,
              intent.bearing.isFinite else { return false }
        let validBounds = intent.bounds.filter { isValid($0) }
        if !validBounds.isEmpty,
           state == .destinationPreview || state == .routeOverview || state == .arrived ||
            state.usesNavigationPerspective {
            // Pinezka celu potrzebuje miejsca nad punktem, a linia trasy oddechu przy panelach.
            var padding = intent.padding
            let freeHeight = Double(map.bounds.height) - padding.top - padding.bottom
            padding.top += min(40, max(0, freeHeight * 0.12))
            padding.bottom += min(20, max(0, freeHeight * 0.06))
            let insets = map.contentInset
            let covered = CameraPadding(top: padding.top + Double(insets.top),
                                        left: padding.left + Double(insets.left),
                                        bottom: padding.bottom + Double(insets.bottom),
                                        right: padding.right + Double(insets.right))
            let pitch = min(60, max(0, intent.pitch))
            guard let fit = RouteOverviewFit(validBounds, bearing: intent.bearing, pitch: pitch,
                                             padding: covered, width: Double(map.bounds.width),
                                             height: Double(map.bounds.height)) else { return false }
            let altitude = MLNAltitudeForZoomLevel(fit.zoom, CGFloat(pitch), fit.center.latitude,
                                                   map.bounds.size)
            guard altitude.isFinite else { return false }
            // Środek, skala, obrót i pochylenie zmieniają się razem, w jednym ruchu.
            let camera = map.camera
            camera.centerCoordinate = fit.center.cl
            camera.pitch = CGFloat(pitch)
            camera.heading = intent.bearing.truncatingRemainder(dividingBy: 360)
            camera.altitude = altitude
            map.setCamera(camera, withDuration: travelTime(for: intent, on: map, to: fit.center, zoom: fit.zoom),
                          animationTimingFunction: CAMediaTimingFunction(name: .easeInEaseOut),
                          edgePadding: UIEdgeInsets(top: CGFloat(padding.top), left: CGFloat(padding.left),
                                                    bottom: CGFloat(padding.bottom), right: CGFloat(padding.right)),
                          completionHandler: completionHandler)
            return true
        }
        let camera = map.camera
        camera.centerCoordinate = intent.target.cl
        let pitch = min(60, max(0, intent.pitch))
        let targetAltitude = MLNAltitudeForZoomLevel(
            intent.zoom, CGFloat(pitch), intent.target.latitude, map.bounds.size)
        guard targetAltitude.isFinite else { return false }
        camera.pitch = CGFloat(pitch)
        camera.heading = intent.bearing.truncatingRemainder(dividingBy: 360)
        camera.altitude = max(120, targetAltitude)
        let defaultDuration: TimeInterval = switch state {
        case .startingNavigation: NavigationCameraTiming.start
        case .maneuverNow: 0.45
        case .leavingManeuver: 0.7
        case .approachingManeuver: 0.4
        case .followNavigation, .rerouting, .weakGPS: 0.28
        default: travelTime(for: intent, on: map, to: intent.target, zoom: intent.zoom)
        }
        let duration = intent.animationDuration ?? defaultDuration
        // The policy already smooths the navigation intent. Easing every GPS
        // update would repeatedly brake and accelerate an otherwise steady drive.
        let timing = continuousFollow ? CAMediaTimingFunction(name: .linear) : nil
        map.setCamera(camera, withDuration: duration, animationTimingFunction: timing,
                      edgePadding: UIEdgeInsets(top: intent.padding.top, left: intent.padding.left,
                                                bottom: intent.padding.bottom, right: intent.padding.right),
                      completionHandler: completionHandler)
        return true
    }

    /// Dalszy cel dostaje dłuższy ruch, a przy redukcji ruchu mapa pokazuje go od razu.
    private static func travelTime(for intent: CameraIntent, on map: MLNMapView,
                                 to center: Coordinate, zoom: Double) -> TimeInterval {
        if let duration = intent.animationDuration { return duration }
        guard !UIAccessibility.isReduceMotionEnabled else { return 0 }
        let start = map.camera.centerCoordinate
        return RouteOverviewFit.travelDuration(
            from: Coordinate(latitude: start.latitude, longitude: start.longitude), zoom: map.zoomLevel,
            to: center, zoom: zoom,
            viewportSide: Double(min(map.bounds.width, map.bounds.height)))
    }

    private static func isValid(_ coordinate: Coordinate) -> Bool {
        coordinate.latitude.isFinite && (-90...90).contains(coordinate.latitude) &&
            coordinate.longitude.isFinite && (-180...180).contains(coordinate.longitude)
    }
}
#endif
