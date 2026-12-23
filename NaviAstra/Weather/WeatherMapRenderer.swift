import MapLibre
import UIKit

@MainActor final class WeatherMapRenderer {
    private var lastSamples: [RouteWeatherSample] = []

    func update(map: MLNMapView, configuration: WeatherVisualConfiguration, samples: [RouteWeatherSample]) {
        guard let style = map.style else { return }
        let tintID = "naviastra-weather-atmosphere"
        let tint: MLNBackgroundStyleLayer
        if let existing = style.layer(withIdentifier: tintID) as? MLNBackgroundStyleLayer { tint = existing }
        else {
            tint = MLNBackgroundStyleLayer(identifier: tintID)
            insert(tint, into: style)
        }
        tint.backgroundColor = NSExpression(forConstantValue: color(configuration.tintHex))
        tint.backgroundOpacity = NSExpression(forConstantValue: configuration.tintOpacity)
        let sourceID = "naviastra-weather-route-source"
        let layerID = "naviastra-weather-route"
        guard samples != lastSamples || style.source(withIdentifier: sourceID) == nil
                || style.layer(withIdentifier: layerID) == nil else { return }
        let source: MLNShapeSource
        if let existing = style.source(withIdentifier: sourceID) as? MLNShapeSource { source = existing }
        else {
            source = MLNShapeSource(identifier: sourceID, shape: nil, options: nil)
            style.addSource(source)
        }
        let features: [MLNPolylineFeature] = samples.filter { $0.coordinates.count > 1 }.map { sample in
            var coordinates = sample.coordinates.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            let feature = MLNPolylineFeature(coordinates: &coordinates, count: UInt(coordinates.count))
            feature.attributes = ["color": String(format: "#%06X", sample.weather.condition.colorHex)]
            return feature
        }
        source.shape = MLNShapeCollectionFeature(shapes: features)
        lastSamples = samples
        if style.layer(withIdentifier: layerID) == nil {
            let layer = MLNLineStyleLayer(identifier: layerID, source: source)
            layer.lineColor = NSExpression(mglJSONObject: ["to-color", ["get", "color"]])
            layer.lineOpacity = NSExpression(forConstantValue: 0.16)
            layer.lineWidth = NSExpression(forConstantValue: 18)
            layer.lineBlur = NSExpression(forConstantValue: 4)
            layer.lineCap = NSExpression(forConstantValue: "round")
            insert(layer, into: style)
        }
    }
    private func insert(_ layer: MLNStyleLayer, into style: MLNStyle) {
        if let anchor = style.layers.first(where: {
            $0 is MLNSymbolStyleLayer || $0.identifier.hasPrefix("naviastra-active-route")
        }) { style.insertLayer(layer, below: anchor) } else { style.addLayer(layer) }
    }
    private func color(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
