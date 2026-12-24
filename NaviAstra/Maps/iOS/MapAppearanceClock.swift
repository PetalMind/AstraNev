import Foundation
import QuartzCore

/// Pamięta, od kiedy obiekt jest na mapie, żeby nowy wyłonił się łagodnie, a znany nie migał.
nonisolated struct MapAppearanceClock<Key: Hashable> {
    static var duration: Double { 0.5 }
    /// Chwilowy brak kafla nie zaczyna wyłaniania od nowa.
    private static var memory: Double { 20 }
    private let epoch = CACurrentMediaTime()
    private var entries: [Key: (birth: Double, seen: Double)] = [:]
    private var newest = -Double.infinity

    /// Czas względny mieści się w `Float` bez utraty płynności także po wielu godzinach.
    func time(_ now: Double = CACurrentMediaTime()) -> Float { Float(now - epoch) }
    func birth(of key: Key) -> Float { Float((entries[key]?.birth ?? epoch - 60) - epoch) }
    func isAnimating(_ now: Double = CACurrentMediaTime()) -> Bool { now - newest < Self.duration }

    mutating func observe(_ keys: some Sequence<Key>, now: Double = CACurrentMediaTime()) {
        for key in keys {
            if entries[key] == nil { newest = now }
            entries[key] = (entries[key]?.birth ?? now, now)
        }
        entries = entries.filter { now - $0.value.seen < Self.memory }
    }
}
