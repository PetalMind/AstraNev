import Foundation

/// Kadr, który mieści wskazane punkty w niezasłoniętej części mapy. Liczy środek
/// i zoom naraz, więc mapa może dojechać do podglądu jednym ruchem.
struct RouteOverviewFit: Equatable {
    let center: Coordinate
    let zoom: Double

    /// Świat MapLibre ma 512 punktów przy zoomie 0, a stałe pole widzenia
    /// 36,87° stawia kamerę 1,5 wysokości widoku od mapy.
    private static let worldSize = 512.0
    private static let cameraDistanceInViewportHeights = 1.5

    init?(_ points: [Coordinate], bearing: Double, pitch: Double, padding: CameraPadding,
          width: Double, height: Double, maximumZoom: Double = 17) {
        let availableWidth = width - padding.left - padding.right
        let availableHeight = height - padding.top - padding.bottom
        guard let reference = points.first, bearing.isFinite, pitch.isFinite,
              availableWidth > 1, availableHeight > 1 else { return nil }
        let heading = bearing * .pi / 180
        let origin = Self.project(reference)
        var minimum = (right: Double.infinity, up: Double.infinity)
        var maximum = (right: -Double.infinity, up: -Double.infinity)
        for point in points {
            let projected = Self.project(point)
            // Najkrótsza droga przez południk 180°.
            let east = (projected.x - origin.x + 1.5 * Self.worldSize)
                .truncatingRemainder(dividingBy: Self.worldSize) - 0.5 * Self.worldSize
            let north = origin.y - projected.y
            let right = east * cos(heading) - north * sin(heading)
            let up = north * cos(heading) + east * sin(heading)
            minimum = (min(minimum.right, right), min(minimum.up, up))
            maximum = (max(maximum.right, right), max(maximum.up, up))
        }
        let spanRight = max(maximum.right - minimum.right, 1e-9)
        let spanUp = max(maximum.up - minimum.up, 1e-9)
        guard spanRight.isFinite, spanUp.isFinite else { return nil }

        // Pochylenie skraca dalszą część trasy i rozszerza bliższą. Równe marginesy
        // nad i pod trasą wyznaczają położenie środka dla każdej skali.
        let tilt = min(60, max(0, pitch)) * .pi / 180
        let distance = height * Self.cameraDistanceInViewportHeights
        func layout(_ scale: Double) -> (centerUp: Double, fits: Bool) {
            let length = spanUp * scale
            func screen(_ forward: Double) -> Double {
                let depth = distance + forward * sin(tilt)
                return depth > 1 ? forward * cos(tilt) * distance / depth : -.infinity
            }
            var low = 0.0, high = length
            for _ in 0..<30 {
                let below = (low + high) / 2
                if screen(length - below) + screen(-below) > 0 { low = below } else { high = below }
            }
            let below = (low + high) / 2
            let nearDepth = distance - below * sin(tilt)
            guard nearDepth > 1 else { return (minimum.up + below / scale, false) }
            let screenHeight = screen(length - below) - screen(-below)
            let screenWidth = spanRight * scale * distance / nearDepth
            return (minimum.up + below / scale,
                    screenHeight <= availableHeight && screenWidth <= availableWidth)
        }
        var low = 0.0, high = max(0, maximumZoom)
        if !layout(pow(2, high)).fits {
            for _ in 0..<30 {
                let middle = (low + high) / 2
                if layout(pow(2, middle)).fits { low = middle } else { high = middle }
            }
        } else {
            low = high
        }
        let up = layout(pow(2, low)).centerUp
        let right = (minimum.right + maximum.right) / 2
        let east = right * cos(heading) + up * sin(heading)
        let north = up * cos(heading) - right * sin(heading)
        center = Self.unproject(x: origin.x + east, y: origin.y - north)
        zoom = low
    }

    /// Czas przejazdu kamery rośnie z drogą na ekranie, ale nigdy się nie dłuży.
    static func travelDuration(from start: Coordinate, zoom startZoom: Double,
                               to end: Coordinate, zoom endZoom: Double,
                               viewportSide: Double) -> TimeInterval {
        let first = project(start), last = project(end)
        let across = abs(last.x - first.x)
        let pixels = hypot(min(across, worldSize - across), last.y - first.y)
            * pow(2, min(startZoom, endZoom))
        let screens = pixels / max(1, viewportSide)
        let duration = 0.45 + 0.15 * log2(1 + screens) + 0.08 * abs(endZoom - startZoom)
        return duration.isFinite ? min(1.1, max(0.45, duration)) : 0.45
    }

    private static func project(_ coordinate: Coordinate) -> (x: Double, y: Double) {
        let latitude = min(85.051, max(-85.051, coordinate.latitude)) * .pi / 180
        return (worldSize * (coordinate.longitude + 180) / 360,
                worldSize * (0.5 - log(tan(.pi / 4 + latitude / 2)) / (2 * .pi)))
    }

    private static func unproject(x: Double, y: Double) -> Coordinate {
        let wrapped = (x.truncatingRemainder(dividingBy: worldSize) + worldSize)
            .truncatingRemainder(dividingBy: worldSize)
        return Coordinate(latitude: atan(sinh(.pi * (1 - 2 * y / worldSize))) * 180 / .pi,
                          longitude: wrapped / worldSize * 360 - 180)
    }
}
