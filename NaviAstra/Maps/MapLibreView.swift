import Foundation
import MapLibre
import OSLog
import QuartzCore
import SwiftUI
import UIKit

#if DEBUG
/// Ephemeral framing for native visual audits; never changes GPS or saved preferences.
@MainActor
private func applyRoadAuditCamera(to map: MLNMapView) -> Bool {
    guard let raw = ProcessInfo.processInfo.environment["NAVIASTRA_MAP_AUDIT_CAMERA"] else { return false }
    let values = raw.split(separator: ",").compactMap { Double($0) }
    guard (3...4).contains(values.count), values.allSatisfy(\.isFinite),
          (-85...85).contains(values[0]), (-180...180).contains(values[1]), (14.5...20).contains(values[2]),
          values.count == 3 || (0...60).contains(values[3]) else { return false }
    if abs(map.centerCoordinate.latitude - values[0]) > 0.0000001
        || abs(map.centerCoordinate.longitude - values[1]) > 0.0000001 || abs(map.zoomLevel - values[2]) > 0.001 {
        map.setCenter(CLLocationCoordinate2D(latitude: values[0], longitude: values[1]), zoomLevel: values[2], animated: false)
    }
    if values.count == 4, abs(map.camera.pitch - values[3]) > 0.1 {
        let camera = map.camera
        camera.pitch = values[3]
        map.setCamera(camera, animated: false)
    }
    return true
}
#endif

@MainActor
private final class PuckDisplayLinkTarget: NSObject {
    weak var coordinator: MapLibreView.Coordinator?

    @objc func render(_ link: CADisplayLink) {
        coordinator?.renderPuckFrame(link)
    }
}

private struct TrafficMapEvent {
    let id: String
    let coordinate: Coordinate
    let title: String
    let subtitle: String
    let categoryLabel: String
    let presentation: TrafficMapPresentation
    let isMapPOI: Bool
    let displayPriority: Int
    let compactIncident: Bool
    let family: MapMarkerGrouping.Family

    init?(_ incident: TrafficIncident, navigating: Bool, routeDistance: Double?) {
        guard let alert = incident.mapAlert(showsCongestion: navigating) else { return nil }
        id = "incident:\(incident.id)"
        coordinate = incident.coordinate
        title = alert.title
        if let routeDistance, let ahead = incident.distanceAlongRoute.map({ $0 - routeDistance }), ahead >= 0 {
            subtitle = "\(PolishRegionalFormat.distance(ahead)) przed Tobą. \(incident.mapSubtitle)"
        } else {
            subtitle = incident.mapSubtitle
        }
        categoryLabel = alert.title
        presentation = TrafficMapPresentation(incident, symbolName: alert.symbolName)
        isMapPOI = false
        compactIncident = navigating
        displayPriority = incident.isRoadClosure ? 950 : 850
        family = .incident
    }

    init(_ alert: RoadSafetyAlert, routeDistance: Double, navigating: Bool) {
        id = "alert:\(alert.id)"
        coordinate = alert.coordinate
        title = alert.title
        subtitle = alert.mapSubtitle(from: routeDistance)
        categoryLabel = alert.type.title
        presentation = TrafficMapPresentation(alert)
        isMapPOI = false
        compactIncident = navigating && alert.type.isTrafficIncident
        displayPriority = MapDisplayPriorityEngine.priority(of: alert)
        family = alert.type.isTrafficIncident ? .incident : alert.type.isEnforcement ? .camera : .roadDetail
    }

    init(_ poi: MapRoadPOI) {
        id = poi.id
        coordinate = poi.coordinate
        title = poi.title
        subtitle = poi.subtitle
        categoryLabel = poi.category.title
        presentation = TrafficMapPresentation(poi)
        isMapPOI = true
        compactIncident = false
        displayPriority = poi.category == .speedCameras ? 700 : 300
        family = poi.category == .speedCameras ? .camera : .roadDetail
    }
}

struct MapLibreView: UIViewRepresentable {
    let scene: MapScene

    var state: NavigationState { scene.navigationState }
    var transitVehicles: [TransitVehicle] { scene.transit.vehicles }
    var transitStops: [TransitStop] { scene.transit.stops }
    var selectedTransitStopID: String? { scene.transit.selectedStopID }
    var selectedTransitRouteID: String? { scene.transit.selectedRouteID }
    var selectedTransitTripID: String? { scene.transit.selectedTripID }
    var selectedTransitTripStopIDs: Set<String> { scene.transit.selectedTripStopIDs }
    var activeTransitStopID: String? { scene.transit.activeStopID }
    var alightingTransitStopID: String? { scene.transit.alightingStopID }
    var transitLineCoordinates: [Coordinate] { scene.transit.lineCoordinates }
    var transitLineColor: UInt32? { scene.transit.lineColor }
    var settings: MapSettings {
        #if DEBUG
        var result = scene.settings
        if ProcessInfo.processInfo.environment["NAVIASTRA_MAP_AUDIT_CONTEXT"] == "driving" {
            result.context = .driving
        }
        return result
        #else
        return scene.settings
        #endif
    }
    var isSearchPresented: Bool { scene.isSearchPresented }
    var routePreviewExpanded: Bool { scene.routePreviewExpanded }
    var isBottomSheetDragging: Bool { scene.isBottomSheetDragging }
    var viewportPadding: CameraPadding { scene.viewportPadding }
    var onSearchSelect: (Destination) -> Void { scene.commands.onSearchSelect }
    var onPlaceSelect: ([SearchResult]) -> Void { scene.commands.onPlaceSelect }
    var onTransitStopSelect: (TransitStop) -> Void { scene.commands.onTransitStopSelect }
    var onTransitVehicleSelect: (TransitVehicle) -> Void { scene.commands.onTransitVehicleSelect }
    var onParkedCarSelect: () -> Void { scene.commands.onParkedCarSelect }
    var onRouteSelect: (UUID) -> Void { scene.commands.onRouteSelect }
    var onCyclingPathsStatus: (OSMCyclingPathsStatus) -> Void { scene.commands.onCyclingPathsStatus }
    var onRoadPOIStatus: (MapRoadPOIStatus) -> Void { scene.commands.onRoadPOIStatus }
    var onTransitViewportChange: (TransitMapViewport) -> Void { scene.commands.onTransitViewportChange }
    var onMapPan: () -> Void { scene.commands.onMapPan }
    var onLongPress: (Coordinate) -> Void { scene.commands.onLongPress }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // One layer graph keeps the camera and annotations intact during day/night transitions.
    private var styleURL: URL { MapResourceConfiguration.url }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MLNMapView {
        MapTileNetwork.prepare()
        let map = MLNMapView(frame: .zero, styleURL: styleURL)
        map.showsCompassView = false
        map.attributionButton.isHidden = false
        map.attributionButton.removeTarget(nil, action: nil, for: .allEvents)
        map.attributionButton.accessibilityLabel = "Źródła mapy i licencje"
        map.attributionButton.addAction(UIAction { [weak map] _ in
            if let map { MapSourceAttributionView.present(from: map) }
        }, for: .touchUpInside)
        map.logoView.isHidden = true
        map.automaticallyAdjustsContentInset = false
        map.preferredFramesPerSecond = MLNMapViewPreferredFramesPerSecond(rawValue: 1)
        map.prefetchesTiles = false
        map.delegate = context.coordinator
        map.setCenter(CLLocationCoordinate2D(latitude: 52.2297, longitude: 21.0122), zoomLevel: 10, animated: false)
#if DEBUG
        _ = applyRoadAuditCamera(to: map)
#endif
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tappedPOI(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pressed(_:)))
        tap.require(toFail: press)
        map.addGestureRecognizer(press)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.userGesture(_:)))
        pan.delegate = context.coordinator
        map.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.userGesture(_:)))
        let rotation = UIRotationGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.userGesture(_:)))
        pinch.delegate = context.coordinator
        rotation.delegate = context.coordinator
        map.addGestureRecognizer(pinch)
        map.addGestureRecognizer(rotation)
        context.coordinator.map = map
        context.coordinator.startPuckDisplayLink()
        context.coordinator.startBuildingLightingUpdates()
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        guard !isSearchPresented else { return }
        context.coordinator.update(map)
    }

    static func dismantleUIView(_ map: MLNMapView, coordinator: Coordinator) {
        map.delegate = nil
        map.setCamera(map.camera, withDuration: 0, animationTimingFunction: nil)
        map.prefetchesTiles = false
        coordinator.stopPuckDisplayLink()
        coordinator.stopBuildingLightingUpdates()
        coordinator.stopCyclingPathUpdates()
        coordinator.stopMapRoadPOIUpdates()
        coordinator.stopDetailedRoadUpdates()
        coordinator.stopMapDetailUpdates()
        coordinator.stopShopLogoUpdates()
        coordinator.stopDeferredAnnotationUpdates()
        NotificationCenter.default.removeObserver(coordinator,
            name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate, UIGestureRecognizerDelegate {
        private let mapLogger = Logger(subsystem: "NaviAstra", category: "MapLibre")
        private var lastRenderingLogAt = Date.distantPast
        private var standardTileLodPitchThreshold: Double?
        var parent: MapLibreView
        weak var map: MLNMapView?
        private var trafficLines: [StyledLine] = []
        private var accuracyHaloLine: StyledLine?
        private var accuracyHaloCenter: Coordinate?
        private var accuracyHaloRadius: Double?
        private var destinationPin: MLNPointAnnotation?
        private var parkedCarPin: MLNPointAnnotation?
        private var shownParkedCarID: UUID?
        private var routeOriginPin: MLNPointAnnotation?
        private var vehiclePin: MLNPointAnnotation?
        private let puckEngine = NavigationPuckEngine()
        private var puckDisplayLink: CADisplayLink?
        private var puckDisplayLinkTarget: PuckDisplayLinkTarget?
        private weak var vehicleAnnotationView: MLNAnnotationView?
        private var destinationMarkerIsArrived: Bool?
        private var transitVehiclePins: [String: MLNPointAnnotation] = [:]
        private let weatherRenderer = WeatherMapRenderer()
        private let routeLayerRenderer = RouteLayerRenderer()
        private let detailedRoadRenderer = DetailedRoadRenderer()
        private let tilePrefetcher = MapTilePrefetcher()
        private let transitStopRenderer = TransitStopLayerRenderer()
        private var transitLine: MLNPolyline?
        private let cyclingPathLayer = MapCyclingPathLayer()
        private var cyclingPathQueryID: String?
        private var cyclingPathTask: Task<Void, Never>?
        private var cyclingPathStatus: OSMCyclingPathsStatus = .disabled
        private var mapRoadPOIs: [MapRoadPOI] = []
        private var mapRoadPOIRetryAfter: Date?
        private var mapRoadPOIQueryID: String?
        private var mapRoadPOITask: Task<Void, Never>?
        private var mapRoadPOIStatus: MapRoadPOIStatus = .disabled
        private var shownTransitRouteID: String?
        private var shownTransitLineCoordinates: [Coordinate] = []
        private var closurePin: MLNPointAnnotation?
        private var searchPins: [MLNPointAnnotation] = []
        private var searchIDs: [UUID] = []
        private var shownPlaceResults: [SearchResult] = []
        private var trafficEventPins: [MLNPointAnnotation] = []
        private var shownTrafficEventGroupIDs: [String] = []
        private var shownTrafficEventGroups: [[TrafficMapEvent]] = []
        private var shownIncidents: [TrafficIncident] = []
        private var shownRoadAlerts: [RoadSafetyAlert] = []
        private var trafficCoordinates: [Coordinate]?
        private var trafficColorHex: UInt32?
        private var trafficRasterTemplate: String?
        private var trafficRasterVisible: Bool?
        private var lastStatus: NavigationStatus?
        private var lastColorScheme: ColorScheme?
        private let shopLogoLoader = ShopPOILogoLoader()
        private var lastShopTileQuery = Date.distantPast
        private var lastShopTileEnabled: Bool?
        private var shopTileRefreshTask: Task<Void, Never>?
        private var tileShopIdentities: [String: PlaceIdentity] = [:]
        private var lastShopLogosEnabled: Bool?
        private var lastPOIMarkerDark: Bool?
        private var lastStyleURL: URL?
        private var styleIsReady = false
        private var lastViewportPadding: CameraPadding?
        private var lastMapSize: CGSize = .zero
        private var lastIntent: CameraIntent?
        private var lastCameraState: NavigationCameraState?
        private var lastCameraMode: MapDimension?
        private var lastCameraCommandID: Int?
        private var lastCameraRouteID: UUID?
        private var lastOverviewRouteID: UUID?
        private var lastRoutePreviewExpanded: Bool?
        private let navigationStyle = NaviAstraMapStyle()
        private var buildingLightingTimer: Timer?
        private var buildingFacadesNeedsUpdate = true
        private var buildingFacadesKey = ""
        private var lastBuildingFacadesUpdate = Date.distantPast
        private var buildingFacadesRefreshWorkItem: DispatchWorkItem?
        private let streetLabels = NavigationStreetLabels()
        private let currentStreetLabel = CurrentStreetLabel()
        private weak var vehicleMarker: NavigationMarkerNativeView?
        private var cameraAnimationInFlight = false
        private var cameraAnimationIsTransition = false
        private var cameraUpdatePending = false
        private var cameraAnimationGeneration = 0
        private var navigationStartDeadline: CFTimeInterval?
        private var isApplyingCameraIntent = false
        private var defersStartupDetails = false
        private var startupDetailDeferralGeneration = 0
        private struct FollowCameraTransition {
            let start: CameraIntent
            let target: CameraIntent
            let rawTarget: CameraIntent
            let startedAt: CFTimeInterval
            let duration: TimeInterval
            let routeID: UUID?
            let smoothPadding: Bool
        }
        private var followCameraTransition: FollowCameraTransition?
        private var followCameraSmoother = NavigationCameraRenderSmoother()
        private var followViewportTransition = NavigationCameraViewportTransition()
        private var followCameraHandoff = NavigationCameraFollowHandoff()
        private var lastPuckRenderAt: CFTimeInterval?
        /// Pierwszy kadr po powrocie z tła pokazuje od razu obecny widok, bez dojazdu ze starego.
        private var resumesFollowCamera = false
        private var lastRenderedFollowIntent: CameraIntent?
        private var lastFollowIdleRefresh: CFTimeInterval = 0
        private var lastFollowDetailRefresh: CFTimeInterval = 0
        private var lastFollowRegionRefresh: CFTimeInterval = 0
        private var trafficAnnotationUpdateWorkItem: DispatchWorkItem?
        private var transitAnnotationUpdateWorkItem: DispatchWorkItem?
        private var searchMapCenterWorkItem: DispatchWorkItem?
        private var motion: MapMotionTracker { navigationStyle.motion }
        private var settledWorkItem: DispatchWorkItem?
        private var settledSteps: Set<SettledStep> = []
        private var settledRequestedAt: CFTimeInterval = 0
        private var travelledAtFacades = 0.0
        private var travelledAtMarkers = 0.0
        private var lastMovingDataRefresh: CFTimeInterval = 0
        /// Miejsca pinezek zdjętych w tej samej aktualizacji. Nowa pinezka w takim miejscu tylko zmienia treść.
        private var replacedMarkerCoordinates: [CLLocationCoordinate2D] = []

        /// Prace po ruchu mapy, w kolejności widocznego efektu.
        private enum SettledStep: Int { case details, markers, stops, data }

        init(_ parent: MapLibreView) {
            self.parent = parent
            lastStyleURL = parent.styleURL
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(voiceOverStatusChanged),
                name: UIAccessibility.voiceOverStatusDidChangeNotification, object: nil)
        }

        @objc private func voiceOverStatusChanged() {
            guard let map else { return }
            updateTransitStopPins(on: map)
        }

        func startBuildingLightingUpdates() {
            guard buildingLightingTimer == nil else { return }
            let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let map = self.map,
                          self.parent.scene.energyPolicy.mapRenderingEnabled,
                          (self.parent.settings.overlays.buildings3D || self.parent.settings.overlays.poi),
                          self.parent.settings.cameraMode == .threeD else { return }
                    self.updatePOIDensity(on: map)
                }
            }
            timer.tolerance = 15
            buildingLightingTimer = timer
        }

        func stopBuildingLightingUpdates() {
            buildingLightingTimer?.invalidate()
            buildingLightingTimer = nil
            buildingFacadesRefreshWorkItem?.cancel()
            buildingFacadesRefreshWorkItem = nil
        }

        private func scheduleBuildingFacadesRefresh(on map: MLNMapView) {
            buildingFacadesNeedsUpdate = true
            guard !defersStartupDetails, parent.scene.energyPolicy.mapRenderingEnabled else { return }
            buildingFacadesRefreshWorkItem?.cancel()
            let delay = max(motion.isMoving ? MapMotion.settleDelay : 0,
                            facadesInterval - Date().timeIntervalSince(lastBuildingFacadesUpdate))
            let work = DispatchWorkItem { [weak self, weak map] in
                guard let self, let map, self.parent.scene.energyPolicy.mapRenderingEnabled else { return }
                self.buildingFacadesRefreshWorkItem = nil
                self.refreshBuildingFacadesIfNeeded(on: map)
            }
            buildingFacadesRefreshWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }

        private var facadesInterval: TimeInterval { followCameraTransition == nil ? 0.6 : 1 }

        private func refreshBuildingFacadesIfNeeded(on map: MLNMapView) {
            guard !defersStartupDetails, buildingFacadesNeedsUpdate, map.style != nil,
                  parent.scene.energyPolicy.mapRenderingEnabled else { return }
            guard motion.allows(.facades) else {
                if buildingFacadesRefreshWorkItem?.isCancelled != false { scheduleBuildingFacadesRefresh(on: map) }
                return
            }
            buildingFacadesRefreshWorkItem?.cancel()
            buildingFacadesRefreshWorkItem = nil
            buildingFacadesNeedsUpdate = false
            lastBuildingFacadesUpdate = Date()
            travelledAtFacades = motion.travelled
            motion.measure(.facades) {
                navigationStyle.updateBuildingFacades(on: map, settings: parent.settings, dark: usesDarkMapAppearance)
            }
        }

        func startPuckDisplayLink() {
            guard puckDisplayLink == nil else { return }
            let target = PuckDisplayLinkTarget()
            target.coordinator = self
            let displayLink = CADisplayLink(target: target, selector: #selector(PuckDisplayLinkTarget.render(_:)))
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 60)
            displayLink.isPaused = true
            displayLink.add(to: .main, forMode: .common)
            puckDisplayLinkTarget = target
            puckDisplayLink = displayLink
        }

        func stopPuckDisplayLink() {
            defersStartupDetails = false
            navigationStartDeadline = nil
            puckDisplayLink?.invalidate()
            puckDisplayLink = nil
            puckDisplayLinkTarget?.coordinator = nil
            puckDisplayLinkTarget = nil
            followCameraTransition = nil
            followViewportTransition.reset()
            followCameraHandoff.cancel()
            lastRenderedFollowIntent = nil
            cameraAnimationGeneration &+= 1
            cameraAnimationInFlight = false
            cameraAnimationIsTransition = false
            cameraUpdatePending = false
        }

        func renderPuckFrame(_ link: CADisplayLink) {
            renderPuckFrame()
        }

        private func renderPuckFrame() {
            guard let map, let frame = puckEngine.frame() else { return }
            let renderedAt = CACurrentMediaTime()
            if let lastPuckRenderAt, renderedAt - lastPuckRenderAt > NavigationPuckEngine.hiddenInterval,
               followCameraTransition != nil {
                resumesFollowCamera = true
            }
            lastPuckRenderAt = renderedAt
            if vehiclePin == nil {
                let pin = MLNPointAnnotation()
                pin.title = "Twoja pozycja"
                vehiclePin = pin
                map.addAnnotation(pin)
            }
            vehiclePin?.coordinate = frame.coordinate.cl
            renderFollowCamera(with: frame, on: map)
            updatePositionMarker(bearing: frame.bearing)
        }

        /// Position shares the puck's display clock. Perspective only changes
        /// when a new policy intent arrives, without a second native animation.
        private func renderFollowCamera(with frame: NavigationPuckFrame, on map: MLNMapView) {
            guard parent.scene.energyPolicy.mapRenderingEnabled, !parent.isSearchPresented,
                  parent.state.status == .navigating || parent.state.status == .rerouting,
                  parent.state.cameraState.usesNavigationPerspective,
                  parent.state.cameraCommandID == lastCameraCommandID,
                  parent.state.cameraIntent?.followCoordinate != nil,
                  parent.state.cameraIntent?.bounds.isEmpty == true,
                  let transition = followCameraTransition,
                  transition.routeID == parent.state.route?.id,
                  !cameraAnimationInFlight, map.style != nil else { return }
            let timestamp = CACurrentMediaTime()
            let elapsed = max(0, timestamp - transition.startedAt)
            let fraction = transition.duration > 0 ? min(1, elapsed / transition.duration) : 1
            func interpolate(_ start: Double, _ end: Double) -> Double {
                start + (end - start) * fraction
            }
            var rendered = transition.target
            var renderedViewport = parent.viewportPadding
            if resumesFollowCamera {
                followCameraSmoother.reset()
                followViewportTransition.reset()
                followCameraHandoff.cancel()
            }
            if usesCameraSpring {
                renderedViewport = followViewportTransition.step(parent.viewportPadding, timestamp: timestamp,
                    isTrackingFinger: parent.scene.isBottomSheetTrackingFinger, reduceMotion: parent.reduceMotion)
                var context = transition.rawTarget
                context.followCoordinate = frame.coordinate
                rendered = context.fittingViewport(renderedViewport,
                    width: Double(map.bounds.width), height: Double(map.bounds.height))
                // Podczas obrotu geometria musi mieścić się także przy aktualnym
                // kierunku i pochyleniu, zanim sprężyna osiągnie kadr docelowy.
                if !resumesFollowCamera { context.bearing = map.camera.heading }
                context.pitch = followCameraSmoother.current?.pitch ?? context.pitch
                let currentHeadingFit = context.fittingViewport(renderedViewport,
                    width: Double(map.bounds.width), height: Double(map.bounds.height))
                // Obrót zaraz zwolni miejsce, więc mapa nie oddala się na zapas.
                rendered.zoom = min(rendered.zoom, currentHeadingFit.zoom + 0.3)
                // Keep velocity between GPS fixes, including after the old
                // 0.85 s tween would have stopped. Limits apply after framing.
                rendered = followCameraSmoother.step(rendered, timestamp: timestamp,
                    smoothPadding: transition.smoothPadding && !followViewportTransition.isAnimating &&
                        !parent.scene.isBottomSheetTrackingFinger)
            } else {
                followCameraSmoother.reset()
                followViewportTransition.reset()
                rendered.zoom = interpolate(transition.start.zoom, transition.target.zoom)
                rendered.pitch = interpolate(transition.start.pitch, transition.target.pitch)
                var bearingDelta = (transition.target.bearing - transition.start.bearing)
                    .truncatingRemainder(dividingBy: 360)
                if bearingDelta > 180 { bearingDelta -= 360 }
                if bearingDelta < -180 { bearingDelta += 360 }
                rendered.bearing = (transition.start.bearing + bearingDelta * fraction + 360)
                    .truncatingRemainder(dividingBy: 360)
                rendered.padding = CameraPadding(
                    top: interpolate(transition.start.padding.top, transition.target.padding.top),
                    left: interpolate(transition.start.padding.left, transition.target.padding.left),
                    bottom: interpolate(transition.start.padding.bottom, transition.target.padding.bottom),
                    right: interpolate(transition.start.padding.right, transition.target.padding.right))
            }
            if usesCameraSpring {
                rendered.target = followCameraHandoff.coordinate(following: frame.coordinate,
                                                                 timestamp: timestamp)
            } else {
                followCameraHandoff.cancel()
                rendered.target = frame.coordinate
            }
            rendered.followCoordinate = frame.coordinate
            rendered.animationDuration = 0
            guard rendered != lastRenderedFollowIntent else { return }
            // Store before calling MapLibre, whose delegate callbacks can be synchronous.
            lastRenderedFollowIntent = rendered
            MapLibreCameraAnimator.apply(rendered, state: parent.state.cameraState, to: map,
                                         continuousFollow: true)
#if DEBUG
            NavigationCameraVisualAudit.shared.sample(
                map: map, frame: frame, rendered: rendered, requested: parent.state.cameraIntent,
                viewport: renderedViewport, location: parent.state.location,
                transitionProgress: fraction)
#endif
        }

        private var usesCameraSpring: Bool {
#if DEBUG
            if Self.usesLegacyCameraReplayTween { return false }
#endif
            return true
        }

#if DEBUG
        private static let usesLegacyCameraReplayTween: Bool = {
            let environment = ProcessInfo.processInfo.environment
            return ["turns", "roundabout"].contains(environment["NAVIASTRA_CAMERA_REPLAY"] ?? "") &&
                environment["NAVIASTRA_CAMERA_REPLAY_LEGACY_TWEEN"] == "1"
        }()
#endif

        private func updatePositionMarker(bearing: Double?) {
            guard let map, let marker = vehicleMarker else { return }
            let presentation = NavigationMarkerPresentation.resolve(
                state: parent.state, settings: parent.settings, bearing: bearing,
                cameraHeading: map.camera.heading, pitch: map.camera.pitch, zoom: map.zoomLevel,
                night: usesDarkMapAppearance,
                increasedContrast: UIAccessibility.isDarkerSystemColorsEnabled)
            marker.update(presentation)
            if vehicleAnnotationView?.frame.size != marker.frame.size {
                vehicleAnnotationView?.frame.size = marker.frame.size
            }
            vehicleAnnotationView?.centerOffset = .zero
            vehicleAnnotationView?.isAccessibilityElement = true
            if let view = vehicleAnnotationView {
                currentStreetLabel.update(in: view, markerSize: marker.frame.size, on: map, state: parent.state,
                                          padding: parent.viewportPadding, dark: usesDarkMapAppearance)
            }
            vehicleAnnotationView?.accessibilityLabel = presentation.accessibilityLabel
                + (currentStreetLabel.visibleName.map { " · Bieżąca ulica: \($0)" } ?? "")
        }

        private func updatePuck(on map: MLNMapView) {
            let isNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            let activeRoute = isNavigating ? parent.state.route : nil
            let matchedRoute: NavigationRouteMatch? = parent.state.routeMatch.flatMap { match -> NavigationRouteMatch? in
                guard let activeRoute,
                      match.routeID == activeRoute.id,
                      match.locationTimestamp == parent.state.location?.timestamp else { return nil }
                return match
            }
            puckEngine.update(location: parent.state.location, route: activeRoute,
                              isNavigating: isNavigating, matchedRoute: matchedRoute,
                              signalLoss: parent.state.signalLossPrediction)
            puckDisplayLink?.isPaused = !parent.scene.energyPolicy.mapRenderingEnabled ||
                !isNavigating || parent.state.location == nil
            renderPuckFrame()
        }

        @objc func pressed(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let map else { return }
            let point = recognizer.location(in: map)
            let coordinate = map.convert(point, toCoordinateFrom: map)
            parent.onLongPress(Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }

        @objc func tappedPOI(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let map else { return }
            let point = recognizer.location(in: map)
            guard !routeLayerRenderer.containsETAMarker(at: point, on: map) else { return }
            if let parkedCarPin, let marker = map.view(for: parkedCarPin),
               marker.bounds.contains(marker.convert(point, from: map)) { return }
            let tappedCoordinate = map.convert(point, toCoordinateFrom: map)
            let tappedLocation = CLLocation(latitude: tappedCoordinate.latitude, longitude: tappedCoordinate.longitude)
            let appAnnotations = searchPins + trafficEventPins + Array(transitVehiclePins.values)
                + transitStopRenderer.annotations + [destinationPin, vehiclePin, closurePin].compactMap { $0 }
            guard !appAnnotations.contains(where: { annotation in
                let location = CLLocation(latitude: annotation.coordinate.latitude, longitude: annotation.coordinate.longitude)
                return location.distance(from: tappedLocation) < 25
            }) else { return }
            if transitStopRenderer.handleTap(at: point, on: map, onExpandCluster: {
                parent.onMapPan()
                parent.state.cameraState = .freeLook
                parent.state.cameraIntent = nil
            }, onSelect: parent.onTransitStopSelect) { return }
            if let routeID = routeLayerRenderer.routeID(near: point, on: map) {
                parent.onRouteSelect(routeID)
                return
            }
            guard let style = map.style else { return }
            guard style.layer(withIdentifier: MapPOIVisualRenderer.pointsID) != nil else { return }
            let layerIDs: Set = [MapPOIVisualRenderer.pointsID]
            let touchRect = CGRect(origin: point, size: .zero).insetBy(dx: -22, dy: -22)
            var candidates: [String: (result: SearchResult, distance: CLLocationDistance)] = [:]
            for feature in map.visibleFeatures(in: touchRect, styleLayerIdentifiers: layerIDs).compactMap({ $0 as? MLNPointFeature }) {
                let attributes = feature.attributes
                let rawCategory = (attributes["_selectionCategory"] as? String)
                    ?? (attributes["subclass"] as? String) ?? (attributes["class"] as? String)
                guard let rawCategory, !rawCategory.isEmpty else { continue }
                let isShop = PlacePOIMapMarkerKind(category: rawCategory) == .shopping
                    || PlacePOIMapMarkerKind(category: attributes["class"] as? String) == .shopping
                let category = isShop && !rawCategory.hasPrefix("shop=") ? "shop=\(rawCategory)" : rawCategory
                let markerKind = PlacePOIMapMarkerKind(category: category)
                let name = [attributes["name:pl"] as? String, attributes["name"] as? String,
                            feature.title, attributes["brand"] as? String, attributes["operator"] as? String,
                            attributes["_fallbackName"] as? String, markerKind?.accessibilityName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty }
                guard let name else { continue }
                let coordinate = Coordinate(latitude: feature.coordinate.latitude, longitude: feature.coordinate.longitude)
                let tileOSMID: String?
                let isPlanet = attributes["_planet"] as? Bool == true
                if isPlanet {
                    // Planet feature IDs have no documented OpenMapTiles OSM encoding.
                    tileOSMID = nil
                } else if let value = attributes["osm_id"] as? NSNumber, value.int64Value != 0 {
                    tileOSMID = String(value.int64Value)
                } else if let value = attributes["osm_id"] as? String, Int64(value).map({ $0 != 0 }) == true {
                    tileOSMID = value
                } else if let identifier = feature.identifier as? NSNumber, identifier.int64Value > 0,
                          [0, 1, 4].contains(identifier.int64Value % 10) {
                    tileOSMID = String(identifier.int64Value / 10)
                } else {
                    tileOSMID = nil
                }
                var result = SearchResult(destination: Destination(name: name, coordinate: coordinate),
                                          street: nil, houseNumber: nil, city: nil, countryCode: nil,
                                          isPOI: true,
                                          osmID: tileOSMID,
                                          placeProvider: isPlanet ? .openStreetMap : .openFreeMap,
                                          category: category,
                                          brand: attributes["brand"] as? String)
                let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                let distance = location.distance(from: tappedLocation)
                result.selectionDistanceFromTap = distance
                let key = result.placeIdentity.cacheKey
                if candidates[key] == nil || distance < candidates[key]!.distance {
                    candidates[key] = (result, distance)
                }
            }
            let places = candidates.values.sorted { $0.distance < $1.distance }
                .prefix(5)
                .map { $0.result }
            if !places.isEmpty { parent.onPlaceSelect(places) }
        }

        @objc func userGesture(_ gesture: UIGestureRecognizer) {
            if gesture.state == .began {
                let resumesDetails = defersStartupDetails
                defersStartupDetails = false
                navigationStartDeadline = nil
                cameraAnimationGeneration &+= 1
                cameraAnimationInFlight = false
                cameraAnimationIsTransition = false
                cameraUpdatePending = false
                followCameraTransition = nil
                followViewportTransition.reset()
                followCameraHandoff.cancel()
                lastRenderedFollowIntent = nil
                if gesture is UIPanGestureRecognizer { parent.onMapPan() }
                // Ponowne wpisanie tej samej wartości też przebudowuje ekran, a gest zaczyna się właśnie teraz.
                if parent.state.cameraState != .freeLook { parent.state.cameraState = .freeLook }
                if parent.state.cameraIntent != nil { parent.state.cameraIntent = nil }
                motion.began()
                if resumesDetails {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let map = self.map else { return }
                        self.update(map)
                    }
                }
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let button = map?.attributionButton, let touchedView = touch.view else { return true }
            return touchedView !== button && !touchedView.isDescendant(of: button)
        }

        func mapViewDidBecomeIdle(_ mapView: MLNMapView) {
            if defersStartupDetails {
                applyCameraIntent(to: mapView)
                return
            }
            // A zero-duration display frame may also emit "idle". Tile/POI
            // discovery is not frame work and must not be retriggered at 60 Hz.
            if followCameraTransition != nil, parent.state.cameraState.usesNavigationPerspective {
                let now = CACurrentMediaTime()
                guard now - lastFollowIdleRefresh >= 1 else { return }
                lastFollowIdleRefresh = now
            }
            if buildingFacadesNeedsUpdate { scheduleBuildingFacadesRefresh(on: mapView) }
            scheduleSettledUpdate(on: mapView, [.details, .data])
            applyCameraIntent(to: mapView)
        }

        private func updateStreetLabels(on map: MLNMapView) {
            streetLabels.update(on: map, state: parent.state, padding: parent.viewportPadding,
                                currentStreet: currentStreetLabel.visibleName,
                                currentStreetFrame: currentStreetLabel.frame(in: map),
                                routeLabelFrames: routeLayerRenderer.drivingLabelFrames(on: map),
                                dark: usesDarkMapAppearance,
                                enabled: parent.scene.energyPolicy.mapRenderingEnabled
                                    && parent.state.transportMode == .car
                                    && (parent.state.status == .navigating || parent.state.status == .rerouting))
        }

        func mapViewDidFinishRenderingFrame(_ mapView: MLNMapView, fullyRendered: Bool) {
            guard !defersStartupDetails else { return }
            updateStreetLabels(on: mapView)
            // An unrelated pending tile/image must not block already available buildings.
            guard buildingFacadesNeedsUpdate,
                  parent.scene.energyPolicy.mapRenderingEnabled,
                  Date().timeIntervalSince(lastBuildingFacadesUpdate) >= facadesInterval,
                  motion.allows(.facades) else { return }
            refreshBuildingFacadesIfNeeded(on: mapView)
        }

        func mapViewRegionIsChanging(_ mapView: MLNMapView) {
            if defersStartupDetails {
                updatePositionMarker(bearing: puckEngine.frame()?.bearing)
                return
            }
            let following = followCameraTransition != nil && parent.state.cameraState.usesNavigationPerspective
            // Strzałka reaguje w każdej klatce gestu; podczas podążania prowadzi ją zegar znacznika.
            if !following { updatePositionMarker(bearing: puckEngine.frame()?.bearing) }
            let now = CACurrentMediaTime()
            guard now - lastFollowDetailRefresh >= 0.1 else { return }
            lastFollowDetailRefresh = now
            if !following { refreshWhileMoving(mapView, now: now) }
            routeLayerRenderer.placeDrivingLabels(on: mapView, state: parent.state, padding: parent.viewportPadding)
            navigationStyle.updateBuildingFacadeVisibility(on: mapView, settings: parent.settings,
                dark: usesDarkMapAppearance, renderingEnabled: parent.scene.energyPolicy.mapRenderingEnabled)
            updatePOIZoomDensity(on: mapView)
            navigationStyle.refreshPOIs(on: mapView, settings: parent.settings, dark: usesDarkMapAppearance,
                selected: parent.scene.selectedPlace)
            navigationStyle.refreshCrosswalks(on: mapView, settings: parent.settings,
                renderingEnabled: parent.scene.energyPolicy.mapRenderingEnabled)
            if following { updatePositionMarker(bearing: puckEngine.frame()?.bearing) }
        }

        /// Długie przesunięcie jednym palcem kończy się dopiero po chwili. Nowy fragment mapy
        /// dostaje elewacje, pinezki i dane już w drodze, o ile zostaje na to czas między klatkami.
        private func refreshWhileMoving(_ map: MLNMapView, now: CFTimeInterval) {
            motion.moved(on: map)
            guard motion.pace == .slow else { return }
            // Połowa zapasu za krawędzią ekranu.
            if motion.travelled - travelledAtFacades >= 50 { buildingFacadesNeedsUpdate = true }
            if motion.travelled - travelledAtMarkers >= 70, motion.allows(.markers) {
                scheduleTrafficAnnotationUpdate(on: map)
            }
            guard now - lastMovingDataRefresh >= 0.5 else { return }
            lastMovingDataRefresh = now
            updateCyclingPaths(on: map)
            updateMapRoadPOIs(on: map)
            scheduleTransitAnnotationUpdate(on: map)
        }

        /// Wcześniej cały ciąg prac po ruchu wykonywał się w jednym bloku, akurat gdy mapa hamowała.
        /// Teraz każdy krok ma własną klatkę, a rozpędzona mapa odkłada je najwyżej o sekundę.
        private func scheduleSettledUpdate(on map: MLNMapView, _ steps: Set<SettledStep>) {
            if settledSteps.isEmpty { settledRequestedAt = CACurrentMediaTime() }
            settledSteps.formUnion(steps)
            guard settledWorkItem == nil else { return }
            enqueueSettledStep(on: map, after: 1.0 / 60)
        }

        private func enqueueSettledStep(on map: MLNMapView, after delay: TimeInterval) {
            let work = DispatchWorkItem { [weak self, weak map] in
                guard let self, let map else { return }
                self.settledWorkItem = nil
                self.runSettledStep(on: map)
            }
            settledWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }

        private func runSettledStep(on map: MLNMapView) {
            // Kroki zostają na liście i wykonają się przy następnej zmianie widoku.
            guard !defersStartupDetails, parent.scene.energyPolicy.mapRenderingEnabled else { return }
            if motion.isMoving, CACurrentMediaTime() - settledRequestedAt < 1 {
                enqueueSettledStep(on: map, after: 0.1)
                return
            }
            guard let step = settledSteps.min(by: { $0.rawValue < $1.rawValue }) else { return }
            settledSteps.remove(step)
            switch step {
            case .details:
                updatePOIDensity(on: map)
            case .markers:
                updateIncidentPins(on: map)
                scheduleTrafficAnnotationUpdate(on: map)
            case .stops:
                let visible = map.visibleCoordinateBounds
                parent.onTransitViewportChange(TransitMapViewport(
                    south: visible.sw.latitude, west: visible.sw.longitude,
                    north: visible.ne.latitude, east: visible.ne.longitude, zoom: Double(map.zoomLevel)))
                scheduleTransitAnnotationUpdate(on: map)
            case .data:
                updateCyclingPaths(on: map)
                updateMapRoadPOIs(on: map)
            }
            if !settledSteps.isEmpty { enqueueSettledStep(on: map, after: 1.0 / 60) }
        }

        func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
            // Error descriptions can contain resource URLs; keep them private in system logs.
            mapLogger.error("Map loading failed: \(error.localizedDescription, privacy: .private)")
        }

        nonisolated func mapView(_ mapView: MLNMapView, tileDidTriggerAction operation: MLNTileOperation,
                                x: Int, y: Int, z: Int, wrap: Int, overscaledZ: Int, sourceID: String) {
            let satellite = sourceID.hasPrefix(SatelliteTileRecovery.sourcePrefix)
            guard operation == .endParse || (satellite && operation == .error) else { return }
            let mapID = ObjectIdentifier(mapView)
            // MapLibre delivers tile events from worker threads. Keep every
            // mutation of style sources and layers on the main actor.
            Task { @MainActor [weak self] in
                guard let self, let currentMap = self.map, ObjectIdentifier(currentMap) == mapID else { return }
                guard satellite else {
                    if MapTilerEnvironmentStyle.suppliesDetails(sourceID) {
                        MapDetailPolicy.contentChanged()
                        self.tilePrefetcher.didLoad(source: sourceID, z: z, x: x, y: y)
                    }
                    return
                }
                self.navigationStyle.satelliteTileOperation(operation, sourceID: sourceID,
                    tile: SatelliteTileAddress(x: x, y: y, z: z))
            }
        }

        func mapView(_ mapView: MLNMapView, didFailToLoadImage imageName: String) -> UIImage? {
            detailedRoadRenderer.image(for: imageName) ?? MapPOIVisualRenderer.image(for: imageName)
        }

        func mapViewRendererDidError(_ mapView: MLNMapView) {
            mapLogger.error("Map renderer reported an error")
        }

        func mapViewDidFinishRenderingFrame(_ mapView: MLNMapView, fullyRendered: Bool,
                                           renderingStats: MLNRenderingStats) {
            mapViewDidFinishRenderingFrame(mapView, fullyRendered: fullyRendered)
            // Avoid doing work on every frame or logging user coordinates.
            #if DEBUG
            if let projection = mapView.style?.layer(withIdentifier: MapFurnitureProjectionLayer.layerID) as? MapFurnitureProjectionLayer,
               let report = projection.diagnostics.frame(renderingStats) { mapLogger.debug("\(report, privacy: .public)") }
            guard Date().timeIntervalSince(lastRenderingLogAt) >= 10 else { return }
            lastRenderingLogAt = Date()
            mapLogger.debug("Frame: draw calls=\(renderingStats.numDrawCalls), textures=\(renderingStats.numActiveTextures), texture bytes=\(renderingStats.memTextures), buffer bytes=\(renderingStats.memBuffers)")
            #endif
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            mapLogger.info("Map style loaded: \(style.layers.count) layers, \(style.sources.count) sources")
            navigationStyle.reset()
            styleIsReady = true
            navigationStyle.updateSatelliteRecovery(on: mapView, enabled: parent.settings.baseMap == .satellite,
                renderingEnabled: parent.scene.energyPolicy.mapRenderingEnabled)
            detailedRoadRenderer.didLoadStyle(on: mapView)
            buildingFacadesNeedsUpdate = true
            buildingFacadesKey = ""
            streetLabels.reset()
            cyclingPathLayer.reset()
            cyclingPathQueryID = nil
            updatePOIDensity(on: mapView)
            updateCyclingPaths(on: mapView)
            updateMapRoadPOIs(on: mapView)
            trafficRasterTemplate = nil
            trafficRasterVisible = nil
            updateTrafficRasterLayer(on: mapView)
            weatherRenderer.update(map: mapView, configuration: parent.scene.weather, samples: parent.scene.weatherSamples)
            routeLayerRenderer.didLoadStyle(on: mapView,
                                            context: RouteLayerRenderContext(state: parent.state, settings: parent.settings,
                                                                            colorScheme: mapColorScheme, previousStatus: lastStatus))
        }

        func update(_ map: MLNMapView) {
            if parent.state.cameraState == .startingNavigation,
               let intent = parent.state.cameraIntent,
               intent.bounds.isEmpty, intent.followCoordinate != nil,
               map.style != nil, map.bounds.width > 0, map.bounds.height > 0,
               lastCameraState?.usesNavigationPerspective != true ||
                lastCameraCommandID != parent.state.cameraCommandID || lastCameraRouteID != parent.state.route?.id {
                deferDetailsForNavigationStart()
            }
            let energyPolicy = parent.scene.energyPolicy
            let preferredFramesPerSecond = energyPolicy.mapFramesPerSecond > 0
                ? energyPolicy.mapFramesPerSecond : 1
            map.preferredFramesPerSecond = MLNMapViewPreferredFramesPerSecond(
                rawValue: preferredFramesPerSecond)
            let satellite = parent.settings.baseMap == .satellite
            navigationStyle.updateSatelliteRecovery(on: map, enabled: satellite,
                renderingEnabled: energyPolicy.mapRenderingEnabled)
            // MapLibre prefetch downloads coarser zoom levels, not imagery ahead
            // of the vehicle. Let visible, detailed satellite tiles use the bandwidth.
            map.prefetchesTiles = energyPolicy.enablesMapPrefetch && !satellite
            if standardTileLodPitchThreshold == nil {
                standardTileLodPitchThreshold = map.tileLodPitchThreshold
            }
            // The navigation camera is tilted. Do not replace satellite tiles
            // farther ahead with lower zoom levels; restore the normal LOD policy
            // when returning to a vector map. The driving pitch settles exactly at the
            // standard 60° threshold; rounding there made distant vector tiles switch
            // between two zoom levels, so the vector limit sits slightly above it.
            let lodPitchThreshold = satellite ? Double.pi / 2
                : max(standardTileLodPitchThreshold!, 66 * .pi / 180)
            if map.tileLodPitchThreshold != lodPitchThreshold {
                map.tileLodPitchThreshold = lodPitchThreshold
            }
            map.isUserInteractionEnabled = energyPolicy.mapRenderingEnabled
            let displayLinkRate = Float(max(1, energyPolicy.mapFramesPerSecond))
            puckDisplayLink?.preferredFrameRateRange = CAFrameRateRange(
                minimum: displayLinkRate, maximum: displayLinkRate, preferred: displayLinkRate)
            puckDisplayLink?.isPaused = !energyPolicy.mapRenderingEnabled
            if defersStartupDetails, energyPolicy.mapRenderingEnabled {
                updatePuck(on: map)
                applyCameraIntent(to: map)
                if defersStartupDetails { return }
            }
            updateStreetLabels(on: map)
            navigationStyle.updateBuildingFacadeVisibility(on: map, settings: parent.settings,
                dark: usesDarkMapAppearance, renderingEnabled: energyPolicy.mapRenderingEnabled)
            guard energyPolicy.mapRenderingEnabled else {
                detailedRoadRenderer.update(on: map, dark: usesDarkMapAppearance, enabled: false)
                tilePrefetcher.stop()
                navigationStyle.suspendDetails()
                return
            }

            let results = parent.scene.placeMarkers
            shownPlaceResults = results
            if searchIDs != results.map(\.id) {
                map.removeAnnotations(searchPins)
                searchIDs = results.map(\.id)
                searchPins = results.enumerated().map { index, result in
                    let pin = MLNPointAnnotation()
                    pin.coordinate = result.destination.coordinate.cl
                    pin.title = "\(index + 1). \(result.destination.name)"
                    pin.subtitle = result.destination.address
                    return pin
                }
                map.addAnnotations(searchPins)
            }

            if let car = parent.scene.parkedCar {
                let timestamp = car.mapLabel()
                if parkedCarPin == nil || shownParkedCarID != car.id || parkedCarPin?.subtitle != timestamp {
                    if let parkedCarPin { map.removeAnnotation(parkedCarPin) }
                    let pin = MLNPointAnnotation()
                    pin.coordinate = car.coordinate.cl
                    pin.title = "Zaparkowany samochód"
                    pin.subtitle = timestamp
                    parkedCarPin = pin
                    shownParkedCarID = car.id
                    map.addAnnotation(pin)
                }
                parkedCarPin?.coordinate = car.coordinate.cl
            } else if let pin = parkedCarPin {
                map.removeAnnotation(pin)
                parkedCarPin = nil
                shownParkedCarID = nil
            }

            let requestedStyleURL = parent.styleURL
            if lastStyleURL != requestedStyleURL {
                styleIsReady = false
                lastStyleURL = requestedStyleURL
                navigationStyle.reset()
                map.styleURL = requestedStyleURL
            }
            prepareRoadAhead(on: map)
            if motion.isMoving {
                // Zwijanie paneli na początku gestu odświeża ten widok wielokrotnie. Mapa nie czeka na te prace.
                scheduleSettledUpdate(on: map, [.details, .data])
            } else {
                updatePOIDensity(on: map)
                updateCyclingPaths(on: map)
                updateMapRoadPOIs(on: map)
            }
            updatePOIMarkerAppearance(on: map)
            let routeLayerContext = RouteLayerRenderContext(state: parent.state, settings: parent.settings,
                                                           colorScheme: mapColorScheme, previousStatus: lastStatus)
            weatherRenderer.update(map: map, configuration: parent.scene.weather, samples: parent.scene.weatherSamples)
            routeLayerRenderer.updateRoutes(on: map, context: routeLayerContext)
            routeLayerRenderer.placeDrivingLabels(on: map, state: parent.state, padding: parent.viewportPadding)
            updateTrafficLine(on: map)
            updateTrafficRasterLayer(on: map)
            if showsOnlyRouteEndpoints {
                removeClosurePin(from: map)
            } else {
                updateClosurePin(on: map)
            }
            updateAccuracyHalo(on: map)

            if let destination = parent.state.destination, parent.state.status != .idle,
               !parent.state.routeOriginMapSelectionActive {
                if destinationPin == nil {
                    let pin = MLNPointAnnotation(); pin.title = destination.name
                    destinationPin = pin; map.addAnnotation(pin)
                }
                destinationPin?.coordinate = destination.coordinate.cl
            } else if let pin = destinationPin { map.removeAnnotation(pin); destinationPin = nil }

            if let origin = parent.state.routeOrigin, !origin.isCurrentLocation,
               !parent.state.routeOriginMapSelectionActive,
               parent.state.status != .idle {
                if routeOriginPin == nil {
                    let pin = MLNPointAnnotation()
                    routeOriginPin = pin
                    map.addAnnotation(pin)
                }
                routeOriginPin?.title = "A · \(origin.name)"
                routeOriginPin?.subtitle = origin.address
                routeOriginPin?.coordinate = (parent.state.route?.coordinates.first ?? origin.coordinate).cl
            } else if let pin = routeOriginPin {
                map.removeAnnotation(pin)
                routeOriginPin = nil
            }

            updateIncidentPins(on: map)
            routeLayerRenderer.updateIncidentLines(on: map, incidents: shownIncidents)
            let isNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            let showsRoadAlerts = !showsOnlyRouteEndpoints || isNavigating
            let roadAlertDistance = parent.state.roadAlertRouteDistance
            // Position noise moves the car by a few metres in both directions, also while it stands.
            // A sign already on the map leaves it only when it is clearly behind.
            let presentedAlertIDs = Set(shownRoadAlerts.map(\.id))
            let roadAlerts = (showsRoadAlerts && (!isNavigating || parent.state.routeAlertsVisible)
                              ? parent.state.roadSafetyAlerts : [])
                .filter { alert in
                    if alert.type == .congestion && !isNavigating { return false }
                    if let category = alert.mapSafetyPOICategory,
                       !parent.settings.safetyPOICategories.contains(category) { return false }
                    guard let distance = alert.distanceAlongRoute else { return false }
                    guard isNavigating else { return true }
                    let passedMargin = presentedAlertIDs.contains(alert.id) ? 15.0 : 0
                    let ahead = distance - roadAlertDistance
                    return ahead >= -passedMargin
                        && MapDisplayPriorityEngine.showsOnDrivingMap(alert, ahead: ahead,
                                                                      currentLimit: parent.state.speedLimitKph)
                }
                .sorted { ($0.distanceAlongRoute ?? .infinity) < ($1.distanceAlongRoute ?? .infinity) }
                .prefix(40)
            shownRoadAlerts = Array(roadAlerts)
            scheduleTrafficAnnotationUpdate(on: map)
            scheduleTransitAnnotationUpdate(on: map)
            updateSelectedTransitLine(on: map)

            updatePuck(on: map)
            updateDestinationMarker(on: map)

            applyCameraIntent(to: map)

            if lastStatus != parent.state.status || lastColorScheme != mapColorScheme {
                if parent.state.route != nil {
                    routeLayerRenderer.refreshStyle(on: map, context: routeLayerContext)
                }
                map.setNeedsDisplay()
            }
            if lastStatus == .routePreview && parent.state.status == .navigating {
                routeLayerRenderer.animateNavigationStart(on: map, context: routeLayerContext)
            }
            lastStatus = parent.state.status
            lastColorScheme = mapColorScheme
        }

        private func updateTransitVehiclePins(on map: MLNMapView) {
            let isZoomedIn = map.zoomLevel >= 14.7
            let vehicles = Dictionary((showsOnlyRouteEndpoints ? [] : parent.transitVehicles)
                .filter { vehicle in
                    if let tripID = parent.selectedTransitTripID { return vehicle.tripID == tripID }
                    return parent.selectedTransitRouteID.map { routeID in routeID == vehicle.routeID } ?? isZoomedIn
                }
                .map { ($0.id, $0) },
                                      uniquingKeysWith: { first, _ in first })
            let removedIDs = transitVehiclePins.keys.filter { vehicles[$0] == nil }
            let removedPins = removedIDs.compactMap { transitVehiclePins.removeValue(forKey: $0) }
            if !removedPins.isEmpty { map.removeAnnotations(removedPins) }
            for vehicle in vehicles.values {
                let title = "Linia \(vehicle.line)"
                let subtitle = transitVehicleSubtitle(vehicle)
                if let pin = transitVehiclePins[vehicle.id] {
                    if pin.coordinate.latitude != vehicle.coordinate.latitude || pin.coordinate.longitude != vehicle.coordinate.longitude {
                        pin.coordinate = vehicle.coordinate.cl
                    }
                    if pin.title != title { pin.title = title }
                    if pin.subtitle != subtitle { pin.subtitle = subtitle }
                } else {
                    let pin = MLNPointAnnotation()
                    pin.coordinate = vehicle.coordinate.cl
                    pin.title = title
                    pin.subtitle = subtitle
                    transitVehiclePins[vehicle.id] = pin
                    map.addAnnotation(pin)
                }
            }
        }

        private var transitRouteStopIDs: Set<String> {
            let journeyStopIDs = parent.state.route?.journey?.legs.reduce(into: Set<String>()) { result, leg in
                result.formUnion(leg.transitStops.map(\.stopID))
            } ?? []
            return journeyStopIDs.union(parent.selectedTransitTripStopIDs)
        }

        private var transitRouteEndpointCoordinates: [Coordinate] {
            if let coordinates = parent.state.route?.coordinates, !coordinates.isEmpty {
                return [coordinates[0], coordinates[coordinates.count - 1]]
            }
            return [parent.state.location?.coordinate, parent.state.destination?.coordinate].compactMap { $0 }
        }

        private func updateTransitStopPins(on map: MLNMapView) {
            updateObjectModelInputs()
            let isNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            let isTransitRoutePreview = parent.state.transportMode == .transit
                && (parent.state.status == .destinationPreview || parent.state.status == .routeCalculating
                    || parent.state.status == .routePreview)
            let isPlanningCarRoute = parent.state.transportMode == .car
                && (parent.state.status == .destinationPreview || parent.state.status == .routeCalculating
                    || parent.state.status == .routePreview)
            let context = TransitStopLayerRenderContext(
                selectedStopID: parent.selectedTransitStopID,
                activeStopID: parent.activeTransitStopID,
                alightingStopID: parent.alightingTransitStopID,
                transportMode: parent.state.transportMode,
                isPlanningCarRoute: isPlanningCarRoute,
                isNavigating: isNavigating,
                isTransitRoutePreview: isTransitRoutePreview,
                routeStopIDs: transitRouteStopIDs,
                userCoordinate: parent.state.location?.coordinate,
                routeEndpointCoordinates: transitRouteEndpointCoordinates,
                dark: usesDarkMapAppearance
            )
            transitStopRenderer.update(on: map, stops: parent.transitStops, context: context)
        }

        private func scheduleTransitAnnotationUpdate(on map: MLNMapView) {
            guard transitAnnotationUpdateWorkItem == nil else { return }
            let workItem = DispatchWorkItem { [weak self, weak map] in
                guard let self, let map else { return }
                self.transitAnnotationUpdateWorkItem = nil
                guard self.parent.scene.energyPolicy.mapRenderingEnabled else { return }
                self.updateTransitVehiclePins(on: map)
                self.updateTransitStopPins(on: map)
            }
            transitAnnotationUpdateWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: workItem)
        }

        private func scheduleSearchMapCenterUpdate(_ center: Coordinate) {
            searchMapCenterWorkItem?.cancel()
            let workItem = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let threshold = self.parent.scene.precisePointSelection ? 1.0 : 35.0
                if let current = self.parent.state.searchMapCenter,
                   current.distance(to: center) < threshold { return }
                self.parent.state.searchMapCenter = center
            }
            searchMapCenterWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: workItem)
        }

        private func updateSelectedTransitLine(on map: MLNMapView) {
            guard shownTransitRouteID != parent.selectedTransitRouteID
                    || shownTransitLineCoordinates != parent.transitLineCoordinates else { return }
            if let transitLine { map.removeAnnotation(transitLine) }
            transitLine = nil
            shownTransitRouteID = parent.selectedTransitRouteID
            shownTransitLineCoordinates = parent.transitLineCoordinates
            guard parent.selectedTransitRouteID != nil, parent.transitLineCoordinates.count > 1 else { return }
            var points = parent.transitLineCoordinates.map(\.cl)
            let line = MLNPolyline(coordinates: &points, count: UInt(points.count))
            transitLine = line
            map.addAnnotation(line)
        }

        private func transitVehicleSubtitle(_ vehicle: TransitVehicle) -> String {
            let mode = vehicle.mode == "TRAM" ? "Tramwaj" : "Autobus"
            let delay = vehicle.delaySeconds.map { seconds in
                if seconds > 30 { return " · opóźnienie +\(max(1, seconds / 60)) min" }
                if seconds < -30 { return " · przed czasem \(max(1, abs(seconds) / 60)) min" }
                return " · punktualnie"
            } ?? ""
            return "\(mode) · aktualizacja \(PolishRegionalFormat.time(vehicle.updatedAt))\(delay)"
        }

        /// Mapa sama prosi o dane dopiero w chwili rysowania. W czasie jazdy pobieramy je
        /// wcześniej, żeby budynki, drzewa i jezdnie były gotowe, zanim wjadą na ekran.
        private func prepareRoadAhead(on map: MLNMapView) {
            let policy = parent.scene.energyPolicy
            guard styleIsReady, policy.mapRenderingEnabled, parent.settings.baseMap != .satellite,
                  let travel = travelAhead() else {
                detailedRoadRenderer.lead = .init()
                tilePrefetcher.stop()
                return
            }
            let near = max(250, travel.speed * 12), far = near + max(500, travel.speed * 25)
            detailedRoadRenderer.lead = .init(near: travel.points(near), far: travel.points(far))
            // Około 75 s jazdy. Nagrzany telefon i oszczędzanie energii skracają zapas, ale go nie
            // wyłączają: te same kafle i tak trzeba pobrać, tylko później, na oczach kierowcy.
            let limit = policy.enablesMapPrefetch ? 4_000.0 : 1_500
            tilePrefetcher.update(on: map, path: travel.points(min(limit, max(1_200, travel.speed * 75))), enabled: true)
        }

        /// Trasa przed pojazdem, a bez niej (lub po zjechaniu z niej) prosta w kierunku jazdy.
        private func travelAhead() -> (speed: Double, points: (Double) -> [CLLocationCoordinate2D])? {
            let state = parent.state
            guard let location = state.location, abs(location.timestamp.timeIntervalSinceNow) < 15 else { return nil }
            let speed = min(60, max(0, location.speed.isFinite ? location.speed : 0))
            let step = 120.0
            if state.status == .navigating, let route = state.route, state.routeMatch?.routeID == route.id {
                let geometry = RouteProgressGeometry(route), start = state.roadAlertRouteDistance
                return (speed, { reach in
                    stride(from: start, through: min(geometry.length, start + reach), by: step).compactMap {
                        geometry.coordinate(at: $0)?.cl
                    }
                })
            }
            guard speed >= 4, location.course.isFinite, location.course >= 0 else { return nil }
            let heading = location.course * .pi / 180, origin = location.coordinate.cl
            let longitudeScale = 111_320 * max(0.1, cos(origin.latitude * .pi / 180))
            return (speed, { reach in
                // Bez trasy nie wiadomo, gdzie kierowca skręci.
                stride(from: 0, through: min(1_500, reach), by: step).map {
                    CLLocationCoordinate2D(latitude: origin.latitude + cos(heading) * $0 / 111_320,
                                           longitude: origin.longitude + sin(heading) * $0 / longitudeScale)
                }
            })
        }

        private func updatePOIDensity(on map: MLNMapView) {
            guard styleIsReady, !defersStartupDetails, let style = map.style else { return }
            updateObjectModelInputs()
            detailedRoadRenderer.update(on: map, dark: usesDarkMapAppearance,
                                        enabled: parent.scene.energyPolicy.mapRenderingEnabled
                                            && parent.settings.baseMap != .satellite)
            let activelyNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            navigationStyle.updatePOIRouteContext(parent.state, context: parent.settings.context)
            navigationStyle.apply(to: style, settings: parent.settings, dark: usesDarkMapAppearance,
                                  activelyNavigating: activelyNavigating, zoom: map.zoomLevel,
                                  coordinate: map.centerCoordinate)
            navigationStyle.refreshPOIs(on: map, settings: parent.settings, dark: usesDarkMapAppearance,
                                       selected: parent.scene.selectedPlace)
            navigationStyle.refreshCrosswalks(on: map, settings: parent.settings,
                renderingEnabled: parent.scene.energyPolicy.mapRenderingEnabled)
            updateShopLogos(on: map)
            let lighting = MapBuildingLighting.resolve(appearance: parent.settings.appearance, coordinate: map.centerCoordinate)
            navigationStyle.updateBuildingFacadeVisibility(on: map, settings: parent.settings,
                dark: usesDarkMapAppearance, renderingEnabled: parent.scene.energyPolicy.mapRenderingEnabled)
            let facadeKey = "\(parent.settings.overlays.buildings3D)-\(parent.settings.cameraMode)-\(usesDarkMapAppearance)-\(lighting.level)-\(lighting.quiet)-\(map.zoomLevel >= 17)-\(map.camera.pitch > 27)"
            if facadeKey != buildingFacadesKey {
                buildingFacadesKey = facadeKey
                scheduleBuildingFacadesRefresh(on: map)
            }
        }

        func mapViewDidFinishRenderingMap(_ mapView: MLNMapView, fullyRendered: Bool) {
            guard !defersStartupDetails else { return }
            navigationStyle.refreshCrosswalks(on: mapView, settings: parent.settings,
                renderingEnabled: parent.scene.energyPolicy.mapRenderingEnabled)
            // Also refresh partial maps when some sources are slow or unavailable.
            scheduleBuildingFacadesRefresh(on: mapView)
            if fullyRendered {
                navigationStyle.refreshPOIs(on: mapView, settings: parent.settings, dark: usesDarkMapAppearance,
                                           selected: parent.scene.selectedPlace)
                updateShopLogos(on: mapView)
            }
        }

        func stopShopLogoUpdates() {
            shopTileRefreshTask?.cancel()
            shopLogoLoader.stop()
        }

        private func updateShopLogos(on map: MLNMapView, force: Bool = false) {
            guard let style = map.style, force || !motion.isMoving else { return }
            let wantsTiles = parent.settings.shopLogosEnabled && parent.settings.visiblePOICategories.contains(.shopping)
                && map.zoomLevel >= 17
                && style.layer(withIdentifier: MapPOIVisualRenderer.pointsID)?.isVisible == true
            if force || lastShopTileEnabled != wantsTiles || Date().timeIntervalSince(lastShopTileQuery) >= 1 {
                lastShopTileEnabled = wantsTiles
                lastShopTileQuery = Date()
                tileShopIdentities = [:]
                if wantsTiles {
                    let center = map.centerCoordinate
                    let east = cos(center.latitude * .pi / 180)
                    // Klucz logotypu mają wyłącznie nazwane sklepy.
                    let shops = map.visibleFeatures(in: map.bounds, styleLayerIdentifiers: [MapPOIVisualRenderer.pointsID])
                        .compactMap { feature -> (point: MLNPointFeature, key: String, distance: Double)? in
                            guard let point = feature as? MLNPointFeature,
                                  let key = point.attributes[MapPOIVisualRenderer.logoKey] as? String else { return nil }
                            return (point, key, hypot(point.coordinate.latitude - center.latitude,
                                                      (point.coordinate.longitude - center.longitude) * east))
                        }
                        .sorted { $0.distance < $1.distance }
                    for (feature, key, _) in shops {
                        let attributes = feature.attributes
                        let isPlanet = attributes["_planet"] as? Bool == true
                        let subclass = attributes["subclass"] as? String
                        let tileClass = attributes["class"] as? String
                        guard let name = attributes["name"] as? String, !name.isEmpty else { continue }
                        let category = subclass.map { "shop=\($0)" } ?? tileClass
                        let attributeID = (attributes["osm_id"] as? NSNumber)?.stringValue ?? (attributes["osm_id"] as? String)
                        let featureID = (feature.identifier as? NSNumber)?.stringValue ?? (feature.identifier as? String)
                        guard let tileID = attributeID ?? featureID, let numericID = Int64(tileID), numericID != 0 else { continue }
                        // OpenMapTiles stores node * 10, way * 10 + 1, relation * 10 + 4 as feature IDs.
                        // Keep that ID for styling; resolve the original OSM ID near this exact location.
                        // https://github.com/openmaptiles/openmaptiles/blob/master/layers/poi/poi.sql
                        let originalID: String?
                        if isPlanet {
                            originalID = nil
                        } else if attributeID != nil {
                            originalID = attributeID
                        } else if numericID > 0, [0, 1, 4].contains(numericID % 10) {
                            originalID = String(numericID / 10)
                        } else {
                            originalID = nil
                        }
                        tileShopIdentities[key] = PlaceIdentity(provider: isPlanet ? .openStreetMap : .openFreeMap, externalID: originalID, osmType: nil,
                            coordinate: Coordinate(latitude: feature.coordinate.latitude, longitude: feature.coordinate.longitude),
                            name: name, category: category, address: nil)
                        if tileShopIdentities.count >= 32 { break }
                    }
                }
            }
            let searchShops = shownPlaceResults.filter { $0.isPOI && PlacePOIMapMarkerKind(category: $0.category) == .shopping }
                .map(\.placeIdentity)
            shopLogoLoader.update(searchShops + tileShopIdentities.keys.sorted().compactMap { tileShopIdentities[$0] },
                                  enabled: parent.settings.shopLogosEnabled) { [weak self, weak map] in
                guard let self, let map, let style = map.style else { return }
                let images = self.tileShopIdentities.compactMapValues { self.shopLogoLoader.images[$0.cacheKey] }
                self.navigationStyle.setShopLogos(images, on: style)
                self.lastPOIMarkerDark = nil
                self.updatePOIMarkerAppearance(on: map)
            }
            let images = tileShopIdentities.compactMapValues { shopLogoLoader.images[$0.cacheKey] }
            navigationStyle.setShopLogos(images, on: style)
        }

        private func updatePOIZoomDensity(on map: MLNMapView) {
            guard let style = map.style else { return }
            navigationStyle.updatePOIDensity(to: style, zoom: map.zoomLevel)
        }

        private var mapColorScheme: ColorScheme { usesDarkMapAppearance ? .dark : .light }

        private var usesDarkMapAppearance: Bool {
            parent.settings.appearance == .night ||
                (parent.settings.appearance == .auto && parent.colorScheme == .dark)
        }

        private func updatePOIMarkerAppearance(on map: MLNMapView) {
            let dark = usesDarkMapAppearance
            guard lastPOIMarkerDark != dark || lastShopLogosEnabled != parent.settings.shopLogosEnabled else { return }
            if let parkedCarPin, let marker = map.view(for: parkedCarPin) as? ParkedCarAnnotationView {
                marker.applyMapAppearance(dark: dark)
            }
            lastPOIMarkerDark = dark
            lastShopLogosEnabled = parent.settings.shopLogosEnabled
            for (index, pin) in searchPins.enumerated()
                where shownPlaceResults.indices.contains(index) {
                (map.view(for: pin) as? MapMarkerAnnotationView)?.show(searchBadge(at: index, dark: dark))
            }
            if let routeOriginPin {
                (map.view(for: routeOriginPin) as? MapMarkerAnnotationView)?.show(routeOriginBadge(dark: dark))
            }
            updateDestinationMarker(on: map)
        }

        private func deferDetailsForNavigationStart() {
            guard !defersStartupDetails else { return }
            defersStartupDetails = true
            startupDetailDeferralGeneration &+= 1
            // Keep the displayed geometry; defer only rebuilding it until the
            // camera has reached its first navigation frame.
            navigationStyle.suspendDetails(preservingModels: true)
            buildingFacadesRefreshWorkItem?.cancel()
            buildingFacadesRefreshWorkItem = nil
            buildingFacadesNeedsUpdate = true
            shopTileRefreshTask?.cancel()
        }

        private func applyCameraIntent(to map: MLNMapView, forceFollowRefresh: Bool = false) {
            // MapLibre can synchronously emit idle while applying a camera.
            // Finish accepting this intent before a delegate attempts another.
            guard !isApplyingCameraIntent else { return }
            isApplyingCameraIntent = true
            defer { isApplyingCameraIntent = false }
#if DEBUG
            if applyRoadAuditCamera(to: map) { return }
#endif
            guard map.style != nil, map.bounds.width > 0, map.bounds.height > 0 else { return }
            guard let intent = parent.state.cameraIntent,
                  parent.state.cameraState != .freeLook else {
                defersStartupDetails = false
                navigationStartDeadline = nil
                followCameraTransition = nil
                followViewportTransition.reset()
                followCameraHandoff.cancel()
                lastRenderedFollowIntent = nil
                lastCameraState = parent.state.cameraState
                return
            }
            let cameraState = parent.state.cameraState
            let cameraMode = parent.settings.cameraMode
            let routeID = parent.state.route?.id
            let cameraRouteChanged = lastCameraRouteID != routeID
            let cameraCommandChanged = lastCameraCommandID != parent.state.cameraCommandID
            let cameraModeChanged = lastCameraMode != cameraMode
            let cameraStateChanged = lastCameraState != cameraState
            let enteringOverview = cameraState == .routeOverview && lastCameraState != .routeOverview
            let newOverview = cameraState == .routeOverview && lastOverviewRouteID != routeID &&
                lastStatus != .routePreview
            let routePreviewPaddingChanged = lastViewportPadding != parent.viewportPadding || lastMapSize != map.bounds.size
            if cameraRouteChanged || cameraModeChanged || lastMapSize != map.bounds.size {
                followViewportTransition.reset()
            }
            if cameraRouteChanged || cameraCommandChanged || cameraModeChanged || routePreviewPaddingChanged {
                // A correction belongs only to the completed transition's route
                // and viewport. Panel gestures must always follow the puck live.
                followCameraHandoff.cancel()
            }
            let tracksSheetFinger = cameraState.usesNavigationPerspective && usesCameraSpring
                ? parent.scene.isBottomSheetTrackingFinger : parent.isBottomSheetDragging
            let followsSheetGesture = tracksSheetFinger && routePreviewPaddingChanged
            let enteringNavigationPerspective = cameraState.usesNavigationPerspective &&
                lastCameraState?.usesNavigationPerspective != true
            if cameraRouteChanged || cameraCommandChanged || cameraModeChanged ||
                !cameraState.usesNavigationPerspective {
                defersStartupDetails = false
                navigationStartDeadline = nil
            }
            if cameraState == .startingNavigation, intent.bounds.isEmpty,
               intent.followCoordinate != nil,
               enteringNavigationPerspective || cameraRouteChanged || cameraCommandChanged {
                deferDetailsForNavigationStart()
                navigationStartDeadline = CACurrentMediaTime() + NavigationCameraTiming.start
            }
            // A sheet layout update must not hand an unfinished overview-to-car
            // zoom to the much slower cruise limiter. Retarget the native start
            // within its original budget, without restarting the full duration.
            let completesNavigationStart = navigationStartDeadline != nil &&
                cameraState.usesNavigationPerspective && intent.bounds.isEmpty &&
                intent.followCoordinate != nil
            let continuousFollow = cameraState.usesNavigationPerspective && intent.bounds.isEmpty &&
                intent.followCoordinate != nil && !enteringNavigationPerspective &&
                !cameraCommandChanged && !cameraModeChanged && !completesNavigationStart
            if cameraState == .routeOverview, !enteringOverview, !newOverview, !cameraCommandChanged,
               !routePreviewPaddingChanged, !cameraModeChanged,
               let route = parent.state.route {
                let overviewCoordinates = parent.state.status == .routePreview
                    ? (parent.state.alternatives + [route]).flatMap(\.coordinates)
                    : route.coordinates
                if isMostlyVisible(overviewCoordinates, on: map) { return }
            }
            if intent == lastIntent && !enteringOverview && !newOverview && !cameraCommandChanged &&
               !routePreviewPaddingChanged && !cameraModeChanged && !cameraStateChanged &&
               !cameraRouteChanged && !forceFollowRefresh {
                resumesFollowCamera = false
                return
            }
            if cameraAnimationInFlight {
                // The start also accepts the first route projection within its
                // original deadline. Recenter/overview consume the latest fix
                // after their deliberate transition finishes.
                if completesNavigationStart || routePreviewPaddingChanged || cameraCommandChanged || cameraModeChanged ||
                    (continuousFollow && !cameraAnimationIsTransition) {
                    cameraAnimationGeneration &+= 1
                    cameraAnimationInFlight = false
                    cameraAnimationIsTransition = false
                    cameraUpdatePending = false
                } else {
                    cameraUpdatePending = true
                    return
                }
            }
            var effectiveIntent = intent
            let puckFrame = intent.followCoordinate != nil ? puckEngine.frame() : nil
            if let puckFrame { effectiveIntent.followCoordinate = puckFrame.coordinate }
            // Framing must use the perspective that will actually be rendered.
            if cameraMode == .flat {
                effectiveIntent.pitch = 0
            } else if cameraState == .destinationPreview || cameraState == .routeOverview {
                effectiveIntent.pitch = 12
            } else if cameraState == .browse {
                effectiveIntent.pitch = 40
            }
            let rawFollowIntent = effectiveIntent
            effectiveIntent = effectiveIntent.fittingViewport(
                parent.viewportPadding, width: Double(map.bounds.width), height: Double(map.bounds.height))
            if completesNavigationStart, let deadline = navigationStartDeadline {
                effectiveIntent.animationDuration = max(0, deadline - CACurrentMediaTime())
            }
            if followsSheetGesture { effectiveIntent.animationDuration = 0 }
            if cameraState == .routeOverview, lastOverviewRouteID != nil,
               let route = parent.state.route, lastStatus == .routePreview {
                effectiveIntent.bounds = (parent.state.alternatives + [route]).flatMap(\.coordinates)
            }
            let usesDisplayFollow = continuousFollow && puckFrame != nil && puckDisplayLink != nil
            if usesDisplayFollow {
                if cameraRouteChanged { lastRenderedFollowIntent = nil }
                var start = lastRenderedFollowIntent ?? effectiveIntent
                if lastRenderedFollowIntent == nil {
                    let camera = map.camera
                    start.zoom = map.zoomLevel
                    start.pitch = Double(camera.pitch)
                    start.bearing = camera.heading
                    let insets = map.cameraEdgeInsets
                    let content = map.contentInset
                    start.padding = CameraPadding(
                        top: Double(max(0, insets.top - content.top)),
                        left: Double(max(0, insets.left - content.left)),
                        bottom: Double(max(0, insets.bottom - content.bottom)),
                        right: Double(max(0, insets.right - content.right)))
                }
                // Sprężyna kamery dopasowuje granicę do prezentacji panelu
                // w renderFollowCamera, zamiast skakać do końcowej geometrii.
                if routePreviewPaddingChanged && !usesCameraSpring {
                    start.padding = effectiveIntent.padding
                }
                if usesCameraSpring,
                   lastRenderedFollowIntent == nil || followCameraSmoother.current == nil {
                    followCameraSmoother.reset(to: start, timestamp: CACurrentMediaTime())
                }
                followCameraTransition = FollowCameraTransition(
                    start: start, target: effectiveIntent, rawTarget: rawFollowIntent,
                    startedAt: CACurrentMediaTime(),
                    duration: followsSheetGesture ? 0 : min(0.85, max(0.12, effectiveIntent.animationDuration ?? 0.28)),
                    routeID: routeID, smoothPadding: !routePreviewPaddingChanged)
                cameraUpdatePending = false
            } else {
                followCameraTransition = nil
                followViewportTransition.reset()
                followCameraHandoff.cancel()
                lastRenderedFollowIntent = nil
                cameraAnimationGeneration &+= 1
                let generation = cameraAnimationGeneration
                cameraAnimationInFlight = !followsSheetGesture
                cameraAnimationIsTransition = !continuousFollow && !followsSheetGesture
                let completesNativeFollow = cameraAnimationIsTransition && usesCameraSpring &&
                    cameraState.usesNavigationPerspective && effectiveIntent.bounds.isEmpty &&
                    effectiveIntent.followCoordinate != nil
                let transitionPadding = parent.viewportPadding
                let transitionSize = map.bounds.size
                let transitionCommandID = parent.state.cameraCommandID
                let startDeadline = navigationStartDeadline
                let detailDeferralGeneration = startupDetailDeferralGeneration
#if DEBUG
                if let startDeadline {
                    NavigationCameraVisualAudit.shared.recordStartup(
                        event: "retarget", deadline: startDeadline,
                        duration: effectiveIntent.animationDuration ?? 0, zoom: effectiveIntent.zoom)
                }
#endif
                let started = MapLibreCameraAnimator.apply(
                    effectiveIntent, state: cameraState, to: map,
                    continuousFollow: continuousFollow,
                    completionHandler: { [weak self, weak map] in
                        DispatchQueue.main.async {
                            guard let self, self.cameraAnimationGeneration == generation else { return }
                            self.cameraAnimationInFlight = false
                            self.cameraAnimationIsTransition = false
                            self.navigationStartDeadline = nil
                            if startDeadline != nil {
                                // Allow a final camera frame before rebuilding
                                // decorative layers and deferred annotations.
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self, weak map] in
                                    guard let self, let map,
                                          self.defersStartupDetails,
                                          self.startupDetailDeferralGeneration == detailDeferralGeneration,
                                          self.navigationStartDeadline == nil,
                                          self.parent.state.route?.id == routeID,
                                          self.parent.state.cameraCommandID == transitionCommandID else { return }
                                    self.defersStartupDetails = false
                                    if self.parent.scene.energyPolicy.mapRenderingEnabled { self.update(map) }
                                }
                            }
#if DEBUG
                            if let startDeadline, let map {
                                NavigationCameraVisualAudit.shared.recordStartup(
                                    event: "completed", deadline: startDeadline, duration: 0, zoom: map.zoomLevel)
                            }
#endif
                            let resumeFollow = self.parent.state.cameraState.usesNavigationPerspective &&
                                self.parent.state.cameraIntent?.followCoordinate != nil &&
                                self.parent.state.cameraIntent?.bounds.isEmpty == true &&
                                self.puckDisplayLink != nil && self.puckEngine.frame() != nil
                            guard self.cameraUpdatePending || resumeFollow, let map else { return }
                            self.cameraUpdatePending = false
                            if resumeFollow, completesNativeFollow,
                               self.parent.state.route?.id == routeID,
                               self.parent.state.cameraCommandID == transitionCommandID,
                               self.parent.viewportPadding == transitionPadding,
                               map.bounds.size == transitionSize,
                               let currentPuck = self.puckEngine.frame() {
                                let center = map.camera.centerCoordinate
                                self.followCameraHandoff.begin(
                                    from: Coordinate(latitude: center.latitude, longitude: center.longitude),
                                    following: currentPuck.coordinate, timestamp: CACurrentMediaTime())
                            }
                            self.applyCameraIntent(to: map, forceFollowRefresh: resumeFollow)
                        }
                    })
                guard started else {
                    defersStartupDetails = false
                    navigationStartDeadline = nil
                    cameraAnimationInFlight = false
                    cameraAnimationIsTransition = false
                    return
                }
            }
            lastViewportPadding = parent.viewportPadding
            lastMapSize = map.bounds.size
            lastIntent = intent
            lastCameraState = cameraState
            lastCameraMode = cameraMode
            lastCameraCommandID = parent.state.cameraCommandID
            lastCameraRouteID = routeID
            lastRoutePreviewExpanded = parent.routePreviewExpanded
            if cameraState == .routeOverview { lastOverviewRouteID = routeID }
            if usesDisplayFollow, let puckFrame { renderFollowCamera(with: puckFrame, on: map) }
            resumesFollowCamera = false
        }

        private func isMostlyVisible(_ points: [Coordinate], on map: MLNMapView) -> Bool {
            guard !points.isEmpty else { return true }
            let padding = parent.viewportPadding
            let safe = CGRect(x: padding.left, y: padding.top,
                              width: max(1, Double(map.bounds.width) - padding.left - padding.right),
                              height: max(1, Double(map.bounds.height) - padding.top - padding.bottom))
            let sampled = stride(from: 0, to: points.count, by: max(1, points.count / 30)).map { points[$0] }
            let inside = sampled.filter { safe.contains(map.convert($0.cl, toPointTo: map)) }.count
            return Double(inside) / Double(sampled.count) >= 0.9
        }

        func mapView(_ mapView: MLNMapView, didSelect annotation: MLNAnnotation) {
            if let routeID = routeLayerRenderer.routeID(forETAMarker: annotation) {
                mapView.deselectAnnotation(annotation, animated: false)
                parent.onRouteSelect(routeID)
                return
            }
            if let pin = parkedCarPin, annotation === pin {
                mapView.deselectAnnotation(annotation, animated: false)
                parent.onParkedCarSelect()
                return
            }
            if let stop = transitStopRenderer.stop(for: annotation) {
                parent.onTransitStopSelect(stop)
                return
            }
            if let vehicle = parent.transitVehicles.first(where: { transitVehiclePins[$0.id] === annotation }) {
                parent.onTransitVehicleSelect(vehicle)
                return
            }
            guard let index = searchPins.firstIndex(where: { $0 === annotation }),
                  shownPlaceResults.indices.contains(index) else { return }
            parent.onPlaceSelect([shownPlaceResults[index]])
        }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            if let marker = routeLayerRenderer.annotationView(for: annotation, on: mapView) { return marker }
            if let pin = parkedCarPin, annotation === pin, let car = parent.scene.parkedCar {
                let identifier = "parked-car"
                let marker = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) as? ParkedCarAnnotationView
                    ?? ParkedCarAnnotationView(reuseIdentifier: identifier)
                marker.configure(timestamp: pin.subtitle ?? "", car: car, dark: usesDarkMapAppearance)
                return marker
            }
            if let index = trafficEventPins.firstIndex(where: { $0 === annotation }),
               shownTrafficEventGroups.indices.contains(index),
               let event = shownTrafficEventGroups[index].max(by: {
                   $0.presentation.clusterPriority < $1.presentation.clusterPriority
               }) {
                let group = shownTrafficEventGroups[index]
                let signs = group.compactMap(\.presentation.roadSign)
                if !signs.isEmpty {
                    let marker = mapView.dequeueReusableAnnotationView(withIdentifier: RoadSignAnnotationView.reuseID)
                        as? RoadSignAnnotationView ?? RoadSignAnnotationView(reuseIdentifier: RoadSignAnnotationView.reuseID)
                    marker.show(signs, groupCount: group.count,
                                navigating: parent.state.status == .navigating || parent.state.status == .rerouting,
                                directionUncertain: group.count == 1 && event.presentation.isDirectionUncertain)
                    marker.accessibilityLabel = annotation.title ?? "Znak drogowy"
                    marker.accessibilityHint = annotation.subtitle.flatMap { $0 }
                    fadeIn(marker, for: annotation)
                    return marker
                }
                let marker = trafficMarkerView(for: annotation, presentation: event.presentation,
                                               compactIncident: event.compactIncident,
                                               clusterCount: group.count > 1 ? group.count : nil)
                fadeIn(marker, for: annotation)
                return marker
            }

            if let closurePin, annotation === closurePin {
                // Ciemny burgund potrzebuje białej obwódki także na nocnej mapie.
                let marker = markerView("traffic-road-closure", for: annotation, on: mapView)
                marker.show(MapMarkerAppearance.badge(symbol: "nosign", hex: NaviAstraColorPalette.closure, dark: false))
                marker.accessibilityLabel = annotation.title ?? "Informacja o ruchu"
                marker.accessibilityHint = annotation.subtitle.flatMap { $0 }
                return marker
            }

            if let index = searchPins.firstIndex(where: { $0 === annotation }) {
                let marker = markerView("search-result", for: annotation, on: mapView)
                marker.show(searchBadge(at: index, dark: usesDarkMapAppearance))
                let title = annotation.title.flatMap { $0 } ?? ""
                marker.accessibilityLabel = searchMarkerKind(at: index).map { "\($0.accessibilityName): \(title)" } ?? title
                marker.accessibilityHint = annotation.subtitle.flatMap { $0 }
                return marker
            }

            if let marker = transitStopRenderer.annotationView(for: annotation, on: mapView) { return marker }

            if let (vehicleID, _) = transitVehiclePins.first(where: { $0.value === annotation }),
               let vehicle = parent.transitVehicles.first(where: { $0.id == vehicleID }) {
                let marker = MLNAnnotationView(reuseIdentifier: nil)
                marker.frame = CGRect(x: 0, y: 0, width: 38, height: 25)
                marker.backgroundColor = UIColor(red: CGFloat((vehicle.colorHex >> 16) & 0xff) / 255,
                                                  green: CGFloat((vehicle.colorHex >> 8) & 0xff) / 255,
                                                  blue: CGFloat(vehicle.colorHex & 0xff) / 255, alpha: 1)
                marker.layer.cornerRadius = 8
                MapMarkerAppearance.frame(marker.layer)
                let label = UILabel(frame: marker.bounds)
                label.text = vehicle.line
                label.textAlignment = .center
                // Przewoźnik może podać jasny kolor linii, na którym biały numer znika.
                label.textColor = MapMarkerAppearance.contentColor(on: vehicle.colorHex)
                label.font = .boldSystemFont(ofSize: 12)
                marker.addSubview(label)
                return marker
            }

            if let pin = vehiclePin, annotation === pin {
                let identifier = "user-position"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier) ?? MLNAnnotationView(reuseIdentifier: identifier)
                let marker: NavigationMarkerNativeView
                if let existing = view.subviews.first as? NavigationMarkerNativeView {
                    marker = existing
                } else {
                    view.subviews.forEach { $0.removeFromSuperview() }
                    marker = NavigationMarkerNativeView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
                    view.addSubview(marker)
                }
                vehicleMarker = marker
                vehicleAnnotationView = view
                view.annotation = annotation
                view.scalesWithViewingDistance = false
                view.rotatesToMatchCamera = false
                updatePositionMarker(bearing: puckEngine.frame()?.bearing)
                return view
            }
            if let routeOriginPin, annotation === routeOriginPin {
                let view = markerView("route-origin", for: annotation, on: mapView)
                view.show(routeOriginBadge(dark: usesDarkMapAppearance))
                view.accessibilityLabel = annotation.title.flatMap { $0 } ?? "Punkt startowy"
                view.accessibilityHint = annotation.subtitle.flatMap { $0 }
                return view
            }
            guard let pin = destinationPin, annotation === pin else { return nil }
            let view = markerView("destination", for: annotation, on: mapView)
            destinationMarkerIsArrived = nil
            updateDestinationMarker(on: mapView, for: view)
            view.accessibilityLabel = annotation.title.flatMap { $0 }.map { "Cel: \($0)" } ?? "Cel"
            return view
        }

        private func updateDestinationMarker(on map: MLNMapView, for annotationView: MapMarkerAnnotationView? = nil) {
            guard let pin = destinationPin,
                  let view = annotationView ?? map.view(for: pin) as? MapMarkerAnnotationView else { return }
            let arrived = parent.state.status == .arrived
            let dark = usesDarkMapAppearance
            view.show(arrived
                ? MapMarkerAppearance.badge(symbol: "checkmark", hex: NaviAstraColorPalette.success, dark: dark)
                : MapMarkerAppearance.badge(symbol: "flag.fill", hex: Self.endpointHex(dark: dark), dark: dark))
            if destinationMarkerIsArrived != arrived, arrived || annotationView != nil { view.pulse() }
            destinationMarkerIsArrived = arrived
        }

        private func markerView(_ identifier: String, for annotation: MLNAnnotation, on map: MLNMapView) -> MapMarkerAnnotationView {
            let view = map.dequeueReusableAnnotationView(withIdentifier: identifier) as? MapMarkerAnnotationView
                ?? MapMarkerAnnotationView(reuseIdentifier: identifier)
            view.annotation = annotation
            return view
        }

        /// Początek i cel trasy mają neutralną tarczę, a odróżnia je litera i flaga.
        private static func endpointHex(dark: Bool) -> UInt32 {
            dark ? NaviAstraColorPalette.textPrimaryNight : NaviAstraColorPalette.textPrimaryDay
        }

        private func routeOriginBadge(dark: Bool) -> UIImage {
            MapMarkerAppearance.badge(text: "A", hex: Self.endpointHex(dark: dark), dark: dark)
        }

        private func searchMarkerKind(at index: Int) -> PlacePOIMapMarkerKind? {
            guard shownPlaceResults.indices.contains(index), shownPlaceResults[index].isPOI else { return nil }
            return PlacePOIMapMarkerKind(category: shownPlaceResults[index].category)
        }

        /// Logotyp, symbol kategorii albo numer wyniku, zawsze na tej samej tarczy co punkty mapy.
        private func searchBadge(at index: Int, dark: Bool) -> UIImage {
            guard let kind = searchMarkerKind(at: index) else {
                return MapMarkerAppearance.badge(text: String(index + 1), hex: dark
                    ? NaviAstraColorPalette.brandPrimaryNight : NaviAstraColorPalette.brandPrimaryDay, dark: dark)
            }
            if kind == .shopping, parent.settings.shopLogosEnabled,
               let logo = shopLogoLoader.images[shownPlaceResults[index].placeIdentity.cacheKey] {
                return MapMarkerAppearance.badge(logo: logo)
            }
            return MapPOIVisualRenderer.image(for: kind, dark: dark)
        }

        /// Nowa pinezka pojawia się łagodnie. Zmiana liczby w grupie nie może mrugać, więc jej nie animujemy.
        private func fadeIn(_ marker: MLNAnnotationView, for annotation: MLNAnnotation) {
            marker.layer.removeAnimation(forKey: "appear")
            let place = annotation.coordinate
            guard !UIAccessibility.isReduceMotionEnabled, !replacedMarkerCoordinates.contains(where: {
                abs($0.latitude - place.latitude) < 1e-6 && abs($0.longitude - place.longitude) < 1e-6
            }) else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.duration = 0.2
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            marker.layer.add(fade, forKey: "appear")
        }

        private func trafficMarkerView(for annotation: MLNAnnotation,
                                       presentation: TrafficMapPresentation,
                                       compactIncident: Bool,
                                       clusterCount: Int? = nil) -> MLNAnnotationView {
            // Wspólna pula. Osobny identyfikator każdego zdarzenia zostawiał w pamięci mapy
            // wszystkie dotychczasowe znaczniki i żadnego nie używał ponownie.
            let identifier = "traffic-event"
            let marker = map?.dequeueReusableAnnotationView(withIdentifier: identifier)
                ?? MLNAnnotationView(reuseIdentifier: identifier)
            marker.annotation = annotation
            marker.subviews.forEach { $0.removeFromSuperview() }
            marker.layer.removeAllAnimations()
            marker.transform = .identity
            marker.backgroundColor = nil
            marker.layer.cornerRadius = 0
            marker.layer.borderWidth = 0
            marker.layer.shadowOpacity = 0
            let size = CGFloat(compactIncident ? 28 : (clusterCount == nil ? presentation.markerSize : 38))
            let hitSize = compactIncident ? 44 : size
            marker.frame = CGRect(x: 0, y: 0, width: hitSize, height: hitSize)
            let face: UIView
            if compactIncident {
                face = UIView(frame: marker.bounds.insetBy(dx: (hitSize - size) / 2, dy: (hitSize - size) / 2))
                face.isUserInteractionEnabled = false
                marker.addSubview(face)
            } else {
                face = marker
            }
            face.backgroundColor = UIColor(naviHex: presentation.colorHex)
            let content = MapMarkerAppearance.contentColor(on: presentation.colorHex)
            face.layer.cornerRadius = size / 2
            let danger = UIColor(naviHex: NaviAstraColorPalette.danger)
            MapMarkerAppearance.frame(face.layer, border: presentation.isCritical ? danger : .white,
                                      width: presentation.isCritical ? 2.5 : 1.5)
            if presentation.isCritical {
                face.layer.shadowColor = danger.cgColor
                face.layer.shadowOpacity = 0.48
                face.layer.shadowRadius = 5
            }
            marker.isAccessibilityElement = true
            marker.accessibilityLabel = annotation.title ?? "Informacja o ruchu"
            marker.accessibilityValue = annotation.subtitle.flatMap { $0 }
            marker.accessibilityLanguage = "pl-PL"
            if let clusterCount {
                let label = UILabel(frame: face.bounds)
                label.text = String(clusterCount)
                label.textAlignment = .center
                label.textColor = content
                label.font = .boldSystemFont(ofSize: 15)
                face.addSubview(label)
            } else {
                let glyphSize = size * 0.54
                let image = UIImageView(image: UIImage(systemName: presentation.symbolName))
                image.tintColor = content
                image.contentMode = .scaleAspectFit
                image.frame = CGRect(x: (size - glyphSize) / 2, y: (size - glyphSize) / 2,
                                     width: glyphSize, height: glyphSize)
                face.addSubview(image)
            }
            return marker
        }

        func mapView(_ mapView: MLNMapView, didSelect view: MLNAnnotationView) {
            guard let annotation = view.annotation,
                  trafficEventPins.contains(where: { $0 === annotation }) else { return }
            if let signMarker = view as? RoadSignAnnotationView {
                signMarker.setEmphasized(true)
                return
            }
            let scale = 42 / max(1, view.bounds.width)
            UIView.animate(withDuration: 0.16) { view.transform = CGAffineTransform(scaleX: scale, y: scale) }
        }

        func mapView(_ mapView: MLNMapView, didDeselect view: MLNAnnotationView) {
            if let signMarker = view as? RoadSignAnnotationView {
                signMarker.setEmphasized(false)
                return
            }
            UIView.animate(withDuration: 0.14) { view.transform = .identity }
        }

        // MapLibre exposes callout eligibility through its delegate; MLNAnnotationView has no canShowCallout property.
        func mapView(_ mapView: MLNMapView, annotationCanShowCallout annotation: MLNAnnotation) -> Bool {
            transitVehiclePins.values.contains { $0 === annotation }
                || transitStopRenderer.contains(annotation)
                || trafficEventPins.contains { $0 === annotation }
                || (closurePin.map { $0 === annotation } ?? false)
        }

        func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) {
            if defersStartupDetails {
                updatePositionMarker(bearing: puckEngine.frame()?.bearing)
                return
            }
            if followCameraTransition != nil, parent.state.cameraState.usesNavigationPerspective {
                let now = CACurrentMediaTime()
                guard now - lastFollowRegionRefresh >= 1 else { return }
                lastFollowRegionRefresh = now
            }
            scheduleBuildingFacadesRefresh(on: mapView)
            // Punkty nowego obszaru trafiają na mapę chwilę po zatrzymaniu, więc sklepy czytamy raz.
            shopTileRefreshTask?.cancel()
            shopTileRefreshTask = Task { [weak self, weak mapView] in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled, let self, let mapView, !self.motion.isMoving else { return }
                self.updateShopLogos(on: mapView, force: true)
            }
            updatePositionMarker(bearing: puckEngine.frame()?.bearing)
            let center = Coordinate(latitude: mapView.centerCoordinate.latitude, longitude: mapView.centerCoordinate.longitude)
            scheduleSearchMapCenterUpdate(center)
            // Region changes also come from automatic route fitting and sheet resizing.
            // Only userGesture should enter free look and collapse the sheet.
            scheduleSettledUpdate(on: mapView, [.details, .markers, .stops, .data])
        }

        private func updateIncidentPins(on map: MLNMapView) {
            let routeDistance = parent.state.progress?.traveledDistance ?? 0
            let isNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            let incidents = parent.settings.overlays.traffic
                ? (parent.state.traffic?.incidents ?? []).filter { incident in
                    guard isNavigating else { return true }
                    guard incident.isActive(), incident.isImportantDuringNavigation,
                          let distance = incident.distanceAlongRoute else { return false }
                    return distance > routeDistance && distance <= routeDistance + 12_000
                }
                : []
            shownIncidents = incidents
        }

        func stopDeferredAnnotationUpdates() {
            trafficAnnotationUpdateWorkItem?.cancel()
            trafficAnnotationUpdateWorkItem = nil
            transitAnnotationUpdateWorkItem?.cancel()
            transitAnnotationUpdateWorkItem = nil
            searchMapCenterWorkItem?.cancel()
            searchMapCenterWorkItem = nil
            settledWorkItem?.cancel()
            settledWorkItem = nil
            settledSteps = []
        }

        private func scheduleTrafficAnnotationUpdate(on map: MLNMapView) {
            // Use the latest state when the work runs. A stream of camera/location
            // updates must neither rebuild markers every frame nor starve the refresh.
            guard trafficAnnotationUpdateWorkItem == nil else { return }
            let workItem = DispatchWorkItem { [weak self, weak map] in
                guard let self, let map else { return }
                self.trafficAnnotationUpdateWorkItem = nil
                guard self.parent.scene.energyPolicy.mapRenderingEnabled else { return }
                self.travelledAtMarkers = self.motion.travelled
                self.motion.measure(.markers) { self.updateTrafficEventPins(on: map) }
            }
            trafficAnnotationUpdateWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: workItem)
        }

        private func updateObjectModelInputs() {
            navigationStyle.refreshObjectModels(roadPOIs: mapRoadPOIs, alerts: shownRoadAlerts,
                stops: parent.transitStops, places: shownPlaceResults)
        }

        private func updateTrafficEventPins(on map: MLNMapView) {
            updateObjectModelInputs()
            let isNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            let events = MainActor.assumeIsolated { () -> [TrafficMapEvent] in
                var events: [TrafficMapEvent] = []
                let routePOIIDs = Set(shownRoadAlerts.map { $0.mapPOIID ?? $0.id })
                let bounds = map.visibleCoordinateBounds
                let latitudeMargin = abs(bounds.ne.latitude - bounds.sw.latitude) * 0.5
                let longitudeSpan = bounds.ne.longitude - bounds.sw.longitude
                let longitudeMargin = abs(longitudeSpan) * 0.5
                // Pasy i progi leżą na jezdni, a na zdjęciach satelitarnych widać prawdziwe.
                // Pinezka zostaje tylko wtedy, gdy mapa nie ma źródła do ich namalowania.
                let paintsMarkings = parent.settings.baseMap == .satellite || MapTilerEnvironmentStyle.configuredURL != nil
                for poi in mapRoadPOIs where !routePOIIDs.contains(poi.id) {
                    if paintsMarkings, poi.category == .pedestrianCrossings || poi.category == .speedBumps { continue }
                    guard MapDisplayPriorityEngine.showsRoadDetail(poi.category, zoom: map.zoomLevel,
                                                                   navigating: isNavigating) else { continue }
                    // Reject distant downloaded POIs before crossing into MapLibre's
                    // projection API. The screen-space pass below applies the exact margin.
                    guard poi.coordinate.latitude >= bounds.sw.latitude - latitudeMargin,
                          poi.coordinate.latitude <= bounds.ne.latitude + latitudeMargin else { continue }
                    if longitudeSpan > 0 && longitudeSpan < 180 {
                        guard poi.coordinate.longitude >= bounds.sw.longitude - longitudeMargin,
                              poi.coordinate.longitude <= bounds.ne.longitude + longitudeMargin else { continue }
                    }
                    events.append(TrafficMapEvent(poi))
                }
                let distance = isNavigating ? parent.state.progress?.traveledDistance : nil
                var incidents = shownIncidents
                if isNavigating, parent.settings.overlays.traffic, let distance,
                   let route = parent.state.route, parent.state.progress?.geometryRouteID == route.id,
                   let snapshot = parent.state.traffic {
                    incidents += RouteTrafficMonitor.flowNotices(in: snapshot, on: route).filter {
                        guard let along = $0.distanceAlongRoute else { return false }
                        return along >= distance && along <= distance + 12_000
                    }
                }
                for incident in incidents {
                    if let event = TrafficMapEvent(incident, navigating: isNavigating, routeDistance: distance) {
                        events.append(event)
                    }
                }
                events.append(contentsOf: shownRoadAlerts.map {
                    TrafficMapEvent($0, routeDistance: parent.state.roadAlertRouteDistance, navigating: isNavigating)
                })
                return events
            }
            let groups = clusteredTrafficEvents(events, on: map, isNavigating: isNavigating)
            let groupIDs = groups.map {
                $0.map { "\($0.id):\($0.presentation.colorHex):\($0.presentation.priority):\($0.compactIncident):\($0.presentation.roadSign?.hashValue ?? 0)" }
                    .sorted().joined(separator: ",")
            }
            var retainedPins = Dictionary(uniqueKeysWithValues: zip(shownTrafficEventGroupIDs, trafficEventPins))
            var addedPins: [MLNPointAnnotation] = []
            let pins = groupIDs.map { id in
                if let pin = retainedPins.removeValue(forKey: id) { return pin }
                let pin = MLNPointAnnotation()
                addedPins.append(pin)
                return pin
            }
            replacedMarkerCoordinates = retainedPins.values.map(\.coordinate)
            if !retainedPins.isEmpty { map.removeAnnotations(Array(retainedPins.values)) }
            // Publish the lookup before adding annotations: MapLibre can request views immediately.
            trafficEventPins = pins
            shownTrafficEventGroupIDs = groupIDs
            shownTrafficEventGroups = groups
            for (group, pin) in zip(groups, pins) {
                guard let coordinate = group.first?.coordinate else { continue }
                if pin.coordinate.latitude != coordinate.latitude || pin.coordinate.longitude != coordinate.longitude {
                    pin.coordinate = coordinate.cl
                }
                let title: String
                let subtitle: String
                if group.count == 1, let event = group.first {
                    title = event.title
                    subtitle = event.subtitle
                } else {
                    title = group.allSatisfy { $0.presentation.roadSign?.isRealSign == true }
                        ? "Znaki drogowe (\(group.count))"
                        : group.allSatisfy(\.isMapPOI) ? "Punkty drogowe (\(group.count))"
                        : "\(group.count) " + VoiceGuidancePhrases.plural(group.count, one: "zdarzenie drogowe",
                            few: "zdarzenia drogowe", many: "zdarzeń drogowych")
                    subtitle = trafficEventClusterSubtitle(group)
                }
                if pin.title != title { pin.title = title }
                if pin.subtitle != subtitle {
                    pin.subtitle = subtitle
                    if group.first?.compactIncident == true, let view = map.view(for: pin) {
                        view.accessibilityLabel = title
                        view.accessibilityValue = subtitle
                    }
                }
            }
            if !addedPins.isEmpty { map.addAnnotations(addedPins) }
        }

        private func clusteredTrafficEvents(
            _ events: [TrafficMapEvent],
            on map: MLNMapView,
            isNavigating: Bool
        ) -> [[TrafficMapEvent]] {
            if isNavigating {
                // Navigation resolves collisions by priority; browse retains expandable clusters.
                let sorted = events.sorted {
                    if $0.displayPriority != $1.displayPriority { return $0.displayPriority > $1.displayPriority }
                    return $0.id < $1.id
                }
                var occupied: [CGPoint] = []
                if let location = parent.state.location {
                    occupied.append(map.convert(location.coordinate.cl, toPointTo: map))
                }
                if let destination = parent.state.destination {
                    occupied.append(map.convert(destination.coordinate.cl, toPointTo: map))
                }
                if let maneuver = parent.state.progress?.nextManeuver,
                   let route = parent.state.route, route.coordinates.indices.contains(maneuver.shapeIndex) {
                    occupied.append(map.convert(route.coordinates[maneuver.shapeIndex].cl, toPointTo: map))
                }
                // A marker already on the map may come closer to another one before it gives way.
                // Without this margin it blinks whenever the camera moves by a few points.
                let presentedIDs = Set(shownTrafficEventGroups.joined().map(\.id))
                var visible: [[TrafficMapEvent]] = []
                for event in sorted {
                    let isPresented = presentedIDs.contains(event.id)
                    let area = map.bounds.insetBy(dx: isPresented ? -90 : -40, dy: isPresented ? -90 : -40)
                    let spacing: CGFloat = isPresented ? 30 : 44
                    let point = map.convert(event.coordinate.cl, toPointTo: map)
                    guard point.x.isFinite, point.y.isFinite, area.contains(point),
                          !occupied.contains(where: { hypot($0.x - point.x, $0.y - point.y) < spacing }) else { continue }
                    occupied.append(point)
                    visible.append([event])
                }
                return visible
            }
            // Zapas jest większy od znacznika, więc grupy układają się poza ekranem, a nie na jego brzegu.
            let visibleArea = map.bounds.insetBy(dx: -140, dy: -140)
            // Keep downloaded data, but group/display only points near the viewport.
            let visible = events.compactMap { event -> (event: TrafficMapEvent, point: CGPoint)? in
                let point = map.convert(event.coordinate.cl, toPointTo: map)
                guard point.x.isFinite, point.y.isFinite, visibleArea.contains(point) else { return nil }
                return (event, point)
            }.sorted {
                let left = $0.event, right = $1.event
                if left.displayPriority != right.displayPriority { return left.displayPriority > right.displayPriority }
                let prominence = (left.presentation.roadSign?.prominence ?? 0, right.presentation.roadSign?.prominence ?? 0)
                if prominence.0 != prominence.1 { return prominence.0 > prominence.1 }
                return left.id < right.id
            }
            let markers = visible.map {
                MapMarkerGrouping.Marker(point: $0.point, size: CGFloat($0.event.presentation.markerSize), family: $0.event.family)
            }
            return MapMarkerGrouping.groups(markers, overview: map.zoomLevel < 13.2).map { $0.map { visible[$0].event } }
        }

        private func trafficEventClusterSubtitle(_ group: [TrafficMapEvent]) -> String {
            // Grupa samych znaków wymienia ich nazwy, bo „Znaki drogowe” jest już w tytule.
            let signsOnly = group.allSatisfy { $0.presentation.roadSign?.isRealSign == true }
            var seen: Set<String> = []
            let labels = group.sorted { ($0.presentation.roadSign?.prominence ?? 0) > ($1.presentation.roadSign?.prominence ?? 0) }
                .map { signsOnly ? $0.title : $0.categoryLabel }.filter { seen.insert($0).inserted }
            return labels.prefix(3).joined(separator: " · ")
        }
        private func routeLinePresentation(for polyline: MLNPolyline,
                                           context: RouteLayerRenderContext) -> LineStyle? {
            if let style = routeLayerRenderer.presentation(for: polyline, context: context) { return style }
            if let line = accuracyHaloLine, line.polyline === polyline {
                return routeLayerRenderer.presentation(for: line, context: context)
            }
            if let line = trafficLines.first(where: { $0.polyline === polyline }) {
                return routeLayerRenderer.presentation(for: line, context: context)
            }
            return nil
        }

        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor {
            if let transitLine, transitLine === annotation {
                return self.color(hex: parent.transitLineColor ?? NaviAstraColorPalette.transitFallback,
                                  opacity: 0.9)
            }
            guard let line = annotation as? MLNPolyline else {
                return UIColor(naviHex: RouteColorPalette.activeLight)
            }
            let context = RouteLayerRenderContext(state: parent.state, settings: parent.settings,
                                                  colorScheme: mapColorScheme, previousStatus: lastStatus)
            guard let style = routeLinePresentation(for: line, context: context) else {
                return UIColor(naviHex: RouteColorPalette.activeLight)
            }
            return color(hex: style.hex, opacity: style.opacity)
        }

        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat {
            if let transitLine, transitLine === annotation { return 5 }
            let context = RouteLayerRenderContext(state: parent.state, settings: parent.settings,
                                                  colorScheme: mapColorScheme, previousStatus: lastStatus)
            return routeLinePresentation(for: annotation, context: context)?.width ?? 2
        }

        func stopMapDetailUpdates() {
            navigationStyle.suspendDetails()
            navigationStyle.stopSatelliteRecovery()
        }

        func stopDetailedRoadUpdates() {
            tilePrefetcher.stop()
            detailedRoadRenderer.stop()
        }

        func stopCyclingPathUpdates() {
            cyclingPathTask?.cancel()
            cyclingPathTask = nil
        }

        private func updateCyclingPaths(on map: MLNMapView) {
            guard styleIsReady, let style = map.style else { return }
            guard parent.settings.overlays.cycling else {
                stopCyclingPathUpdates()
                cyclingPathQueryID = nil
                cyclingPathLayer.clear(in: style)
                setCyclingPathStatus(.disabled)
                return
            }

            cyclingPathLayer.updateAppearance(in: style, dark: usesDarkMapAppearance)
            let visibleBounds = map.visibleCoordinateBounds
            let center = Coordinate(latitude: map.centerCoordinate.latitude,
                                    longitude: map.centerCoordinate.longitude)
            guard let query = OSMCyclingQuery.visible(
                center: center,
                latitudeDelta: visibleBounds.ne.latitude - visibleBounds.sw.latitude,
                longitudeDelta: visibleBounds.ne.longitude - visibleBounds.sw.longitude
            ) else {
                stopCyclingPathUpdates()
                cyclingPathQueryID = "zoomed-out"
                cyclingPathLayer.clear(in: style)
                setCyclingPathStatus(.zoomIn)
                return
            }
            guard cyclingPathQueryID != query.id else { return }

            cyclingPathQueryID = query.id
            cyclingPathTask?.cancel()
            // Dotychczasowe ścieżki zostają do czasu nadejścia nowych.
            setCyclingPathStatus(.loading)
            cyclingPathTask = Task { [weak self, weak map] in
                do {
                    try await Task.sleep(nanoseconds: 350_000_000)
                    let result = try await OSMCyclingPathProvider.shared.paths(in: query)
                    guard !Task.isCancelled, let self, let map,
                          self.cyclingPathQueryID == query.id,
                          self.parent.settings.overlays.cycling, let style = map.style else { return }
                    self.cyclingPathLayer.show(result.paths, in: style, dark: self.usesDarkMapAppearance)
                    self.setCyclingPathStatus(.loaded(count: result.paths.count,
                                                      truncated: result.truncated))
                } catch {
                    guard !Task.isCancelled, let self,
                          self.cyclingPathQueryID == query.id else { return }
                    self.setCyclingPathStatus(.unavailable)
                }
            }
        }

        private func setCyclingPathStatus(_ status: OSMCyclingPathsStatus) {
            guard cyclingPathStatus != status else { return }
            cyclingPathStatus = status
            parent.onCyclingPathsStatus(status)
        }

        func stopMapRoadPOIUpdates() {
            mapRoadPOITask?.cancel()
            mapRoadPOITask = nil
        }

        private func updateMapRoadPOIs(on map: MLNMapView) {
            let visibleBounds = map.visibleCoordinateBounds
            let center = Coordinate(latitude: map.centerCoordinate.latitude,
                                    longitude: map.centerCoordinate.longitude)
            guard let query = MapRoadPOIQuery.visible(
                center: center,
                latitudeDelta: visibleBounds.ne.latitude - visibleBounds.sw.latitude,
                longitudeDelta: visibleBounds.ne.longitude - visibleBounds.sw.longitude,
                categories: Set(parent.settings.roadPOICategories.filter {
                    MapDisplayPriorityEngine.showsRoadDetail($0, zoom: map.zoomLevel,
                        navigating: parent.state.status == .navigating || parent.state.status == .rerouting)
                })
            ) else {
                stopMapRoadPOIUpdates()
                setMapRoadPOIStatus(parent.settings.roadPOICategories.isEmpty ? .disabled : .zoomIn)
                guard mapRoadPOIQueryID != nil || !mapRoadPOIs.isEmpty else { return }
                mapRoadPOIQueryID = nil
                mapRoadPOIs = []
                scheduleTrafficAnnotationUpdate(on: map)
                return
            }
            guard mapRoadPOIQueryID != query.id ||
                    (mapRoadPOIRetryAfter ?? .distantFuture) <= .now
            else { return }

            let queryChanged = mapRoadPOIQueryID != query.id
            mapRoadPOIQueryID = query.id
            stopMapRoadPOIUpdates()
            if queryChanged {
                // Keep visible, eligible points while the replacement request is loading.
                mapRoadPOIs = mapRoadPOIs.filter { query.contains($0) }
            }
            setMapRoadPOIStatus(.loading)
            scheduleTrafficAnnotationUpdate(on: map)
            mapRoadPOITask = Task { [weak self, weak map] in
                do {
                    let result: MapRoadPOIResult
                    if let cached = await MapRoadPOIProvider.shared.cachedPoints(in: query) {
                        result = cached
                    } else {
                        try await Task.sleep(nanoseconds: 350_000_000)
                        try Task.checkCancellation()
                        result = try await MapRoadPOIProvider.shared.points(in: query)
                    }
                    guard !Task.isCancelled, let self, let map,
                          self.mapRoadPOIQueryID == query.id,
                          self.parent.settings.roadPOICategories.isSuperset(of: query.categories) else { return }
                    self.mapRoadPOIRetryAfter = nil
                    self.mapRoadPOIs = result.points
                    self.setMapRoadPOIStatus(result.unavailableSources.isEmpty
                        ? .loaded(count: result.points.count)
                        : .partial(count: result.points.count,
                                   message: "Niedostępne źródło: " + result.unavailableSources.joined(separator: ", ")))
                    self.scheduleTrafficAnnotationUpdate(on: map)
                    let refreshDelay: TimeInterval = result.unavailableSources.isEmpty ? 300 : 60
                    self.mapRoadPOIRetryAfter = Date().addingTimeInterval(refreshDelay)
                    do { try await Task.sleep(for: .seconds(refreshDelay)) }
                    catch { return }
                    guard !Task.isCancelled, self.mapRoadPOIQueryID == query.id else { return }
                    self.mapRoadPOITask = nil
                    self.updateMapRoadPOIs(on: map)
                } catch {
                    guard !Task.isCancelled, let self, let map,
                          self.mapRoadPOIQueryID == query.id else { return }
                    // A failed refresh must not remove previously downloaded points.
                    self.mapRoadPOIRetryAfter = Date().addingTimeInterval(30)
                    self.setMapRoadPOIStatus(.unavailable)
                    self.scheduleTrafficAnnotationUpdate(on: map)
                    do { try await Task.sleep(nanoseconds: 30_000_000_000) }
                    catch { return }
                    guard !Task.isCancelled, self.mapRoadPOIQueryID == query.id else { return }
                    self.mapRoadPOITask = nil
                    self.updateMapRoadPOIs(on: map)
                }
            }
        }

        private func setMapRoadPOIStatus(_ status: MapRoadPOIStatus) {
            guard mapRoadPOIStatus != status else { return }
            mapRoadPOIStatus = status
            parent.onRoadPOIStatus(status)
        }

        private func updateAccuracyHalo(on map: MLNMapView) {
            guard let location = parent.state.location,
                  Date().timeIntervalSince(location.timestamp) >= 0,
                  Date().timeIntervalSince(location.timestamp) < 20,
                  location.accuracy >= 15, location.accuracy <= 150 else {
                if let accuracyHaloLine { map.removeAnnotation(accuracyHaloLine.polyline) }
                accuracyHaloLine = nil
                accuracyHaloCenter = nil
                accuracyHaloRadius = nil
                return
            }

            if let accuracyHaloCenter, let accuracyHaloRadius,
               accuracyHaloCenter.distance(to: location.coordinate) < 8,
               abs(accuracyHaloRadius - location.accuracy) < 5 { return }

            if let accuracyHaloLine { map.removeAnnotation(accuracyHaloLine.polyline) }
            let coordinates = LocationAccuracyGeometry.circle(center: location.coordinate,
                                                              radiusMeters: location.accuracy)
            var points = coordinates.map(\.cl)
            let polyline = MLNPolyline(coordinates: &points, count: UInt(points.count))
            accuracyHaloLine = StyledLine(polyline: polyline, coordinates: coordinates, kind: .accuracy,
                                          routeID: nil, transitionFrom: nil, transitionStartedAt: nil)
            accuracyHaloCenter = location.coordinate
            accuracyHaloRadius = location.accuracy
            map.addAnnotation(polyline)
        }
        private func updateTrafficLine(on map: MLNMapView) {
            guard parent.settings.overlays.traffic, let flow = parent.state.traffic?.flow, flow.coordinates.count > 1 else {
                map.removeAnnotations(trafficLines.map(\.polyline))
                trafficLines = []
                trafficCoordinates = nil
                trafficColorHex = nil
                return
            }
            guard trafficCoordinates != flow.coordinates || trafficColorHex != flow.overlayColorHex else { return }
            map.removeAnnotations(trafficLines.map(\.polyline))
            let isPatterned = flow.roadClosure || flow.overlayColorHex == RouteColorPalette.trafficHeavy
            let paths = isPatterned
                ? RouteMapGeometry.dashedSegments(flow.coordinates, dashLength: 42, gapLength: 28)
                : [flow.coordinates]
            trafficLines = paths.compactMap { coordinates in
                guard coordinates.count > 1 else { return nil }
                var points = coordinates.map(\.cl)
                let polyline = MLNPolyline(coordinates: &points, count: UInt(points.count))
                return StyledLine(polyline: polyline, coordinates: coordinates, kind: .traffic, routeID: nil,
                                  transitionFrom: nil, transitionStartedAt: nil)
            }
            trafficCoordinates = flow.coordinates
            trafficColorHex = flow.overlayColorHex
            map.addAnnotations(trafficLines.map(\.polyline))
        }
        private func updateTrafficRasterLayer(on map: MLNMapView) {
            let flowTemplate = parent.colorScheme == .dark
                ? parent.state.trafficDarkTileURLTemplate
                : parent.state.trafficLightTileURLTemplate
            let isNavigating = parent.state.status == .navigating || parent.state.status == .rerouting
            let isVisible = parent.settings.overlays.traffic
            let requestedIncidentTemplate = parent.colorScheme == .dark
                ? parent.state.trafficDarkIncidentTileURLTemplate
                : parent.state.trafficLightIncidentTileURLTemplate
            let incidentTemplate = isNavigating ? nil : requestedIncidentTemplate
            let templateKey = "\(flowTemplate ?? "")|\(incidentTemplate ?? "")"
            guard templateKey != trafficRasterTemplate || isVisible != trafficRasterVisible else { return }
            guard let style = map.style else { return }

            let tileLayers = ["navi-astra-traffic-flow", "navi-astra-traffic-incidents"]
            for identifier in tileLayers {
                if let layer = style.layer(withIdentifier: identifier) { style.removeLayer(layer) }
                if let source = style.source(withIdentifier: identifier) { style.removeSource(source) }
            }
            trafficRasterTemplate = templateKey
            trafficRasterVisible = isVisible
            guard isVisible else { return }

            let tileSources: [(identifier: String, template: String?, opacity: Double)] = [
                ("navi-astra-traffic-flow", flowTemplate, 0.78),
                ("navi-astra-traffic-incidents", incidentTemplate, 0.88)
            ]
            for tile in tileSources {
                guard let template = tile.template else { continue }
                let source = MLNRasterTileSource(identifier: tile.identifier,
                                                 tileURLTemplates: [template],
                                                 options: [.tileSize: 256])
                let layer = MLNRasterStyleLayer(identifier: tile.identifier, source: source)
                layer.rasterOpacity = NSExpression(forConstantValue: tile.opacity)
                style.addSource(source)
                if let firstLabelLayer = style.layers.first(where: { $0 is MLNSymbolStyleLayer }) {
                    style.insertLayer(layer, below: firstLabelLayer)
                } else {
                    style.addLayer(layer)
                }
            }
        }

        private func updateClosurePin(on map: MLNMapView) {
            guard parent.settings.overlays.traffic, let flow = parent.state.traffic?.flow, flow.roadClosure, !flow.coordinates.isEmpty else {
                removeClosurePin(from: map)
                return
            }
            if closurePin == nil {
                let pin = MLNPointAnnotation()
                pin.title = "Droga zamknięta"
                pin.subtitle = "Zgłoszone zamknięcie odcinka drogi."
                closurePin = pin
                map.addAnnotation(pin)
            }
            closurePin?.coordinate = flow.coordinates[flow.coordinates.count / 2].cl
        }

        private func removeClosurePin(from map: MLNMapView) {
            if let closurePin { map.removeAnnotation(closurePin); self.closurePin = nil }
        }

        private var showsOnlyRouteEndpoints: Bool {
            parent.state.destination != nil && parent.state.status != .idle
        }
  private func color(hex: UInt32, opacity: CGFloat) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: opacity)
        }

    }
}
