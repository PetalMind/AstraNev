import CoreLocation
import Foundation

@MainActor
final class LocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocation: ((CLLocation) -> Void)?
    var onHeading: ((CLHeading) -> Void)?
    var onAuthorization: ((CLAuthorizationStatus) -> Void)?
    var onFailure: ((Error) -> Void)?
    /// `true` when the user shares only an approximate area, which cannot guide a journey.
    var onReducedAccuracy: ((Bool) -> Void)?
    private var locationWaiters: [UUID: CheckedContinuation<CLLocation?, Never>] = [:]
    private var appliedPolicy: LocationPolicy?
    private var appIsForeground = true
    private var headingUpdatesEnabled = false

    override init() {
        super.init()
        manager.delegate = self
    }

    func prepareAuthorization() {
        guard manager.authorizationStatus == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    func apply(_ policy: LocationPolicy, appIsForeground: Bool) {
        let previousPolicy = appliedPolicy
        let changed = appliedPolicy != policy || self.appIsForeground != appIsForeground
        appliedPolicy = policy
        self.appIsForeground = appIsForeground

        guard changed else {
            applyBackgroundLocationSettings(manager.authorizationStatus)
            setHeadingUpdatesEnabled(policy.updatesHeading)
            return
        }

        // Preserve the foreground-started location session when locking the
        // phone. Stopping and restarting it in the background can lose delivery.
        if NavigationBackgroundLocationPolicy.preservesContinuousSession(previous: previousPolicy, next: policy) {
            configure(policy)
            applyBackgroundLocationSettings(manager.authorizationStatus)
            setHeadingUpdatesEnabled(policy.updatesHeading)
            return
        }
        manager.stopUpdatingLocation()
        switch policy.demand {
        case .stopped:
            applyBackgroundLocationSettings(manager.authorizationStatus)
        case .oneShot:
            configure(policy)
            applyBackgroundLocationSettings(manager.authorizationStatus)
            if canUseLocationServices {
                manager.requestLocation()
            }
        case .continuous:
            configure(policy)
            applyBackgroundLocationSettings(manager.authorizationStatus)
            if canUseLocationServices {
                manager.startUpdatingLocation()
            }
        }
        setHeadingUpdatesEnabled(policy.updatesHeading)
    }

    func requestCurrentLocation() {
        guard canUseLocationServices else { prepareAuthorization(); return }
        manager.requestLocation()
    }

    func freshLocation(precise: Bool = false) async -> CLLocation? {
        guard canUseLocationServices else { prepareAuthorization(); return nil }
        // Preserve the stronger accuracy policy of active navigation.
        if precise, appliedPolicy?.demand != .continuous { manager.desiredAccuracy = kCLLocationAccuracyBest }
        defer {
            if precise, let policy = appliedPolicy { configure(policy) }
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            guard !Task.isCancelled else { return nil }
            return await withCheckedContinuation { continuation in
                locationWaiters[id] = continuation
                manager.requestLocation()
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(10))
                    self?.locationWaiters.removeValue(forKey: id)?.resume(returning: nil)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.locationWaiters.removeValue(forKey: id)?.resume(returning: nil)
            }
        }
    }

    private func completeLocationWaiters(with location: CLLocation?) {
        let waiters = locationWaiters.values
        locationWaiters.removeAll()
        for waiter in waiters { waiter.resume(returning: location) }
    }

    func stop() {
        appliedPolicy = .stopped
        manager.stopUpdatingLocation()
        applyBackgroundLocationSettings(manager.authorizationStatus)
#if os(iOS)
        manager.stopUpdatingHeading()
#endif
    }

    func setHeadingUpdatesEnabled(_ enabled: Bool) {
#if os(iOS)
        guard enabled, CLLocationManager.headingAvailable() else {
            manager.stopUpdatingHeading()
            headingUpdatesEnabled = false
            return
        }
        guard !headingUpdatesEnabled else { return }
        headingUpdatesEnabled = true
        manager.startUpdatingHeading()
#else
        headingUpdatesEnabled = false
#endif
    }

    private var canUseLocationServices: Bool {
#if os(macOS)
        manager.authorizationStatus == .authorizedAlways
#else
        manager.authorizationStatus == .authorizedWhenInUse ||
            manager.authorizationStatus == .authorizedAlways
#endif
    }

    private func configure(_ policy: LocationPolicy) {
        switch policy.accuracy {
        case .hundredMeters:
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        case .nearestTenMeters:
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        case .bestForNavigation:
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        }
        manager.distanceFilter = policy.distanceFilter
        switch policy.activity {
        case .other: manager.activityType = .other
        case .automotiveNavigation: manager.activityType = .automotiveNavigation
        case .otherNavigation: manager.activityType = .otherNavigation
        case .fitness: manager.activityType = .fitness
        }
    }

    var backgroundLocationModeEnabled: Bool {
#if os(iOS)
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        return modes.contains("location")
#else
        return false
#endif
    }

    func requestTransitBackgroundAuthorization() -> Bool {
#if os(iOS)
        guard backgroundLocationModeEnabled else { return false }
        if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
            applyBackgroundLocationSettings(manager.authorizationStatus)
            return true
        }
        prepareAuthorization()
#endif
        return false
    }

    func stopBackgroundNavigationUpdates() {
#if os(iOS)
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
        manager.pausesLocationUpdatesAutomatically = true
#endif
    }

    private func applyBackgroundLocationSettings(_ authorization: CLAuthorizationStatus) {
#if os(iOS)
        let enabled = NavigationBackgroundLocationPolicy.allowsDelivery(
            demandIsContinuous: appliedPolicy?.demand == .continuous,
            navigationAllowsBackground: appliedPolicy?.allowsBackgroundUpdates == true,
            authorization: authorization, backgroundModeEnabled: backgroundLocationModeEnabled)
        guard enabled else { stopBackgroundNavigationUpdates(); return }
        // Configure this while the navigation session is still in the foreground.
        // The energy policy turns delivery off on stop/arrival and during browsing.
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
#endif
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor [weak self] in
            // The system may deliver several fixes at once after a pause; each belongs to the trace.
            for item in locations { self?.onLocation?(item) }
            if location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 70,
               abs(location.timestamp.timeIntervalSinceNow) <= 15 {
                self?.completeLocationWaiters(with: location)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        Task { @MainActor [weak self] in self?.onHeading?(newHeading) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let isReduced = manager.accuracyAuthorization == .reducedAccuracy
        Task { @MainActor [weak self] in
            self?.onReducedAccuracy?(isReduced && (status == .authorizedWhenInUse || status == .authorizedAlways))
            self?.applyBackgroundLocationSettings(status)
            self?.onAuthorization?(status)
            self?.reapplyCurrentPolicy()
        }
    }

#if os(iOS)
    /// Precise location is granted for this launch only; a permanent change needs Settings.
    func requestFullAccuracy(completion: @escaping @MainActor (Bool) -> Void) {
        guard canUseLocationServices else { prepareAuthorization(); completion(false); return }
        guard manager.accuracyAuthorization == .reducedAccuracy else { completion(true); return }
        manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Navigation") { @Sendable [weak self] _ in
            Task { @MainActor in
                completion(self?.manager.accuracyAuthorization == .fullAccuracy)
            }
        }
    }
#endif

    private func reapplyCurrentPolicy() {
        guard let appliedPolicy else { return }
        self.appliedPolicy = nil
        apply(appliedPolicy, appIsForeground: appIsForeground)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.onFailure?(error)
            self?.completeLocationWaiters(with: nil)
        }
    }
}
