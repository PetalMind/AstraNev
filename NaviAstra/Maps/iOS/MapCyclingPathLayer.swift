import MapLibre
import UIKit

/// Ścieżki rowerowe jako jedno źródło i jedna warstwa. Osobna adnotacja każdej ścieżki
/// tworzyła w MapLibre osobną warstwę, a w mieście bywają ich setki.
@MainActor
final class MapCyclingPathLayer {
    private static let id = "naviastra-cycling-paths"
    private var dark: Bool?

    func reset() { dark = nil }

    func show(_ paths: [OSMCyclingPath], in style: MLNStyle, dark: Bool) {
        let lines = paths.filter { $0.coordinates.count > 1 }.map { path in
            var points = path.coordinates.map(\.cl)
            return MLNPolylineFeature(coordinates: &points, count: UInt(points.count))
        }
        source(in: style).shape = MLNShapeCollectionFeature(shapes: lines)
        updateAppearance(in: style, dark: dark)
    }

    func clear(in style: MLNStyle) {
        guard let source = style.source(withIdentifier: Self.id) as? MLNShapeSource, source.shape != nil else { return }
        source.shape = nil
    }

    func updateAppearance(in style: MLNStyle, dark: Bool) {
        guard self.dark != dark, let layer = style.layer(withIdentifier: Self.id) as? MLNLineStyleLayer else { return }
        self.dark = dark
        layer.lineColor = NSExpression(forConstantValue: UIColor(naviHex: dark
            ? NaviAstraColorPalette.cyclingRouteNight : NaviAstraColorPalette.cyclingRouteDay))
    }

    private func source(in style: MLNStyle) -> MLNShapeSource {
        if let source = style.source(withIdentifier: Self.id) as? MLNShapeSource { return source }
        let source = MLNShapeSource(identifier: Self.id, shape: nil, options: [.maximumZoomLevel: 18, .buffer: 64])
        style.addSource(source)
        let layer = MLNLineStyleLayer(identifier: Self.id, source: source)
        layer.lineCap = NSExpression(forConstantValue: "round")
        layer.lineJoin = NSExpression(forConstantValue: "round")
        layer.lineOpacity = NSExpression(forConstantValue: 0.92)
        layer.lineWidth = NSExpression(mglJSONObject: ["interpolate", ["linear"], ["zoom"], 11, 2, 14, 3.5, 18, 5])
        // Nad budynkami, ale pod nazwami i trasą.
        if let ground = style.layer(withIdentifier: MapOverlayDepthLayer.layerID) {
            style.insertLayer(layer, above: ground)
        } else if let label = style.layers.first(where: { $0 is MLNSymbolStyleLayer }) {
            style.insertLayer(layer, below: label)
        } else {
            style.addLayer(layer)
        }
        dark = nil
        return source
    }
}
