import CoreLocation
import Foundation

struct NavigationPuckFrame {
    let coordinate: Coordinate
    let bearing: CLLocationDirection?
    let routeProgress: Double?
}

/// Produces a display position independently from the GPS fixes used by navigation logic.
@MainActor
final class NavigationPuckEngine {
    private struct RouteGeometry {
        let id: UUID
        let coordinates: [Coordinate]
        let cumulativeDistances: [Double]
        let length: Double

        init(_ route: NavigationRoute) {
            id = route.id
            coordinates = route.coordinates
            var distances = [0.0]
            distances.reserveCapacity(coordinates.count)
            for (start, end) in zip(coordinates, coordinates.dropFirst()) {
                distances.append((distances.last ?? 0) + start.distance(to: end))
            }
            cumulativeDistances = distances
            length = distances.last ?? 0
        }

        func coordinate(at distance: Double) -> Coordinate {
            guard coordinates.count > 1, length > 0 else { return coordinates.first ?? Coordinate(latitude: 0, longitude: 0) }
            let value = min(length, max(0, distance))
            let index = segmentIndex(at: value)
            let segmentStart = cumulativeDistances[index]
            let segmentLength = cumulativeDistances[index + 1] - segmentStart
            guard segmentLength > 0 else { return coordinates[index] }
            let fraction = (value - segmentStart) / segmentLength
            let start = coordinates[index]
            let end = coordinates[index + 1]
            return Coordinate(latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                              longitude: start.longitude + (end.longitude - start.longitude) * fraction)
        }

        func bearing(at distance: Double) -> CLLocationDirection? {
            guard coordinates.count > 1, length > 0 else { return nil }
            let index = segmentIndex(at: min(length, max(0, distance)))
            let start = coordinates[index]
            let end = coordinates[index + 1]
            let dx = (end.longitude - start.longitude) * cos(start.latitude * .pi / 180)
            let dy = end.latitude - start.latitude
            guard hypot(dx, dy) > 0 else { return nil }
            return (atan2(dx, dy) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        }

        private func segmentIndex(at distance: Double) -> Int {
            var low = 0
            var high = max(0, cumulativeDistances.count - 2)
            while low < high {
                let middle = (low + high) / 2
                if cumulativeDistances[middle + 1] < distance { low = middle + 1 }
                else { high = middle }
            }
            return min(low, max(0, coordinates.count - 2))
        }
    }

    /// Próbki GPS przychodzą co sekundę. Do 1,5 s ruch trwa z pełną prędkością,
    /// a potem płynnie wygasa, dając łącznie najwyżej 2 s drogi. Po pewnym odczycie na trasie
    /// samochodowej ruch trwa dłużej, według `SignalLossPrediction`.
    nonisolated private static let fullPredictionDuration: TimeInterval = 1.5
    private static let predictionFadeDuration: TimeInterval = 1
    /// Częstość sprężyny z tłumieniem krytycznym, która wygasza błąd próbki.
    private static let correctionRate = 3.0
    /// Mniejsze cofnięcie wynika z szumu i hamowania, więc strzałka na nie czeka.
    private static let maximumHeldReversal = 8.0
    /// Po dłuższej ciszy błąd szacowania bywa duży i pierwszy odczyt poprawia go w całości.
    private static let signalGap: TimeInterval = 5
    /// Tak długo bez klatki oznacza, że mapa była niewidoczna, np. aplikacja działała w tle.
    /// Nikt nie widział starego miejsca, więc strzałka nie dojeżdża z niego do obecnego.
    static let hiddenInterval: TimeInterval = 1
    private var signalLoss = SignalLossPrediction.none
    private let bearingSmoothingDuration: TimeInterval = 0.16
    private var geometry: RouteGeometry?
    private var lastInputTimestamp: Date?
    private var lastInputRouteID: UUID?
    private var lastInputWasNavigating = false

    private var anchorTime = Date.distantPast
    private var anchorCoordinate: Coordinate?
    private var anchorProgress: Double?
    private var anchorSpeed: CLLocationSpeed = 0
    private var anchorCourse: CLLocationDirection?
    private var routeCorrection = Correction()
    private var directCorrectionEast = Correction()
    private var directCorrectionNorth = Correction()
    /// Najdalszy pokazany punkt trasy; chroni przed drganiem wstecz.
    private var progressFloor: Double?
    private var lastFrameTime: Date?
    private var wasHidden = false
    private var smoothedBearing: CLLocationDirection?

    func update(location: NavigationLocation?, route: NavigationRoute?, isNavigating: Bool,
                matchedRoute: NavigationRouteMatch? = nil,
                signalLoss: SignalLossPrediction = .none, at now: Date = Date()) {
        guard let location else { return }
        defer { self.signalLoss = signalLoss }
        // Transit progress already follows the active leg and does not publish a
        // road-style route match for the puck. Avoid building an unused full-route
        // geometry when transit navigation starts.
        let activeRoute = isNavigating && route?.journey == nil ? route : nil
        let routeID = activeRoute?.id
        guard location.timestamp != lastInputTimestamp || routeID != lastInputRouteID ||
                isNavigating != lastInputWasNavigating else {
            wasHidden = false
            return
        }

        let shownFrame = frame(at: now)
        let resumes = wasHidden && isNavigating && lastInputWasNavigating
        wasHidden = false
        let oldFrame = resumes ? nil : shownFrame
        let routeChanged = routeID != geometry?.id
        if routeChanged {
            geometry = activeRoute.map(RouteGeometry.init)
        }

        let projectedMatch = geometry.flatMap { geometry -> RouteMatch? in
            guard isNavigating,
                  let matchedRoute,
                  matchedRoute.routeID == geometry.id,
                  matchedRoute.locationTimestamp == location.timestamp,
                  !matchedRoute.isAmbiguous, matchedRoute.match.confidence >= 0.25 else { return nil }
            return matchedRoute.match
        }
        let accuracy = location.accuracy.isFinite ? max(0, location.accuracy) : 0
        let maximumMatchDistance = max(45, min(100, accuracy * 2.5))
        let acceptedMatch = projectedMatch.flatMap {
            $0.projection.distanceFromRoute <= maximumMatchDistance ? $0 : nil
        }
        let routeProjection = acceptedMatch?.projection

        let usableSpeed = Self.usableSpeed(from: location)
        let usableCourse = Self.usableCourse(from: location, speed: usableSpeed)
        let accuracyWeight = Self.accuracyWeight(location.accuracy)
        let matchWeight = acceptedMatch.map { min(1, max(0.2, $0.confidence)) } ?? 1
        let correctionWeight = 0.75 * accuracyWeight + 0.25 * matchWeight

        if let oldFrame {
            let elapsed = max(0, now.timeIntervalSince(anchorTime))
            let afterGap = elapsed > Self.signalGap
            if let routeProjection {
                let continuesRoute = !routeChanged && oldFrame.routeProgress != nil
                let currentProgress = continuesRoute
                    ? oldFrame.routeProgress ?? routeProjection.alongRoute
                    : routeProjection.alongRoute
                let fullError = routeProjection.alongRoute - currentProgress
                let measuredError = min(120, max(-120, fullError))
                let error = afterGap ? fullError
                    : measuredError * correctionWeight * Self.correctionShare(for: abs(measuredError))
                // Kotwica to punkt docelowy, a sprężyna zaczyna w pokazanym miejscu
                // i z pokazaną prędkością. Próbka nie wywołuje impulsu ruchu.
                let shownSpeed = continuesRoute ? displayedRouteSpeed(at: elapsed) : usableSpeed
                anchorProgress = currentProgress + error
                routeCorrection = Correction(offset: -error, velocity: shownSpeed - usableSpeed)
                progressFloor = continuesRoute && error > -Self.maximumHeldReversal ? currentProgress : nil
                anchorCoordinate = nil
                directCorrectionEast = Correction()
                directCorrectionNorth = Correction()
            } else {
                let shown = displayedVelocity(at: elapsed)
                let delta = Self.localDelta(from: oldFrame.coordinate, to: location.coordinate)
                let maxCorrection = afterGap ? Double.infinity : max(12, min(80, location.accuracy * 2))
                let length = hypot(delta.east, delta.north)
                let share = afterGap ? 1 : correctionWeight * Self.correctionShare(for: length)
                let scale = (length > maxCorrection ? maxCorrection / length : 1) * share
                let course = usableCourse ?? oldFrame.bearing ?? smoothedBearing
                let heading = (course ?? 0) * .pi / 180
                let nextSpeed = course == nil ? 0 : usableSpeed
                anchorCoordinate = Self.destination(from: oldFrame.coordinate,
                                                    east: delta.east * scale, north: delta.north * scale)
                anchorProgress = nil
                progressFloor = nil
                routeCorrection = Correction()
                directCorrectionEast = Correction(offset: -delta.east * scale,
                                                  velocity: shown.east - nextSpeed * sin(heading))
                directCorrectionNorth = Correction(offset: -delta.north * scale,
                                                   velocity: shown.north - nextSpeed * cos(heading))
            }
            anchorCourse = usableCourse ?? oldFrame.bearing ?? smoothedBearing
        } else {
            anchorCoordinate = location.coordinate
            anchorProgress = routeProjection?.alongRoute
            progressFloor = nil
            routeCorrection = Correction()
            directCorrectionEast = Correction()
            directCorrectionNorth = Correction()
            anchorCourse = usableCourse ?? routeProjection.flatMap { geometry?.bearing(at: $0.alongRoute) }
                ?? smoothedBearing
            smoothedBearing = resumes ? nil : anchorCourse
        }

        if routeChanged, let routeProjection, oldFrame == nil {
            anchorCoordinate = nil
            anchorProgress = routeProjection.alongRoute
        }
        anchorSpeed = usableSpeed
        // Po powrocie odczyt może mieć prawie sekundę, więc ruch liczy się od chwili pomiaru.
        anchorTime = resumes ? min(now, location.timestamp) : now
        lastInputTimestamp = location.timestamp
        lastInputRouteID = routeID
        lastInputWasNavigating = isNavigating
    }

    func frame(at now: Date = Date()) -> NavigationPuckFrame? {
        guard anchorTime != .distantPast else { return nil }
        let elapsed = max(0, now.timeIntervalSince(anchorTime))
        let routeProgress: Double?
        let coordinate: Coordinate
        let targetBearing: CLLocationDirection?

        if let geometry, let anchorProgress {
            let predicted = anchorProgress + anchorSpeed * Self.predictedDuration(elapsed, full: routePredictionDuration)
            let progress = min(geometry.length, max(0, progressFloor ?? 0,
                min(predicted, routePredictionLimit) + routeCorrection.offset(at: elapsed)))
            if let progressFloor { self.progressFloor = max(progressFloor, progress) }
            routeProgress = progress
            coordinate = geometry.coordinate(at: progress)
            targetBearing = geometry.bearing(at: progress) ?? anchorCourse
        } else if let anchorCoordinate {
            routeProgress = nil
            let movement = anchorCourse == nil ? 0 : anchorSpeed * Self.predictedDuration(elapsed)
            let moved = Self.destination(from: anchorCoordinate, distance: movement,
                                         bearing: anchorCourse ?? smoothedBearing ?? 0)
            coordinate = Self.destination(from: moved,
                                          east: directCorrectionEast.offset(at: elapsed),
                                          north: directCorrectionNorth.offset(at: elapsed))
            targetBearing = anchorSpeed > 0.8 ? anchorCourse : smoothedBearing ?? anchorCourse
        } else {
            return nil
        }

        let deltaTime = lastFrameTime.map { max(0, now.timeIntervalSince($0)) } ?? 0
        if deltaTime > Self.hiddenInterval { wasHidden = true }
        if let targetBearing {
            if let smoothedBearing, deltaTime > 0 {
                let factor = 1 - exp(-deltaTime / bearingSmoothingDuration)
                self.smoothedBearing = Self.smoothAngle(current: smoothedBearing,
                                                        target: targetBearing, factor: factor)
            } else {
                smoothedBearing = targetBearing
            }
        }
        lastFrameTime = now
        return NavigationPuckFrame(coordinate: coordinate, bearing: smoothedBearing,
                                   routeProgress: routeProgress)
    }

    /// Pozostały błąd próbki. Rozwiązanie sprężyny z tłumieniem krytycznym
    /// zależy tylko od czasu, więc wynik nie zależy od liczby klatek.
    private struct Correction {
        var offset = 0.0
        var velocity = 0.0

        func offset(at elapsed: TimeInterval) -> Double {
            let rate = NavigationPuckEngine.correctionRate
            return (offset + (velocity + rate * offset) * elapsed) * exp(-rate * elapsed)
        }

        func velocity(at elapsed: TimeInterval) -> Double {
            let rate = NavigationPuckEngine.correctionRate
            return (velocity - rate * (velocity + rate * offset) * elapsed) * exp(-rate * elapsed)
        }
    }

    /// Kilkumetrowa różnica to zwykle szum, więc wchodzi tylko w części.
    /// Duża oznacza prawdziwe przesunięcie i jest nadrabiana w całości.
    private static func correctionShare(for error: Double) -> Double {
        0.6 + 0.4 * min(1, max(0, (error - 10) / 20))
    }

    private var routePredictionDuration: TimeInterval { max(Self.fullPredictionDuration, signalLoss.duration) }

    private var routePredictionLimit: Double {
        max(anchorProgress ?? 0, signalLoss.limit ?? .infinity)
    }

    private static func predictedDuration(_ elapsed: TimeInterval,
                                          full: TimeInterval = fullPredictionDuration) -> TimeInterval {
        let fade = min(1, max(0, (elapsed - full) / predictionFadeDuration))
        return min(elapsed, full) + predictionFadeDuration * (fade - fade * fade / 2)
    }

    private static func predictionRate(_ elapsed: TimeInterval,
                                       full: TimeInterval = fullPredictionDuration) -> Double {
        1 - min(1, max(0, (elapsed - full) / predictionFadeDuration))
    }

    private func displayedRouteSpeed(at elapsed: TimeInterval) -> Double {
        let predicted = (anchorProgress ?? 0)
            + anchorSpeed * Self.predictedDuration(elapsed, full: routePredictionDuration)
        let predictedSpeed = predicted < routePredictionLimit
            ? anchorSpeed * Self.predictionRate(elapsed, full: routePredictionDuration) : 0
        let speed = predictedSpeed + routeCorrection.velocity(at: elapsed)
        // Strzałka przytrzymana na granicy cofania stoi, a nie jedzie wstecz.
        return progressFloor == nil ? speed : max(0, speed)
    }

    private func displayedVelocity(at elapsed: TimeInterval) -> (east: Double, north: Double) {
        let heading = (anchorCourse ?? 0) * .pi / 180
        if anchorProgress != nil {
            let speed = displayedRouteSpeed(at: elapsed)
            let direction = (smoothedBearing ?? anchorCourse ?? 0) * .pi / 180
            return (speed * sin(direction), speed * cos(direction))
        }
        let speed = anchorCourse == nil ? 0 : anchorSpeed * Self.predictionRate(elapsed)
        return (speed * sin(heading) + directCorrectionEast.velocity(at: elapsed),
                speed * cos(heading) + directCorrectionNorth.velocity(at: elapsed))
    }

    private static func usableSpeed(from location: NavigationLocation) -> CLLocationSpeed {
        guard location.speed.isFinite, location.speed >= 0,
              location.speedAccuracy < 0 || location.speedAccuracy <= 8 else { return 0 }
        return min(location.speed, 85)
    }

    private static func usableCourse(from location: NavigationLocation,
                                     speed: CLLocationSpeed) -> CLLocationDirection? {
        guard speed > 0.8, location.course.isFinite, location.course >= 0,
              location.course <= 360,
              location.courseAccuracy < 0 || location.courseAccuracy <= 45 else { return nil }
        return normalized(location.course)
    }

    private static func accuracyWeight(_ accuracy: CLLocationAccuracy) -> Double {
        guard accuracy.isFinite, accuracy >= 0 else { return 0.5 }
        if accuracy < 8 { return 0.9 }
        if accuracy < 20 { return 0.7 }
        if accuracy < 40 { return 0.4 }
        return 0.15
    }

    private static func localDelta(from start: Coordinate, to end: Coordinate) -> (east: Double, north: Double) {
        let latitude = (start.latitude + end.latitude) * 0.5 * .pi / 180
        let longitudeDelta = (end.longitude - start.longitude + 540)
            .truncatingRemainder(dividingBy: 360) - 180
        return (longitudeDelta * 111_320 * cos(latitude),
                (end.latitude - start.latitude) * 110_574)
    }

    private static func destination(from coordinate: Coordinate, distance: Double,
                                    bearing: CLLocationDirection) -> Coordinate {
        guard distance > 0 else { return coordinate }
        let earthRadius = 6_371_000.0
        let angularDistance = distance / earthRadius
        let bearingRadians = bearing * .pi / 180
        let latitude = coordinate.latitude * .pi / 180
        let longitude = coordinate.longitude * .pi / 180
        let destinationLatitude = asin(sin(latitude) * cos(angularDistance) +
                                      cos(latitude) * sin(angularDistance) * cos(bearingRadians))
        let destinationLongitude = longitude + atan2(
            sin(bearingRadians) * sin(angularDistance) * cos(latitude),
            cos(angularDistance) - sin(latitude) * sin(destinationLatitude))
        return Coordinate(latitude: destinationLatitude * 180 / .pi,
                          longitude: (destinationLongitude * 180 / .pi + 540)
                            .truncatingRemainder(dividingBy: 360) - 180)
    }

    private static func destination(from coordinate: Coordinate, east: Double, north: Double) -> Coordinate {
        let distance = hypot(east, north)
        guard distance > 0 else { return coordinate }
        return destination(from: coordinate, distance: distance,
                           bearing: atan2(east, north) * 180 / .pi)
    }

    private static func smoothAngle(current: Double, target: Double, factor: Double) -> Double {
        var delta = (target - current).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return normalized(current + delta * factor)
    }

    private static func normalized(_ angle: Double) -> Double {
        (angle + 360).truncatingRemainder(dividingBy: 360)
    }
}
