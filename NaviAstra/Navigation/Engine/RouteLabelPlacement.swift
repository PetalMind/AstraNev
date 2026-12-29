import CoreGraphics
import Foundation

/// Miejsca, w których może stanąć etykieta wariantu, i fragment prowadzonej trasy obok nich.
nonisolated struct RouteLabelPath: Equatable, Sendable {
    /// Punkty na wariancie, od samego rozjazdu do powrotu na trasę. Im dalej, tym rzadziej.
    let branch: [Coordinate]
    let driven: [Coordinate]
}

/// Wybiera miejsce etykiety na widocznej części wariantu, żeby czas było widać już od rozjazdu.
nonisolated enum RouteLabelPlacement {
    /// Odległości od rozjazdu, gęste na początku. Wystarczają przy każdym powiększeniu mapy.
    static func offsets(through length: Double) -> [Double] {
        var result: [Double] = []
        var offset = 10.0
        while offset < length {
            result.append(offset)
            offset = max(offset + 10, offset * 1.2)
        }
        return result
    }

    static func frame(at point: CGPoint, size: CGSize) -> CGRect {
        CGRect(x: point.x - size.width / 2, y: point.y - 3 - size.height / 2, width: size.width, height: size.height)
    }

    /// Pierwsze miejsce za rozjazdem, w którym etykieta mieści się na ekranie i nie zasłania
    /// prowadzonej trasy. Gdy takiego nie ma, najlepsze z widocznych. `nil`, gdy wariantu nie widać.
    /// Dotychczasowe miejsce zostaje, dopóki jest dobre, więc etykieta nie skacze.
    static func index(branch: [CGPoint?], driven: [CGPoint?], size: CGSize, safe: CGRect,
                      occupied: [CGRect], current: Int?) -> Int? {
        let segments = zip(driven, driven.dropFirst()).compactMap { start, end -> (CGPoint, CGPoint)? in
            guard let start, let end else { return nil }
            return (start, end)
        }
        func score(_ index: Int) -> CGFloat? {
            guard branch.indices.contains(index), let point = branch[index] else { return nil }
            let frame = frame(at: point, size: size)
            guard safe.contains(frame), !occupied.contains(where: { $0.intersects(frame) }) else { return nil }
            // Tuż przy rozjeździe etykieta wyglądałaby jak opis prowadzonej trasy.
            guard clearance(of: point, from: segments, width: 1, height: 1) >= 10 else { return nil }
            return min(1, clearance(of: point, from: segments,
                                    width: size.width / 2 + 8, height: size.height / 2 + 8))
        }

        let currentScore = current.flatMap(score)
        if let currentScore, currentScore >= 0.8 { return current }
        var best: (index: Int, score: CGFloat)?
        for index in branch.indices {
            guard let score = score(index) else { continue }
            if score >= 1 { return index }
            if score > (best?.score ?? -1) { best = (index, score) }
        }
        if let currentScore, let best, best.score < currentScore + 0.15 { return current }
        return best?.index
    }

    /// Odległość od trasy mierzona w połowach etykiety: od 1 w górę etykieta nie dotyka linii.
    private static func clearance(of point: CGPoint, from segments: [(CGPoint, CGPoint)],
                                  width: CGFloat, height: CGFloat) -> CGFloat {
        segments.map { start, end in
            let startX = (start.x - point.x) / width, startY = (start.y - point.y) / height
            let dx = (end.x - start.x) / width, dy = (end.y - start.y) / height
            let length = dx * dx + dy * dy
            let fraction = length > 0 ? max(0, min(1, -(startX * dx + startY * dy) / length)) : 0
            return hypot(startX + fraction * dx, startY + fraction * dy)
        }.min() ?? .infinity
    }
}
