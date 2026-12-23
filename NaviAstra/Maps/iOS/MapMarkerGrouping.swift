#if os(iOS)
import CoreGraphics
import Foundation

/// Znaczniki dróg łączą się dopiero wtedy, gdy ich tarcze naprawdę by się zasłaniały.
/// Grupę wyznacza najważniejszy znacznik i on wskazuje miejsce na mapie, dlatego szereg
/// znaków wzdłuż ulicy nie zlewa się w jedną grupę stojącą pośrodku niczego.
nonisolated enum MapMarkerGrouping {
    /// Fotoradar nie może zniknąć pod licznikiem znaków, a wypadek pod przejściem dla pieszych.
    enum Family { case incident, camera, roadDetail }

    struct Marker {
        let point: CGPoint
        let size: CGFloat
        let family: Family
    }

    private static let overviewDistance: CGFloat = 44
    private static let gap: CGFloat = 8

    /// Znaczniki muszą być ułożone od najważniejszego. Pierwszy indeks grupy jest jej miejscem.
    /// W przeglądzie z daleka `overview` łączy wszystkie rodzaje.
    static func groups(_ markers: [Marker], overview: Bool) -> [[Int]] {
        guard let largest = markers.map(\.size).max() else { return [] }
        let reach = max(overviewDistance, largest + gap)
        struct Cell: Hashable { let x, y: Int }
        func cell(_ point: CGPoint) -> Cell {
            Cell(x: Int((point.x / reach).rounded(.down)), y: Int((point.y / reach).rounded(.down)))
        }
        var groups: [[Int]] = []
        var grid: [Cell: [Int]] = [:]
        for (index, marker) in markers.enumerated() {
            let center = cell(marker.point)
            var nearest: (group: Int, distance: CGFloat)?
            for x in center.x - 1...center.x + 1 {
                for y in center.y - 1...center.y + 1 {
                    for group in grid[Cell(x: x, y: y)] ?? [] {
                        let anchor = markers[groups[group][0]]
                        guard overview || anchor.family == marker.family else { continue }
                        let distance = hypot(anchor.point.x - marker.point.x, anchor.point.y - marker.point.y)
                        let limit = overview ? overviewDistance : (anchor.size + marker.size) / 2 + gap
                        if distance < limit, distance < nearest?.distance ?? .infinity { nearest = (group, distance) }
                    }
                }
            }
            if let nearest {
                groups[nearest.group].append(index)
            } else {
                grid[center, default: []].append(groups.count)
                groups.append([index])
            }
        }
        return groups
    }
}
#endif
