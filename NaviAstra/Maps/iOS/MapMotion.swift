import CoreGraphics
import Foundation
import MapLibre
import QuartzCore

/// Tempo mapy przesuwanej palcem lub bezwładnością.
nonisolated struct MapMotion {
    nonisolated enum Pace { case still, slow, fast }

    /// Od tej prędkości cały ekran wymienia się w mniej więcej sekundę, więc drobne
    /// obiekty i tak znikną, zanim zostaną przeliczone.
    static let fastSpeed = 900.0
    /// Dłuższa przerwa bez ruchu, także przy palcu opartym o ekran, oznacza postój.
    static let settleDelay = 0.22

    private(set) var speed = 0.0
    /// Łączna droga w punktach ekranu. Prace porównują ją z drogą z chwili ostatniego przebiegu.
    private(set) var travelled = 0.0
    private var movedAt = -Double.infinity

    mutating func began(at time: Double) {
        if pace(at: time) == .still { speed = 0 }
        movedAt = time
    }

    mutating func moved(by distance: Double, at time: Double) {
        guard distance.isFinite, distance >= 0 else { return }
        let elapsed = time - movedAt
        if elapsed > 0, elapsed < Self.settleDelay { speed = speed * 0.4 + distance / elapsed * 0.6 }
        else if elapsed > 0 { speed = 0 }
        travelled += distance
        movedAt = time
    }

    func pace(at time: Double) -> Pace {
        guard time - movedAt < Self.settleDelay else { return .still }
        return speed >= Self.fastSpeed ? .fast : .slow
    }
}

/// Pilnuje, aby prace pomocnicze zajmowały podczas ruchu małą część wątku ekranu.
/// Koszt jest mierzony na urządzeniu, więc starszy telefon sam robi dłuższe przerwy.
nonisolated struct MapWorkPacer {
    nonisolated enum Work: Hashable { case detail(Int), facades, markers }
    private nonisolated struct Entry { let cost: Double; let finished: Double }
    private var entries: [Work: Entry] = [:]

    static func pause(cost: Double, pace: MapMotion.Pace) -> Double {
        switch pace {
        case .still: 0
        case .slow: min(1.2, cost / 0.04)
        case .fast: min(2.5, cost / 0.015)
        }
    }

    func allows(_ work: Work, pace: MapMotion.Pace, at time: Double) -> Bool {
        guard pace != .still, let entry = entries[work] else { return true }
        return time - entry.finished >= Self.pause(cost: entry.cost, pace: pace)
    }

    /// Przebieg bez zmian bywa prawie darmowy. Szczyt opada powoli, żeby następny drogi nie wrócił za wcześnie.
    mutating func finished(_ work: Work, cost: Double, at time: Double) {
        entries[work] = Entry(cost: max(cost, (entries[work]?.cost ?? 0) * 0.85), finished: time)
    }
}

/// Ruch i budżet pracy jednej mapy. Kamera prowadzenia nie zgłasza tu ruchu.
@MainActor
final class MapMotionTracker {
    private var motion = MapMotion()
    private var pacer = MapWorkPacer()
    private var lastCamera: (center: CLLocationCoordinate2D, zoom: Double, heading: Double)?

    var pace: MapMotion.Pace { motion.pace(at: CACurrentMediaTime()) }
    var isMoving: Bool { pace != .still }
    var travelled: Double { motion.travelled }

    func began() {
        // Kamera mogła wcześniej jechać za pojazdem; tamta droga nie należy do gestu.
        lastCamera = nil
        motion.began(at: CACurrentMediaTime())
    }

    func moved(on map: MLNMapView) {
        let next = (center: map.centerCoordinate, zoom: map.zoomLevel, heading: map.direction)
        defer { lastCamera = next }
        guard let last = lastCamera else { return motion.moved(by: 0, at: CACurrentMediaTime()) }
        let from = map.convert(last.center, toPointTo: map), to = map.convert(next.center, toPointTo: map)
        // Zbliżenie i obrót przesuwają brzegi ekranu, choć środek stoi w miejscu.
        let radius = Double(hypot(map.bounds.width, map.bounds.height)) / 2
        let turn = abs((next.heading - last.heading).remainder(dividingBy: 360)) * .pi / 180
        let distance = Double(hypot(from.x - to.x, from.y - to.y))
            + radius * (abs(pow(2, min(3, abs(next.zoom - last.zoom))) - 1) + turn)
        // Skok kamery w odległe miejsce nie jest gestem i nie może zostać uznany za rozpędzoną mapę.
        motion.moved(by: distance.isFinite ? min(distance, radius * 4) : 0, at: CACurrentMediaTime())
    }

    func allows(_ work: MapWorkPacer.Work) -> Bool {
        pacer.allows(work, pace: pace, at: CACurrentMediaTime())
    }

    func measure(_ work: MapWorkPacer.Work, _ body: () -> Void) {
        let started = CACurrentMediaTime()
        body()
        let finished = CACurrentMediaTime()
        pacer.finished(work, cost: finished - started, at: finished)
    }
}
