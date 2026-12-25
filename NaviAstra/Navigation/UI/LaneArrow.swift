import Foundation

/// Kierunek namalowany na pasie, odczytany z opisu silnika trasowania.
nonisolated enum LaneRoadDirection: String, Hashable, Sendable, CaseIterable {
    case through, left, right, slightLeft, slightRight, sharpLeft, sharpRight
    case reverseLeft, reverseRight, mergeLeft, mergeRight, unknown

    init(_ indication: String) {
        let value = indication.lowercased().replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        if value.contains("uturn") || value.contains("u_turn") || value.contains("reverse") {
            self = value.contains("right") ? .reverseRight : .reverseLeft
        } else if value.contains("merge") {
            self = value.contains("left") ? .mergeLeft : value.contains("right") ? .mergeRight : .unknown
        } else if value.contains("left") {
            self = value.contains("sharp") ? .sharpLeft : value.contains("slight") ? .slightLeft : .left
        } else if value.contains("right") {
            self = value.contains("sharp") ? .sharpRight : value.contains("slight") ? .slightRight : .right
        } else if value.contains("through") || value.contains("straight") {
            self = .through
        } else {
            self = .unknown
        }
    }

    var label: String {
        switch self {
        case .through: "prosto"
        case .left: "w lewo"
        case .right: "w prawo"
        case .slightLeft: "lekko w lewo"
        case .slightRight: "lekko w prawo"
        case .sharpLeft: "ostro w lewo"
        case .sharpRight: "ostro w prawo"
        case .reverseLeft: "zawracanie w lewo"
        case .reverseRight: "zawracanie w prawo"
        case .mergeLeft: "włączenie w lewo"
        case .mergeRight: "włączenie w prawo"
        case .unknown: "kierunek nieokreślony"
        }
    }

    /// −1 w lewo, 1 w prawo, 0 na wprost.
    var side: CGFloat {
        switch self {
        case .left, .slightLeft, .sharpLeft, .reverseLeft, .mergeLeft: -1
        case .right, .slightRight, .sharpRight, .reverseRight, .mergeRight: 1
        case .through, .unknown: 0
        }
    }
}

/// Kształt strzałki na pasie: trzon rysowany linią i wypełniony grot.
/// Kilka strzałek na jednym pasie ma wspólny początek trzonu.
nonisolated struct LaneArrow: Sendable {
    enum Step: Sendable {
        case line(CGPoint)
        case curve(CGPoint, control: CGPoint)
    }
    let start: CGPoint
    let steps: [Step]
    let head: [CGPoint]
    let lineWidth: CGFloat

    /// `shared`, gdy na pasie są też inne kierunki i trzon musi zostać w osi pasa.
    init(_ direction: LaneRoadDirection, in rect: CGRect, shared: Bool) {
        let side = direction.side
        // Samotna strzałka w bok jest wyśrodkowana razem z grotem.
        let shift = shared ? 0 : -side * (direction == .slightLeft || direction == .slightRight ? 0.12 : 0.2)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * (0.5 + shift + x), y: rect.minY + rect.height * y)
        }
        let width = min(rect.width * 0.15, rect.height * (shared ? 0.11 : 0.13))
        let headLength = width * 2, headHalf = width * 1.55
        func arrowHead(tip: CGPoint, along dx: CGFloat, _ dy: CGFloat) -> (base: CGPoint, points: [CGPoint]) {
            let length = max(0.001, (dx * dx + dy * dy).squareRoot())
            let ux = dx / length, uy = dy / length
            let base = CGPoint(x: tip.x - ux * headLength, y: tip.y - uy * headLength)
            return (CGPoint(x: base.x + ux * width * 0.3, y: base.y + uy * width * 0.3),
                    [tip, CGPoint(x: base.x - uy * headHalf, y: base.y + ux * headHalf),
                     CGPoint(x: base.x + uy * headHalf, y: base.y - ux * headHalf)])
        }
        lineWidth = width
        start = point(0, 0.97)
        switch direction {
        case .unknown:
            steps = [.line(point(0, 0.35))]
            head = []
        case .through:
            let end = arrowHead(tip: point(0, 0.03), along: 0, -1)
            steps = [.line(end.base)]
            head = end.points
        case .slightLeft, .slightRight, .mergeLeft, .mergeRight:
            // Obok innego kierunku odnoga zaczyna się niżej i odchodzi dalej, żeby groty się nie zlały.
            let tip = shared ? point(side * 0.5, 0.26) : point(side * 0.36, 0.08)
            let end = arrowHead(tip: tip, along: side * rect.width * 0.36, -rect.height * 0.36)
            steps = [.line(point(0, shared ? 0.84 : 0.66)), .curve(end.base, control: point(0, shared ? 0.64 : 0.46))]
            head = end.points
        case .left, .right:
            let end = arrowHead(tip: point(side * (shared ? 0.52 : 0.48), shared ? 0.52 : 0.34), along: side, 0)
            steps = [.line(point(0, shared ? 0.72 : 0.55)), .curve(CGPoint(x: point(side * 0.16, 0).x, y: end.base.y),
                                                  control: CGPoint(x: point(0, 0).x, y: end.base.y)), .line(end.base)]
            head = end.points
        case .sharpLeft, .sharpRight:
            let bend = point(0, 0.2), tip = point(side * 0.46, 0.66)
            let end = arrowHead(tip: tip, along: tip.x - bend.x, tip.y - bend.y)
            steps = [.line(bend), .line(end.base)]
            head = end.points
        case .reverseLeft, .reverseRight:
            let top = shared ? 0.66 : 0.1, bend = shared ? 0.8 : 0.32, reach = shared ? 0.38 : 0.42
            let end = arrowHead(tip: point(side * reach, shared ? 1.04 : 0.72), along: 0, 1)
            steps = [.line(point(0, bend)),
                     .curve(point(side * reach / 2, top), control: point(0, top)),
                     .curve(point(side * reach, bend), control: point(side * reach, top)), .line(end.base)]
            head = end.points
        }
    }
}
