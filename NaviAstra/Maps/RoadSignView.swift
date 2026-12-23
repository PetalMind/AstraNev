import SwiftUI

nonisolated enum RoadSignSymbol: Hashable, Sendable {
    enum Turn: Hashable, Sendable { case left, right, around }
    enum Direction: Hashable, Sendable { case straight, right, left, turnRight, turnLeft, passRight, passLeft }
    enum Danger: Hashable, Sendable {
        case curveRight, curveLeft, bumps, bump, narrowing, roadworks, pedestrians, children, cyclists, signals, other
    }

    case stop
    case giveWay
    case noEntry
    case noTraffic
    case noMotorVehicles
    case noTrucks(String?)
    case noTurn(Turn)
    case noOvertaking
    case noOvertakingEnd
    case speedLimit(Int?)
    case speedLimitEnd(Int?)
    case restrictionsEnd
    case noParking
    case noStopping
    case weightLimit(String?)
    case heightLimit(String?)
    case speedZone(Int?, isEnd: Bool)
    case residentialZone(isEnd: Bool)
    case builtUpArea(isEnd: Bool)
    case railwayCrossing(gated: Bool)
    case railwayCrossbuck
    case mandatory(Direction)
    case roundabout
    case cycleway
    case footway
    case priorityRoad(isEnd: Bool)
    case oneWay
    case deadEnd
    case pedestrianCrossing
    case busStop
    case tramStop
    case parking
    case expressway
    case motorway
    case speedCamera
    case averageSpeed(isEnd: Bool)
    case warning(Danger)
    case trafficSignal
    case unknown(String?)

    /// Jedyne rozpoznawanie kodu z OSM: trasa i przeglądanie mapy pokazują ten sam rysunek.
    init(code raw: String, speed: Int? = nil, height: String? = nil, weight: String? = nil) {
        let parts = raw.split(separator: "[", maxSplits: 1)
        let name = (parts.first.map(String.init) ?? "").uppercased()
        let base = (name.split(separator: ":").last.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
        // Kody krajowe oznaczają w każdym państwie co innego, a rysunki są polskie.
        guard !name.contains(":") || name.hasPrefix("PL:") else {
            self = .unknown(base)
            return
        }
        let speed = parts.dropFirst().first.flatMap { SpeedLimitParser.parse($0.replacingOccurrences(of: "]", with: "")) } ?? speed
        switch base {
        case "STOP", "B-20": self = .stop
        case "GIVE_WAY", "YIELD", "A-7": self = .giveWay
        case "B-1": self = .noTraffic
        case "B-2": self = .noEntry
        case "B-3": self = .noMotorVehicles
        case "B-5": self = .noTrucks(weight)
        case "B-16", "MAXHEIGHT": self = .heightLimit(height)
        case "B-18", "MAXWEIGHT": self = .weightLimit(weight)
        case "B-21": self = .noTurn(.left)
        case "B-22": self = .noTurn(.right)
        case "B-23": self = .noTurn(.around)
        case "B-25": self = .noOvertaking
        case "B-27": self = .noOvertakingEnd
        case "B-33", "MAXSPEED": self = .speedLimit(speed)
        case "B-34": self = .speedLimitEnd(speed)
        case "B-35": self = .noParking
        case "B-36": self = .noStopping
        case "B-42": self = .restrictionsEnd
        case "B-43", "B-44": self = .speedZone(speed, isEnd: base == "B-44")
        case "C-1": self = .mandatory(.right)
        case "C-2": self = .mandatory(.turnRight)
        case "C-3": self = .mandatory(.left)
        case "C-4": self = .mandatory(.turnLeft)
        case "C-5": self = .mandatory(.straight)
        case "C-9": self = .mandatory(.passRight)
        case "C-10": self = .mandatory(.passLeft)
        case "C-12": self = .roundabout
        case "C-13": self = .cycleway
        case "C-16": self = .footway
        case "D-1", "D-2": self = .priorityRoad(isEnd: base == "D-2")
        case "D-3": self = .oneWay
        case "D-4A": self = .deadEnd
        case "D-6": self = .pedestrianCrossing
        case "D-7": self = .expressway
        case "D-9": self = .motorway
        case "D-15": self = .busStop
        case "D-17": self = .tramStop
        case "D-18": self = .parking
        case "D-40", "D-41": self = .residentialZone(isEnd: base == "D-41")
        case "D-42", "D-43": self = .builtUpArea(isEnd: base == "D-43")
        case "D-51": self = .speedCamera
        case "D-51A", "D-51B": self = .averageSpeed(isEnd: base == "D-51B")
        case "A-9", "A-10": self = .railwayCrossing(gated: base == "A-9")
        case "G-3", "G-4", "RAILWAY=LEVEL_CROSSING": self = .railwayCrossbuck
        case "A-1": self = .warning(.curveRight)
        case "A-2": self = .warning(.curveLeft)
        case "A-11": self = .warning(.bumps)
        case "A-11A": self = .warning(.bump)
        case "A-12A": self = .warning(.narrowing)
        case "A-14": self = .warning(.roadworks)
        case "A-16": self = .warning(.pedestrians)
        case "A-17": self = .warning(.children)
        case "A-24": self = .warning(.cyclists)
        case "A-29": self = .warning(.signals)
        // Pozostałe znaki ostrzegawcze zachowują kształt i kolor swojej grupy.
        case _ where PolishRoadSign.name(for: base) != nil && base.hasPrefix("A-"): self = .warning(.other)
        default: self = .unknown(base.isEmpty ? nil : base)
        }
    }

    init(_ alert: RoadSafetyAlert) {
        var country = ""
        let symbols = OSMTrafficSignCodes.components(alert.signCode ?? "").map { part -> Self in
            let code = part.trimmingCharacters(in: .whitespacesAndNewlines)
            // Kraj zapisany przy pierwszym kodzie dotyczy całego słupka.
            if let colon = code.firstIndex(of: ":") { country = String(code[...colon]) }
            return Self(code: code.contains(":") ? code : country + code, speed: alert.speedLimitKph,
                        height: alert.signValue, weight: alert.signValue)
        }
        switch alert.type {
        case .stopSign: self = .stop
        case .giveWaySign: self = .giveWay
        case .noEntrySign: self = .noEntry
        case .noOvertakingSign: self = .noOvertaking
        case .weightLimitSign: self = .weightLimit(alert.signValue)
        case .heightLimitSign: self = .heightLimit(alert.signValue)
        case .speedLimitSign:
            self = symbols.first { if case .speedLimitEnd = $0 { true } else { false } } ?? .speedLimit(alert.speedLimitKph)
        case .trafficZoneSign:
            self = symbols.last {
                switch $0 { case .speedZone, .residentialZone, .builtUpArea: true; default: false }
            } ?? .unknown(nil)
        case .railwayCrossing:
            self = symbols.contains(.railwayCrossbuck) ? .railwayCrossbuck
                : .railwayCrossing(gated: symbols.contains(.railwayCrossing(gated: true)))
        default:
            self = symbols.first { !$0.isUnknown } ?? symbols.last ?? .unknown(nil)
        }
    }

    init(_ poi: MapRoadPOI) {
        self.init(code: poi.signCode ?? "", speed: poi.signSpeedLimit, height: poi.heightValue, weight: poi.weightValue)
    }

    /// Sygnalizator korzysta z tego samego rysunku co znaki, ale nim nie jest.
    var isRealSign: Bool { self != .trafficSignal }
    var isUnknown: Bool { if case .unknown = self { true } else { false } }

    /// Kolejność znaków ustawionych w jednym miejscu, od najważniejszego dla kierowcy.
    var prominence: Int {
        switch self {
        case .stop, .giveWay, .noEntry, .noTraffic, .noMotorVehicles: 5
        case .speedLimit, .speedLimitEnd, .restrictionsEnd, .speedZone, .heightLimit, .weightLimit, .noTrucks: 4
        case .noTurn, .noOvertaking, .noOvertakingEnd, .railwayCrossing, .railwayCrossbuck, .builtUpArea,
             .residentialZone, .speedCamera, .averageSpeed: 3
        case .warning, .roundabout, .mandatory, .priorityRoad, .pedestrianCrossing, .motorway, .expressway, .oneWay: 2
        case .noParking, .noStopping, .cycleway, .footway, .deadEnd, .busStop, .tramStop, .parking, .trafficSignal: 1
        case .unknown: 0
        }
    }

    var displaySize: CGFloat {
        switch self {
        case .heightLimit, .weightLimit, .noTrucks, .speedZone, .residentialZone, .builtUpArea, .railwayCrossbuck: 30
        case .stop, .trafficSignal, .speedCamera, .averageSpeed: 28
        case .unknown: 24
        default: 26
        }
    }

    func displaySize(isNavigating: Bool) -> CGFloat { isNavigating ? displaySize + 4 : displaySize }
}

struct RoadSignView: View {
    let symbol: RoadSignSymbol
    let size: CGFloat
    var isSelected = false

    var body: some View {
        Canvas { context, canvas in
            let scale = canvas.width / 100
            for mark in RoadSignArtwork(symbol).marks { Self.draw(mark, scale: scale, in: context) }
        }
        .frame(width: size, height: size)
        // Miękki cień oddziela białą krawędź znaku także od jasnej mapy.
        .shadow(color: .black.opacity(0.4), radius: max(1, size * 0.045), y: size * 0.03)
        .frame(width: size + 8, height: size + 8)
        .scaleEffect(isSelected ? 1.15 : 1)
        .accessibilityHidden(true)
    }

    private static func draw(_ mark: RoadSignArtwork.Mark, scale: CGFloat, in context: GraphicsContext) {
        let shading = GraphicsContext.Shading.color(Color(naviHex: mark.color))
        func scaled(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }
        func disc(_ center: CGPoint, _ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                .applying(CGAffineTransform(scaleX: scale, y: scale)))
        }
        switch mark.form {
        case let .polygon(points, radius):
            context.fill(polygon(points.map(scaled), radius: radius * scale), with: shading)
        case let .circle(center, radius):
            context.fill(disc(center, radius), with: shading)
        case let .ring(center, radius, width):
            context.stroke(disc(center, radius), with: shading, lineWidth: width * scale)
        case let .line(points, width, round):
            var path = Path()
            path.addLines(points.map(scaled))
            context.stroke(path, with: shading, style: StrokeStyle(lineWidth: width * scale, lineCap: round ? .round : .butt,
                                                                  lineJoin: .round))
        case let .text(value, center, height, maxWidth):
            // Wielkie litery i cyfry zajmują około 0,71 rozmiaru czcionki.
            func label(_ points: CGFloat) -> GraphicsContext.ResolvedText {
                context.resolve(Text(verbatim: value).font(.system(size: points, weight: .bold)).foregroundStyle(Color(naviHex: mark.color)))
            }
            let points = height * scale / 0.71
            let unlimited = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            let width = label(points).measure(in: unlimited).width
            context.draw(label(points * min(1, maxWidth * scale / max(width, 0.1))), at: scaled(center))
        }
    }

    private static func polygon(_ points: [CGPoint], radius: CGFloat) -> Path {
        guard let first = points.first, let last = points.last, radius > 0 else {
            var path = Path()
            path.addLines(points)
            path.closeSubpath()
            return path
        }
        return Path { path in
            path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
            for index in points.indices {
                path.addArc(tangent1End: points[index], tangent2End: points[(index + 1) % points.count], radius: radius)
            }
            path.closeSubpath()
        }
    }
}
