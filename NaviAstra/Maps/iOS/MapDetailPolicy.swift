import MapLibre
import UIKit

/// Shared screen-space rules. A high camera zoom alone does not make the far
/// side of a tilted map suitable for small geometry.
@MainActor
enum MapDetailPolicy {
    static var constrained: Bool {
        let process = ProcessInfo.processInfo
        return process.isLowPowerModeEnabled || process.thermalState == .serious || process.thermalState == .critical
    }
    static var refreshInterval: TimeInterval { constrained ? 0.7 : 0.35 }
    /// Próg pojedynczego renderera. Odstęp pilnuje wspólna kolejka, a zapas chroni przed
    /// opuszczeniem całego przebiegu, gdy jego etap wypadnie o kilka milisekund wcześniej.
    static var stageInterval: TimeInterval { refreshInterval * 0.8 }
    static let retention: TimeInterval = 15

    /// Zmienia się, gdy nowe dane mogły dotrzeć na mapę: kafel, jezdnie, przejścia, modele.
    private(set) static var contentRevision = 0
    static func contentChanged() { contentRevision &+= 1 }

    /// Tożsamość obrysu niezależna od kolejności punktów i od kafla, z którego pochodzi.
    /// Sumy skrótów zastępują napis ze wszystkich współrzędnych, liczony wcześniej dla
    /// każdego budynku przy każdym odświeżeniu.
    static func outlineKey(_ polygon: MLNPolygon) -> String {
        var sum: UInt64 = 0, mix: UInt64 = 0
        for index in 0..<Int(polygon.pointCount) {
            let point = polygon.coordinates[index]
            var hash = point.latitude.bitPattern &* 0x9E37_79B9_7F4A_7C15
            hash = (hash << 27 | hash >> 37) ^ point.longitude.bitPattern
            hash = (hash ^ hash >> 30) &* 0xBF58_476D_1CE4_E5B9
            hash = (hash ^ hash >> 27) &* 0x94D0_49BB_1331_11EB
            hash ^= hash >> 31
            sum &+= hash
            mix &+= (hash << 32 | hash >> 32) &* hash
        }
        return "\(polygon.pointCount):\(String(sum, radix: 36)):\(String(mix, radix: 36))"
    }

    static func smooth(_ value: Double, from start: Double, to end: Double) -> Double {
        let t = max(0, min(1, (value - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    static func projectedSpan(at coordinate: CLLocationCoordinate2D, meters: Double, on map: MLNMapView) -> Double {
        let dy = meters / 111_320 / 2
        let dx = dy / max(0.1, cos(coordinate.latitude * .pi / 180))
        let west = map.convert(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude - dx), toPointTo: map)
        let east = map.convert(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude + dx), toPointTo: map)
        let south = map.convert(CLLocationCoordinate2D(latitude: coordinate.latitude - dy, longitude: coordinate.longitude), toPointTo: map)
        let north = map.convert(CLLocationCoordinate2D(latitude: coordinate.latitude + dy, longitude: coordinate.longitude), toPointTo: map)
        let horizontal = hypot(east.x - west.x, east.y - west.y)
        let vertical = hypot(north.x - south.x, north.y - south.y)
        let span = sqrt(horizontal * vertical)
        return span.isFinite ? Double(span) : 0
    }

    static func viewportKey(on map: MLNMapView) -> String {
        let c = map.centerCoordinate
        return "\(Int(c.latitude * 10_000)):\(Int(c.longitude * 10_000)):\(Int(map.zoomLevel * 4)):\(Int(map.camera.pitch / 5)):\(Int(map.camera.heading / 10)):\(map.bounds.size):\(map.contentInset)"
    }

    /// Obszar odczytu budynków i modeli. Boki i dół mają zapas, więc przesuwana mapa nie
    /// odsłania pustego brzegu. Góra go nie potrzebuje: przy pochyleniu to już horyzont.
    static func reach(of area: CGRect) -> CGRect {
        let side = min(110, area.width * 0.24), bottom = min(110, area.height * 0.14)
        return CGRect(x: area.minX - side, y: area.minY, width: area.width + side * 2, height: area.height + bottom)
    }

    static func contains(_ coordinate: CLLocationCoordinate2D, on map: MLNMapView, margin: CGFloat = 128) -> Bool {
        let point = map.convert(coordinate, toPointTo: map)
        return point.x.isFinite && point.y.isFinite && map.bounds.insetBy(dx: -margin, dy: -margin).contains(point)
    }
}

/// Missing tiles are not evidence that a previously observed object disappeared.
/// Retain observations briefly, bounded by the current viewport and a hard budget.
@MainActor
final class MapDetailObservations<Value> {
    private struct Entry { let value: Value; let coordinate: CLLocationCoordinate2D; let seen: Date }
    private var entries: [String: Entry] = [:]

    func reset() { entries.removeAll() }

    func value(for key: String) -> Value? { entries[key]?.value }

    func remove(keys: Set<String>) {
        for key in keys { entries.removeValue(forKey: key) }
    }

    func merge(_ values: [(String, Value, CLLocationCoordinate2D)], on map: MLNMapView, limit: Int) -> [String: Value] {
        let now = Date()
        for (key, value, coordinate) in values { entries[key] = Entry(value: value, coordinate: coordinate, seen: now) }
        entries = entries.filter {
            now.timeIntervalSince($0.value.seen) < MapDetailPolicy.retention
                && MapDetailPolicy.contains($0.value.coordinate, on: map, margin: 256)
        }
        if entries.count > limit {
            // Bliższe mają pierwszeństwo. Kolejność według czasu odczytu była przypadkowa, więc przy
            // gęstej zabudowie te same obiekty na przemian znikały i wracały.
            let center = map.centerCoordinate, scale = cos(center.latitude * .pi / 180)
            let ranked = entries.map { key, entry -> (String, Double) in
                let dy = entry.coordinate.latitude - center.latitude
                let dx = (entry.coordinate.longitude - center.longitude) * scale
                return (key, dx * dx + dy * dy)
            }
            let keep = Set(ranked.sorted { $0.1 < $1.1 }.prefix(limit).map(\.0))
            entries = entries.filter { keep.contains($0.key) }
        }
        return entries.mapValues(\.value)
    }
}
