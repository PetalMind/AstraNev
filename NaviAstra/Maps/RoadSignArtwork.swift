import Foundation
import CoreGraphics

/// Rysunek polskiego znaku opisany figurami na polu 100 × 100. Z jednego opisu korzystają
/// mapa, tarcze 3D i ostrzeżenia podczas jazdy, więc znak wszędzie wygląda tak samo.
/// Piktogramy są uproszczone, aby pozostały czytelne przy szerokości 24–30 punktów.
nonisolated struct RoadSignArtwork {
    enum Form {
        case polygon([CGPoint], radius: CGFloat)
        case circle(CGPoint, CGFloat)
        case ring(CGPoint, CGFloat, width: CGFloat)
        case line([CGPoint], width: CGFloat, round: Bool)
        /// Napis mieści się w podanej wysokości i szerokości; `center` wskazuje środek cyfr.
        case text(String, center: CGPoint, height: CGFloat, maxWidth: CGFloat)
    }

    struct Mark {
        let form: Form
        let color: UInt32
    }

    static let red = NaviAstraColorPalette.roadSignRed
    static let yellow: UInt32 = 0xFDBE0B
    static let blue: UInt32 = 0x0B3F9E
    static let ink: UInt32 = 0x14181C
    static let gray: UInt32 = 0x9AA0A6
    static let white: UInt32 = 0xFFFFFF

    private(set) var marks: [Mark] = []
    private static let middle = CGPoint(x: 50, y: 50)

    init(_ symbol: RoadSignSymbol) {
        switch symbol {
        case .stop: stop()
        case .giveWay: triangle(inverted: true)
        case .noEntry:
            circle(Self.middle, 50, Self.white)
            circle(Self.middle, 47.5, Self.red)
            rect(14, 40, 86, 60, 1, Self.white)
        case .noTraffic: prohibition()
        case .noMotorVehicles:
            prohibition()
            car(CGRect(x: 28, y: 30, width: 44, height: 40), Self.ink, on: Self.white)
        case let .noTrucks(value):
            prohibition()
            truck(scale: value == nil ? 1 : 0.82, dy: value == nil ? 0 : -9)
            if let value { text(value, 50, 68, 17, 48, Self.ink) }
        case let .weightLimit(value):
            prohibition()
            text(value ?? "t", 50, 50, value == nil ? 36 : 31, 66, Self.ink)
        case let .heightLimit(value):
            prohibition()
            polygon([(41, 14.5), (59, 14.5), (50, 28)], 0, Self.ink)
            polygon([(41, 85.5), (59, 85.5), (50, 72)], 0, Self.ink)
            text(value ?? "m", 50, 50, 26, 68, Self.ink)
        case let .noTurn(turn): noTurn(turn)
        case .noOvertaking:
            prohibition()
            car(CGRect(x: 16.5, y: 38, width: 30, height: 27), Self.red, on: Self.white)
            car(CGRect(x: 53.5, y: 38, width: 30, height: 27), Self.ink, on: Self.white)
        case .noOvertakingEnd:
            endDisc {
                $0.car(CGRect(x: 10, y: 37, width: 28, height: 25), Self.gray, on: Self.white)
                $0.car(CGRect(x: 62, y: 37, width: 28, height: 25), Self.gray, on: Self.white)
            }
        case let .speedLimit(value):
            prohibition()
            if let value { text(String(value), 50, 50, value >= 100 ? 33 : 41, 64, Self.ink) }
        case let .speedLimitEnd(value):
            endDisc {
                // Cyfry stoją po obu stronach pasa, tak jak na prawdziwym znaku.
                guard let value else { return }
                let digits = String(value)
                $0.text(String(digits.prefix(1)), 24, 50, 38, 26, Self.gray)
                $0.text(String(digits.dropFirst()), 75, 50, 38, digits.count > 2 ? 38 : 26, Self.gray)
            }
        case .restrictionsEnd: endDisc { _ in }
        case .noParking:
            prohibition(field: Self.blue)
            line([(23, 23), (77, 77)], 8, Self.red)
        case .noStopping:
            prohibition(field: Self.blue)
            line([(23, 23), (77, 77)], 8, Self.red)
            line([(77, 23), (23, 77)], 8, Self.red)
        case let .speedZone(value, isEnd):
            plate(CGRect(x: 1, y: 1, width: 98, height: 98), fill: Self.white, edge: Self.ink)
            let color = isEnd ? Self.gray : Self.red
            marks.append(Mark(form: .ring(Self.middle, 34.5, width: 8), color: color))
            if let value { text(String(value), 50, 50, value >= 100 ? 24 : 31, 48, isEnd ? Self.gray : Self.ink) }
            if isEnd { band(CGRect(x: 3.5, y: 3.5, width: 93, height: 93), 12, Self.ink) }
        case let .residentialZone(isEnd): residentialZone(isEnd: isEnd)
        case let .builtUpArea(isEnd): builtUpArea(isEnd: isEnd)
        case .railwayCrossing(let gated):
            triangle()
            gated ? fence() : locomotive()
        case .railwayCrossbuck: crossbuck()
        case let .mandatory(direction): mandatory(direction)
        case .roundabout: roundabout()
        case .cycleway:
            mandatoryDisc()
            bicycle(CGRect(x: 19, y: 28, width: 62, height: 40), Self.white, rider: false)
        case .footway:
            mandatoryDisc()
            person(CGRect(x: 28, y: 17, width: 44, height: 64), Self.white)
        case let .priorityRoad(isEnd): priorityRoad(isEnd: isEnd)
        case .oneWay:
            information()
            polygon([(50, 12), (76, 48), (59, 48), (59, 88), (41, 88), (41, 48), (24, 48)], 0, Self.white)
        case .deadEnd:
            information()
            line([(50, 86), (50, 38)], 17, Self.white)
            line([(24, 29), (76, 29)], 17, Self.red)
        case .pedestrianCrossing:
            information()
            polygon([(50, 10), (93, 84), (7, 84)], 2, Self.white)
            person(CGRect(x: 32, y: 31, width: 36, height: 48), Self.ink)
        case .busStop:
            information()
            bus(CGRect(x: 25, y: 20, width: 50, height: 60), Self.white, on: Self.blue)
        case .tramStop:
            information()
            tram(CGRect(x: 28, y: 13, width: 44, height: 74), Self.white, on: Self.blue)
        case .parking:
            information()
            text("P", 50, 50, 62, 70, Self.white)
        case .expressway:
            information(width: 76)
            car(CGRect(x: 24, y: 28, width: 52, height: 46), Self.white, on: Self.blue)
        case .motorway:
            information(width: 76)
            polygon([(40, 12), (47, 12), (45, 88), (23, 88)], 0, Self.white)
            polygon([(53, 12), (60, 12), (77, 88), (55, 88)], 0, Self.white)
            line([(17, 41), (83, 41)], 13, Self.blue)
            line([(18, 41), (82, 41)], 7, Self.white)
        case .speedCamera:
            information(width: 84)
            camera(CGRect(x: 18, y: 33, width: 40, height: 32))
            for radius in [12.0, 21, 30] {
                line(arc(CGPoint(x: 58, y: 50), radius, from: -38, to: 38), 4.5, Self.white, round: true)
            }
        case let .averageSpeed(isEnd):
            information(width: 84)
            line([(18, 12), (42, 88)], 4, Self.white)
            camera(CGRect(x: 34, y: 14, width: 26, height: 21))
            camera(CGRect(x: 54, y: 56, width: 30, height: 24))
            line([(54, 41), (62, 51)], 5, Self.white)
            if isEnd { band(CGRect(x: 10.5, y: 2.5, width: 79, height: 95), 9, Self.red) }
        case let .warning(danger): warning(danger)
        case .trafficSignal: trafficSignal()
        case let .unknown(code): unknown(code)
        }
    }

    // MARK: Tarcze

    private mutating func prohibition(field: UInt32 = white) {
        circle(Self.middle, 50, Self.white)
        circle(Self.middle, 47.5, Self.red)
        circle(Self.middle, 38, field)
    }

    private mutating func endDisc(_ content: (inout Self) -> Void) {
        circle(Self.middle, 50, Self.white)
        content(&self)
        line([(33, 93), (67, 7)], 12, Self.ink)
        marks.append(Mark(form: .ring(Self.middle, 47.6, width: 2.4), color: Self.ink))
    }

    private mutating func mandatoryDisc() {
        circle(Self.middle, 50, Self.white)
        circle(Self.middle, 47.5, Self.blue)
    }

    private mutating func triangle(inverted: Bool = false) {
        // Kolejne warstwy są równoległe: wsunięcie o d zmniejsza promień opisany o 2d.
        for (circumradius, corner, color) in [(62.0, 8.0, Self.white), (57, 5.5, Self.red), (45, 2.5, Self.yellow)] {
            let side = circumradius * 0.8660254
            let base = 57 + circumradius / 2
            let points: [(Double, Double)] = [(50, 57 - circumradius), (50 + side, base), (50 - side, base)]
            polygon(points.map { ($0.0, inverted ? 100 - $0.1 : $0.1) }, corner, color)
        }
    }

    private mutating func stop() {
        for (apothem, color) in [(50.0, Self.white), (46.5, Self.red)] {
            let half = apothem * 0.41421356
            let points: [(Double, Double)] = [(-half, -apothem), (half, -apothem), (apothem, -half), (apothem, half),
                          (half, apothem), (-half, apothem), (-apothem, half), (-apothem, -half)]
            polygon(points.map { (50 + $0.0, 50 + $0.1) }, 0, color)
        }
        text("STOP", 50, 50, 28, 80, Self.white)
    }

    private mutating func plate(_ frame: CGRect, fill: UInt32, edge: UInt32 = white) {
        marks.append(Mark(form: Self.rounded(frame, 7), color: edge))
        marks.append(Mark(form: Self.rounded(frame.insetBy(dx: 2.5, dy: 2.5), 5), color: fill))
    }

    private mutating func information(width: CGFloat = 98) {
        plate(CGRect(x: 50 - width / 2, y: 1, width: width, height: 98), fill: Self.blue)
    }

    // MARK: Znaki

    private mutating func noTurn(_ turn: RoadSignSymbol.Turn) {
        prohibition()
        if turn == .around {
            let bend = arc(CGPoint(x: 49, y: 41), 16, from: 0, to: -180)
            line([(65, 75)] + bend + [(33, 59)], 9.5, Self.ink)
            polygon([(21.5, 58), (44.5, 58), (33, 75)], 0, Self.ink)
        } else {
            let mirror: (CGFloat) -> CGFloat = { turn == .left ? $0 : 100 - $0 }
            line([(mirror(66), 77), (mirror(66), 49), (mirror(33), 49)], 9.5, Self.ink)
            polygon([(mirror(18), 49), (mirror(35), 37), (mirror(35), 61)], 0, Self.ink)
        }
        turn == .left ? line([(77, 23), (23, 77)], 7, Self.red) : line([(23, 23), (77, 77)], 7, Self.red)
    }

    private mutating func mandatory(_ direction: RoadSignSymbol.Direction) {
        mandatoryDisc()
        if direction == .turnRight || direction == .turnLeft {
            let mirror: (CGFloat) -> CGFloat = { direction == .turnRight ? $0 : 100 - $0 }
            line([(mirror(34), 82), (mirror(34), 46), (mirror(37), 41), (mirror(42), 39), (mirror(62), 39)], 14, Self.white)
            polygon([(mirror(59), 20), (mirror(85), 39), (mirror(59), 58)], 0, Self.white)
            return
        }
        let angle: Double = switch direction {
        case .straight: 0
        case .right, .turnRight: 90
        case .left, .turnLeft: -90
        case .passRight: 135
        case .passLeft: -135
        }
        let arrow: [(CGFloat, CGFloat)] = [(0, -38), (22, -10), (7.5, -10), (7.5, 36), (-7.5, 36), (-7.5, -10), (-22, -10)]
        let cosine = CGFloat(cos(angle * .pi / 180)), sine = CGFloat(sin(angle * .pi / 180))
        let turned = arrow.map { point -> (CGFloat, CGFloat) in
            let x: CGFloat = point.0 * cosine - point.1 * sine
            let y: CGFloat = point.0 * sine + point.1 * cosine
            return (50 + x, 50 + y)
        }
        polygon(turned, 0, Self.white)
    }

    private mutating func roundabout() {
        mandatoryDisc()
        // Strzałki biegną przeciwnie do ruchu wskazówek zegara, jak ruch na polskim rondzie.
        for start in [30.0, 150, 270] {
            line(arc(Self.middle, 27, from: start, to: start - 68), 10, Self.white)
            polygon([Self.polar(27, start - 100), Self.polar(16, start - 64), Self.polar(38, start - 64)], 0, Self.white)
        }
    }

    private mutating func priorityRoad(isEnd: Bool) {
        for (reach, corner, color) in [(50.0, 5.0, Self.ink), (47, 3.5, Self.white), (31, 1, Self.ink), (29, 0, Self.yellow)] {
            polygon([(50, 50 - reach), (50 + reach, 50), (50, 50 + reach), (50 - reach, 50)], corner, color)
        }
        if isEnd { line([(27.5, 72.5), (72.5, 27.5)], 10, Self.ink) }
    }

    private mutating func residentialZone(isEnd: Bool) {
        plate(CGRect(x: 1, y: 16, width: 98, height: 68), fill: Self.blue)
        person(CGRect(x: 8, y: 30, width: 29, height: 44), Self.white)
        car(CGRect(x: 38, y: 25, width: 25, height: 22), Self.white, on: Self.blue)
        person(CGRect(x: 42, y: 53, width: 15, height: 22), Self.white)
        polygon([(66, 45), (79, 31), (92, 45)], 0, Self.white)
        rect(69, 44, 89, 74, 0, Self.white)
        rect(75.5, 58, 82.5, 74, 0, Self.blue)
        if isEnd { band(CGRect(x: 3.5, y: 18.5, width: 93, height: 63), 9, Self.red) }
    }

    private mutating func builtUpArea(isEnd: Bool) {
        plate(CGRect(x: 1, y: 22, width: 98, height: 56), fill: Self.white, edge: Self.ink)
        polygon([(9, 70), (9, 53), (15, 49), (21, 53), (21, 57), (25, 57), (31, 31), (37, 57), (41, 57), (41, 50),
                 (47, 45), (59, 45), (65, 50), (65, 57), (70, 57), (70, 51), (76, 46), (82, 51), (82, 40),
                 (91, 40), (91, 70)], 0, Self.ink)
        if isEnd { band(CGRect(x: 3.5, y: 24.5, width: 93, height: 51), 8, Self.red) }
    }

    private mutating func crossbuck() {
        for flip in [false, true] {
            let ends: (CGPoint, CGPoint) = flip
                ? (CGPoint(x: 92, y: 23), CGPoint(x: 8, y: 77)) : (CGPoint(x: 8, y: 23), CGPoint(x: 92, y: 77))
            func along(_ share: CGFloat) -> (CGFloat, CGFloat) {
                (ends.0.x + (ends.1.x - ends.0.x) * share, ends.0.y + (ends.1.y - ends.0.y) * share)
            }
            line([along(-0.015), along(1.015)], 19, Self.gray)
            line([along(0), along(1)], 16, Self.white)
            for (from, to) in [(0.0, 0.11), (0.24, 0.37), (0.63, 0.76), (0.89, 1)] {
                line([along(from), along(to)], 16, Self.red)
            }
        }
        // Skrzyżowanie ramion pozostaje białe.
        polygon([(50, 41), (64, 50), (50, 59), (36, 50)], 0, Self.white)
    }

    private mutating func trafficSignal() {
        // Symbol położenia, a nie aktualnego światła.
        marks.append(Mark(form: Self.rounded(CGRect(x: 26, y: 1, width: 48, height: 98), 13), color: Self.white))
        marks.append(Mark(form: Self.rounded(CGRect(x: 29, y: 4, width: 42, height: 92), 10.5), color: 0x1B2126))
        lenses(centerX: 50, top: 21, step: 29, radius: 11.5)
    }

    private mutating func unknown(_ code: String?) {
        plate(CGRect(x: 8, y: 18, width: 84, height: 64), fill: Self.white, edge: 0x5B6875)
        if let code, code.count <= 5 {
            text(code, 50, 50, 24, 68, 0x35414C)
        } else {
            polygon([(24, 38), (66, 38), (78, 50), (66, 62), (24, 62)], 3, 0x5B6875)
        }
    }

    private mutating func warning(_ danger: RoadSignSymbol.Danger) {
        triangle()
        switch danger {
        case .curveRight, .curveLeft:
            let mirror: (CGFloat) -> CGFloat = { danger == .curveRight ? $0 : 100 - $0 }
            line([(mirror(37), 80), (mirror(37.5), 68), (mirror(41), 58), (mirror(48), 51), (mirror(56), 48)], 9, Self.ink)
            polygon([(mirror(54), 38.5), (mirror(70), 46), (mirror(56), 57)], 0, Self.ink)
        case .bumps:
            polygon([(24, 80), (24, 75), (30, 74), (35, 66), (40, 64), (45, 66), (50, 73), (55, 66), (60, 64),
                     (65, 66), (70, 74), (76, 75), (76, 80)], 2.5, Self.ink)
        case .bump:
            polygon([(24, 80), (24, 75), (35, 73), (43, 64), (50, 61), (57, 64), (65, 73), (76, 75), (76, 80)], 3, Self.ink)
        case .narrowing:
            line([(34, 81), (34, 68), (43, 56), (43, 37)], 7, Self.ink)
            line([(66, 81), (66, 68), (57, 56), (57, 37)], 7, Self.ink)
        case .roadworks: digger()
        case .pedestrians: person(CGRect(x: 32, y: 36, width: 36, height: 45), Self.ink)
        case .children:
            person(CGRect(x: 48, y: 39, width: 31, height: 41), Self.ink)
            person(CGRect(x: 27, y: 53, width: 21, height: 27), Self.ink)
        case .cyclists: bicycle(CGRect(x: 26, y: 38, width: 48, height: 42), Self.ink, rider: true)
        case .signals:
            for (index, color) in [Self.red, Self.yellow, 0x1E9A4B].enumerated() {
                circle(CGPoint(x: 50, y: 39 + CGFloat(index) * 17.5), 8, Self.ink)
                circle(CGPoint(x: 50, y: 39 + CGFloat(index) * 17.5), 6, color)
            }
        case .other:
            polygon([(44, 34), (56, 34), (53.5, 64), (46.5, 64)], 2, Self.ink)
            circle(CGPoint(x: 50, y: 74), 6, Self.ink)
        }
    }

    // MARK: Piktogramy

    private mutating func car(_ frame: CGRect, _ color: UInt32, on background: UInt32) {
        let place = placer(frame)
        polygon([(0.17, 0), (0.83, 0), (0.93, 0.36), (1, 0.44), (1, 0.82), (0, 0.82), (0, 0.44), (0.07, 0.36)].map(place),
                frame.width * 0.05, color)
        polygon([(0.24, 0.1), (0.76, 0.1), (0.83, 0.35), (0.17, 0.35)].map(place), 0, background)
        polygon([(0.05, 0.8), (0.24, 0.8), (0.24, 1), (0.05, 1)].map(place), 0, color)
        polygon([(0.76, 0.8), (0.95, 0.8), (0.95, 1), (0.76, 1)].map(place), 0, color)
        for x in [0.16, 0.84] {
            let light = place((x, 0.59))
            circle(CGPoint(x: light.0, y: light.1), frame.width * 0.07, background)
        }
    }

    private mutating func bus(_ frame: CGRect, _ color: UInt32, on background: UInt32) {
        let place = placer(frame)
        polygon([(0.04, 0), (0.96, 0), (0.96, 0.9), (0.04, 0.9)].map(place), frame.width * 0.12, color)
        polygon([(0.14, 0.16), (0.86, 0.16), (0.86, 0.54), (0.14, 0.54)].map(place), 1.5, background)
        polygon([(0.12, 0.86), (0.32, 0.86), (0.32, 1), (0.12, 1)].map(place), 1, color)
        polygon([(0.68, 0.86), (0.88, 0.86), (0.88, 1), (0.68, 1)].map(place), 1, color)
        for x in [0.21, 0.79] {
            let light = place((x, 0.72))
            circle(CGPoint(x: light.0, y: light.1), frame.width * 0.07, background)
        }
    }

    private mutating func tram(_ frame: CGRect, _ color: UInt32, on background: UInt32) {
        let place = placer(frame)
        line([(0.3, 0), (0.7, 0)].map(place), 4, color)
        line([(0.5, 0), (0.5, 0.18)].map(place), 4, color)
        polygon([(0.12, 0.16), (0.88, 0.16), (1, 0.8), (0, 0.8)].map(place), frame.width * 0.12, color)
        polygon([(0.2, 0.27), (0.8, 0.27), (0.85, 0.53), (0.15, 0.53)].map(place), 1.5, background)
        let light = place((0.5, 0.67))
        circle(CGPoint(x: light.0, y: light.1), frame.width * 0.08, background)
        line([(0.22, 0.8), (0.08, 1)].map(place), 5, color)
        line([(0.78, 0.8), (0.92, 1)].map(place), 5, color)
    }

    private mutating func truck(scale: CGFloat, dy: CGFloat) {
        func at(_ x: CGFloat, _ y: CGFloat) -> (CGFloat, CGFloat) { (50 + (x - 49) * scale, 50 + (y - 50) * scale + dy) }
        polygon([at(35, 34), at(80, 34), at(80, 62), at(35, 62)], 1, Self.ink)
        polygon([at(18, 62), at(18, 51), at(23, 47.5), at(27, 39), at(33.5, 39), at(33.5, 62)], 1, Self.ink)
        polygon([at(25.5, 47.5), at(28.5, 42), at(31.5, 42), at(31.5, 47.5)], 0, Self.white)
        for x in [28.0, 68] {
            let wheel = at(x, 63)
            circle(CGPoint(x: wheel.0, y: wheel.1), 7.6 * scale, Self.white)
            circle(CGPoint(x: wheel.0, y: wheel.1), 5.8 * scale, Self.ink)
        }
    }

    private mutating func person(_ frame: CGRect, _ color: UInt32) {
        let place = placer(frame), unit = frame.height
        let head = place((0.52, 0.1))
        circle(CGPoint(x: head.0, y: head.1), unit * 0.095, color)
        line([(0.5, 0.3), (0.46, 0.54)].map(place), unit * 0.19, color, round: true)
        line([(0.48, 0.56), (0.66, 0.74), (0.74, 0.95)].map(place), unit * 0.11, color, round: true)
        line([(0.44, 0.56), (0.38, 0.77), (0.14, 0.94)].map(place), unit * 0.11, color, round: true)
        line([(0.54, 0.27), (0.76, 0.42), (0.92, 0.45)].map(place), unit * 0.075, color, round: true)
        line([(0.44, 0.27), (0.22, 0.4), (0.16, 0.55)].map(place), unit * 0.075, color, round: true)
    }

    private mutating func bicycle(_ frame: CGRect, _ color: UInt32, rider: Bool) {
        let place = placer(frame)
        let wheel = frame.width * 0.2
        let axle = (frame.height - wheel * 1.08) / frame.height
        for x in [0.21, 0.79] {
            let hub = place((x, axle))
            marks.append(Mark(form: .ring(CGPoint(x: hub.0, y: hub.1), wheel, width: frame.width * 0.055), color: color))
        }
        let top: CGFloat = rider ? axle - 0.24 : 0.3
        line([(0.21, axle), (0.38, top), (0.66, top), (0.47, axle), (0.21, axle)].map(place), frame.width * 0.055, color)
        line([(0.79, axle), (0.64, top - 0.16), (0.73, top - 0.17)].map(place), frame.width * 0.055, color)
        line([(0.47, axle), (0.36, top - 0.1)].map(place), frame.width * 0.055, color)
        if rider {
            let head = place((0.55, 0.09))
            circle(CGPoint(x: head.0, y: head.1), frame.height * 0.095, color)
            line([(0.5, 0.25), (0.38, 0.46)].map(place), frame.height * 0.15, color, round: true)
            line([(0.52, 0.26), (0.68, 0.42)].map(place), frame.height * 0.075, color, round: true)
            line([(0.4, 0.48), (0.55, 0.62), (0.49, 0.84)].map(place), frame.height * 0.09, color, round: true)
        } else {
            line([(0.29, top - 0.11), (0.43, top - 0.11)].map(place), frame.width * 0.06, color, round: true)
        }
    }

    private mutating func digger() {
        circle(CGPoint(x: 48, y: 39), 5, Self.ink)
        line([(43, 48), (37, 61)], 9, Self.ink, round: true)
        line([(37, 62), (44, 70), (43, 80)], 5.5, Self.ink, round: true)
        line([(36, 62), (33, 72), (27, 80)], 5.5, Self.ink, round: true)
        line([(45, 48), (52, 57), (57, 58)], 4, Self.ink, round: true)
        line([(42, 55), (67, 70)], 3, Self.ink)
        polygon([(58, 81), (68, 66), (79, 81)], 1.5, Self.ink)
    }

    private mutating func fence() {
        for x in stride(from: 31.0, through: 69, by: 9.5) {
            polygon([(x - 3, 80), (x - 3, 54), (x, 48), (x + 3, 54), (x + 3, 80)], 0, Self.ink)
        }
        line([(26, 60), (74, 60)], 4.5, Self.ink)
        line([(26, 72), (74, 72)], 4.5, Self.ink)
    }

    private mutating func locomotive() {
        rect(34, 58, 64, 70, 2, Self.ink)
        rect(57, 49, 71, 70, 0, Self.ink)
        rect(55, 47.5, 73, 51.5, 0, Self.ink)
        rect(61, 54, 67, 60, 0, Self.yellow)
        polygon([(37, 59), (38.5, 50), (35.5, 47), (45.5, 47), (42.5, 50), (44, 59)], 0, Self.ink)
        polygon([(30, 74), (34, 66), (34, 74)], 0, Self.ink)
        for (x, y, radius) in [(45.0, 41.0, 3.4), (50, 37.5, 4.4), (56, 39, 3.6)] { circle(CGPoint(x: x, y: y), radius, Self.ink) }
        for x in [39.0, 52.5, 66] {
            circle(CGPoint(x: x, y: 73), 6.2, Self.yellow)
            circle(CGPoint(x: x, y: 73), 5, Self.ink)
        }
        line([(25, 80), (75, 80)], 2.5, Self.ink)
    }

    private mutating func camera(_ frame: CGRect) {
        let place = placer(frame)
        polygon([(0, 0.18), (0.28, 0.18), (0.36, 0), (0.64, 0), (0.72, 0.18), (1, 0.18), (1, 1), (0, 1)].map(place),
                frame.width * 0.06, Self.white)
        let lens = place((0.5, 0.58))
        circle(CGPoint(x: lens.0, y: lens.1), frame.width * 0.24, Self.blue)
        circle(CGPoint(x: lens.0, y: lens.1), frame.width * 0.13, Self.white)
    }

    private mutating func lenses(centerX: CGFloat, top: CGFloat, step: CGFloat, radius: CGFloat) {
        for (index, color) in [0xF04438, 0xFDBE0B, 0x35C46B].map(UInt32.init).enumerated() {
            circle(CGPoint(x: centerX, y: top + CGFloat(index) * step), radius, color)
        }
    }

    // MARK: Figury

    private func placer(_ frame: CGRect) -> ((CGFloat, CGFloat)) -> (CGFloat, CGFloat) {
        { (frame.minX + $0.0 * frame.width, frame.minY + $0.1 * frame.height) }
    }

    private func arc(_ center: CGPoint, _ radius: CGFloat, from: Double, to: Double) -> [(CGFloat, CGFloat)] {
        (0...16).map { step in
            let point = Self.polar(radius, from + (to - from) * Double(step) / 16)
            return (point.0 + center.x - 50, point.1 + center.y - 50)
        }
    }

    /// Punkt w podanej odległości i kącie od środka znaku; kąt rośnie zgodnie ze wskazówkami zegara.
    private static func polar(_ radius: CGFloat, _ degrees: Double) -> (CGFloat, CGFloat) {
        let radians = degrees * .pi / 180
        return (50 + radius * CGFloat(cos(radians)), 50 + radius * CGFloat(sin(radians)))
    }

    private static func rounded(_ frame: CGRect, _ radius: CGFloat) -> Form {
        .polygon([CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
                  CGPoint(x: frame.maxX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.maxY)], radius: radius)
    }

    private mutating func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ radius: CGFloat, _ color: UInt32) {
        marks.append(Mark(form: Self.rounded(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), radius), color: color))
    }

    private mutating func circle(_ center: CGPoint, _ radius: CGFloat, _ color: UInt32) {
        marks.append(Mark(form: .circle(center, radius), color: color))
    }

    private mutating func polygon(_ points: [(CGFloat, CGFloat)], _ radius: CGFloat, _ color: UInt32) {
        marks.append(Mark(form: .polygon(points.map { CGPoint(x: $0.0, y: $0.1) }, radius: radius), color: color))
    }

    private mutating func line(_ points: [(CGFloat, CGFloat)], _ width: CGFloat, _ color: UInt32, round: Bool = false) {
        marks.append(Mark(form: .line(points.map { CGPoint(x: $0.0, y: $0.1) }, width: width, round: round), color: color))
    }

    private mutating func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ height: CGFloat, _ maxWidth: CGFloat, _ color: UInt32) {
        marks.append(Mark(form: .text(value, center: CGPoint(x: x, y: y), height: height, maxWidth: maxWidth), color: color))
    }

    /// Pas odwołania od lewego dolnego do prawego górnego narożnika, przycięty do tarczy.
    private mutating func band(_ frame: CGRect, _ width: CGFloat, _ color: UInt32) {
        let length = hypot(frame.width, frame.height)
        let dx = width / 2 * length / frame.height, dy = width / 2 * length / frame.width
        polygon([(frame.minX, frame.maxY), (frame.minX, frame.maxY - dy), (frame.maxX - dx, frame.minY),
                 (frame.maxX, frame.minY), (frame.maxX, frame.minY + dy), (frame.minX + dx, frame.maxY)], 0, color)
    }
}
