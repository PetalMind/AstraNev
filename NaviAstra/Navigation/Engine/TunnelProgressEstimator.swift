import Foundation

/// Dead reckoning limits. The error grows with every second without a fix, so the
/// estimate stands still after 90 s and always stops short of the destination.
nonisolated enum TunnelProgressEstimator {
    static let maximumAge: TimeInterval = 90
    static let minimumSpeed = 3.0
    static let destinationMargin = 100.0

    static func distance(from start: Double, speed: Double, age: TimeInterval, routeLength: Double) -> Double? {
        guard start.isFinite, speed.isFinite, speed >= minimumSpeed, speed <= 75,
              age.isFinite, age >= 0,
              routeLength.isFinite, routeLength - start > destinationMargin else { return nil }
        return min(start + speed * min(age, maximumAge), routeLength - destinationMargin)
    }
}
