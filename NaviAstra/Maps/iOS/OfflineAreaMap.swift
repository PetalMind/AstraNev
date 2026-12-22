#if os(iOS)
import MapLibre
import SwiftUI
import UIKit

struct OfflineAreaCameraRequest: Equatable {
    var id = UUID()
    let bounds: OfflineMapBounds
}

private final class OfflineAreaNativeMap: MLNMapView {
    var onLayout: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// Jedna ramka wyboru dla mapy, kamery i maski. Górny margines mieści pływające skróty.
enum OfflineAreaFrame {
    static let insets = UIEdgeInsets(top: 78, left: 28, bottom: 34, right: 28)
    static let minimumSize = CGSize(width: 80, height: 150)
    static func contains(_ size: CGSize) -> Bool {
        size.width > minimumSize.width && size.height > minimumSize.height
    }
}

/// A north-up map ensures the highlighted screen rectangle matches the downloaded bounds.
struct OfflineAreaMap: UIViewRepresentable {
    let cameraRequest: OfflineAreaCameraRequest
    let route: [Coordinate]
    let onSelection: (OfflineMapBounds?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = OfflineAreaNativeMap(frame: .zero, styleURL: MapResourceConfiguration.url)
        map.delegate = context.coordinator
        map.isRotateEnabled = false
        map.isPitchEnabled = false
        map.automaticallyAdjustsContentInset = false
        map.preferredFramesPerSecond = MLNMapViewPreferredFramesPerSecond(rawValue: 30)
        map.onLayout = { [weak map, weak coordinator = context.coordinator] in
            guard let map, let coordinator else { return }
            coordinator.applyCamera(on: map)
            coordinator.publishSelection(on: map)
        }
        let press = UILongPressGestureRecognizer(target: context.coordinator,
                                                action: #selector(Coordinator.dropPin(_:)))
        map.addGestureRecognizer(press)
        context.coordinator.map = map
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.applyCamera(on: map)
    }

    static func dismantleUIView(_ map: MLNMapView, coordinator: Coordinator) {
        map.delegate = nil
        (map as? OfflineAreaNativeMap)?.onLayout = nil
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var parent: OfflineAreaMap
        weak var map: MLNMapView?
        private var appliedRequest: UUID?
        private var lastSelection: OfflineMapBounds?
        private var selectionGeneration = 0
        private var pin: MLNPointAnnotation?

        init(_ parent: OfflineAreaMap) { self.parent = parent }

        func applyCamera(on map: MLNMapView) {
            guard OfflineAreaFrame.contains(map.bounds.size),
                  appliedRequest != parent.cameraRequest.id, parent.cameraRequest.bounds.isValid else { return }
            appliedRequest = parent.cameraRequest.id
            lastSelection = nil
            map.setVisibleCoordinateBounds(parent.cameraRequest.bounds.mapLibreBounds,
                edgePadding: UIEdgeInsets(top: OfflineAreaFrame.insets.top + 12, left: OfflineAreaFrame.insets.left + 12,
                                          bottom: OfflineAreaFrame.insets.bottom + 12, right: OfflineAreaFrame.insets.right + 12),
                animated: false,
                completionHandler: nil)
            publishSelection(on: map)
        }

        func publishSelection(on map: MLNMapView) {
            guard appliedRequest != nil, OfflineAreaFrame.contains(map.bounds.size) else { return }
            let rect = map.bounds.inset(by: OfflineAreaFrame.insets)
            let sw = map.convert(CGPoint(x: rect.minX, y: rect.maxY), toCoordinateFrom: map)
            let ne = map.convert(CGPoint(x: rect.maxX, y: rect.minY), toCoordinateFrom: map)
            let bounds = OfflineMapBounds(south: sw.latitude, west: sw.longitude, north: ne.latitude, east: ne.longitude)
            let selection = bounds.isValid ? bounds : nil
            guard selection != lastSelection else { return }
            lastSelection = selection
            selectionGeneration &+= 1
            let generation = selectionGeneration
            // Map callbacks also occur during SwiftUI layout; publish after that update finishes.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.selectionGeneration == generation else { return }
                self.parent.onSelection(selection)
            }
        }

        func mapViewRegionIsChanging(_ mapView: MLNMapView) { publishSelection(on: mapView) }
        func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) { publishSelection(on: mapView) }
        func mapViewDidBecomeIdle(_ mapView: MLNMapView) { publishSelection(on: mapView) }

        @objc func dropPin(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let map else { return }
            let coordinate = map.convert(gesture.location(in: map), toCoordinateFrom: map)
            if let pin { map.removeAnnotation(pin) }
            let marker = MLNPointAnnotation()
            marker.coordinate = coordinate
            marker.title = "Wybrane miejsce"
            pin = marker
            map.addAnnotation(marker)
            map.setCenter(coordinate, animated: true)
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            guard parent.route.count > 1 else { return }
            var points = parent.route.map(\.cl)
            let feature = MLNPolylineFeature(coordinates: &points, count: UInt(points.count))
            let source = MLNShapeSource(identifier: "offline-area-route-source", shape: feature, options: nil)
            style.addSource(source)
            let layer = MLNLineStyleLayer(identifier: "offline-area-route", source: source)
            layer.lineColor = NSExpression(forConstantValue: UIColor(naviHex: NaviAstraColorPalette.navigationActiveDay))
            layer.lineWidth = NSExpression(forConstantValue: 4)
            layer.lineCap = NSExpression(forConstantValue: "round")
            layer.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(layer)
        }
    }
}

struct OfflineAreaSelectionMask: View {
    var body: some View {
        GeometryReader { geometry in
            let rectangle = CGRect(origin: .zero, size: geometry.size).inset(by: OfflineAreaFrame.insets)
            let frame = Path(roundedRect: rectangle, cornerRadius: 8)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: geometry.size))
                path.addPath(frame)
            }
            .fill(.black.opacity(0.42), style: FillStyle(eoFill: true))
            frame.stroke(.white, lineWidth: 5)
            frame.stroke(Color.accentColor, lineWidth: 2.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
