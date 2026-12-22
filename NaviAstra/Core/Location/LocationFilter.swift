import CoreLocation
import Foundation

struct LocationFilter {
    private var previous: CLLocation?
    private var mode: TransportMode?

    mutating func accept(_ location: CLLocation, mode newMode: TransportMode) -> Bool {
        guard CLLocationCoordinate2DIsValid(location.coordinate),
              (0...70).contains(location.horizontalAccuracy),
              (-2...15).contains(Date().timeIntervalSince(location.timestamp)) else { return false }
        if mode != newMode {
            previous = nil
            mode = newMode
        }
        if let previous {
            let interval = location.timestamp.timeIntervalSince(previous.timestamp)
            guard interval > 0 else { return false }
            if location.distance(from: previous) / interval > newMode.maximumPlausibleSpeed { return false }
        }
        previous = location
        return true
    }
}

nonisolated extension TransportMode {
    var maximumPlausibleSpeed: Double {
        switch self {
        case .walking: 10
        case .bicycle: 40
        case .car: 75
        case .transit: 90
        }
    }
}
