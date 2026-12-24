import Foundation
import QuartzCore

/// Widoczność obiektów mapy od 0 do 1. Zmiany docelowe przychodzą co pół sekundy, a karta graficzna
/// przechodzi między nimi w każdej klatce. Obiekt wyłania się i znika stopniowo, nigdy jednym skokiem.
nonisolated struct MapPresence<Key: Hashable> {
    static var duration: Double { 1.2 }
    private struct Entry { var from: Float; var to: Float; var start: Double }
    private let epoch: Double
    private var entries: [Key: Entry] = [:]
    private var changedAt = -Double.infinity

    init(epoch: Double = CACurrentMediaTime()) { self.epoch = epoch }

    /// Czas względny mieści się w `Float` bez utraty płynności także po wielu godzinach.
    func time(_ now: Double = CACurrentMediaTime()) -> Float { Float(now - epoch) }
    func isAnimating(_ now: Double = CACurrentMediaTime()) -> Bool { now - changedAt < Self.duration }

    func value(of key: Key, now: Double = CACurrentMediaTime()) -> Float {
        entries[key].map { Self.value($0, now) } ?? 0
    }

    /// Początek, cel i czas startu przejścia, w postaci dla shadera.
    func ramp(of key: Key) -> SIMD4<Float> {
        guard let entry = entries[key] else { return .zero }
        return SIMD4(entry.from, entry.to, Float(entry.start - epoch), 0)
    }

    /// Klucze, których już nie ma, gasną od wartości widocznej w tej chwili.
    /// Zwraca `true`, gdy trzeba przekazać karcie graficznej nowe przejścia.
    @discardableResult
    mutating func update(_ targets: [Key: Float], now: Double = CACurrentMediaTime()) -> Bool {
        var changed = false
        for (key, target) in targets {
            guard let entry = entries[key] else {
                entries[key] = Entry(from: 0, to: target, start: now)
                changed = true
                continue
            }
            guard abs(entry.to - target) > 0.02 || (entry.to != target && (target == 0 || target == 1)) else { continue }
            entries[key] = Entry(from: Self.value(entry, now), to: target, start: now)
            changed = true
        }
        for (key, entry) in entries where targets[key] == nil {
            let value = Self.value(entry, now)
            if value <= 0 {
                entries[key] = nil
                changed = true
            } else if entry.to != 0 {
                entries[key] = Entry(from: value, to: 0, start: now)
                changed = true
            }
        }
        if changed { changedAt = now }
        return changed
    }

    func contains(_ key: Key) -> Bool { entries[key] != nil }

    mutating func removeAll() { entries.removeAll() }

    private static func value(_ entry: Entry, _ now: Double) -> Float {
        entry.from + (entry.to - entry.from) * Float(min(1, max(0, (now - entry.start) / duration)))
    }
}
