import SwiftUI

extension ContentView {
    func openFuelEntry(for identity: PlaceIdentity) {
        let stationID: String
        if identity.provider == .openStreetMap, let type = identity.osmType, let id = identity.externalID {
            stationID = "\(type)/\(id)"
        } else {
            stationID = identity.cacheKey
        }
        fuelStopEntryCandidates = [FuelStopStation(id: stationID, identity: identity)]
#if os(iOS)
        placeStore.selectedMapPlaces = []
        showsFuelStopEntry = true
#else
        openFuelEntryAfterPlaceDismiss = true
        placeStore.selectedMapPlaces = []
#endif
    }

    var fuelStopMonitoringKey: String {
        let active = scenePhase == .active && appRouter.sheet == nil && !showsFuelStopEntry &&
            navigationStore.state.transportMode == .car && energyStore.selectedVehicle?.powertrain != .electric
        return "\(active)/\(energyStore.selectedVehicle?.id.uuidString ?? "none")"
    }

    func monitorFuelStops() async {
        fuelStopStore.reset()
        guard fuelStopMonitoringKey.hasPrefix("true/"), energyStore.selectedVehicle != nil else { return }
        while !Task.isCancelled {
            let fix: NavigationLocation?
            if isNavigating, let current = navigationStore.state.location,
               (0...10).contains(Date().timeIntervalSince(current.timestamp)), current.accuracy <= 30 {
                fix = current
            } else {
                fix = await navigationStore.freshFuelLocation()
            }
            guard !Task.isCancelled else { return }
            let nearby = await fuelStopStore.refresh(location: fix)
            do { try await Task.sleep(for: .seconds(nearby ? 20 : 60)) } catch { return }
        }
    }

    @ViewBuilder var fuelStopMapControl: some View {
        if !fuelStopStore.candidates.isEmpty {
            Button {
                fuelStopEntryCandidates = fuelStopStore.candidates
                showsFuelStopEntry = true
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "fuelpump.fill")
                    Text("Tankowanie")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.astraOnAccent)
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .contentShape(Capsule())
                .astraGlass(Capsule(), tint: .accentColor, interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dodaj tankowanie")
            .accessibilityHint(fuelStopStore.candidates.count == 1
                ? "Rozpoznana stacja: \(fuelStopStore.candidates[0].identity.name)"
                : "Wybierz stację, na której tankujesz")
            .help("Dodaj tankowanie na stacji")
        }
    }

    @ViewBuilder func routeEnergyCostCaption(_ route: NavigationRoute) -> some View {
        if navigationStore.state.transportMode == .car,
           let estimate = energyStore.estimate(vehicleID: energyStore.selectedVehicle?.id,
               kilometers: route.distance / 1000, trips: placeStore.trips) {
            let quantity = estimate.components.map { "~\(EnergyNumber.text($0.quantity)) \($0.kind.unit)" }.joined(separator: " + ")
            Label("\(quantity) · ~\(EnergyNumber.money(estimate.cost))", systemImage: "fuelpump.fill")
                .font(.footnote.weight(.medium)).foregroundStyle(Color.naviTextSecondary)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder func routeEnergyPreview(_ route: NavigationRoute) -> some View {
        Button { appRouter.present(.energy) } label: {
            if let vehicle = energyStore.selectedVehicle {
                if let estimate = energyStore.estimate(vehicleID: vehicle.id,
                    kilometers: route.distance / 1000, trips: placeStore.trips) {
                    VStack(alignment: .leading, spacing: 10) {
                        AstraRow("Koszt przejazdu", subtitle: vehicle.name,
                                 symbol: "fuelpump.fill", tint: .astraSuccess)
                        EnergyCostLabel(estimate: estimate)
                        Text("Szacunek ze średniego zużycia i ostatnich cen. Nie uwzględnia warunków na tej trasie.")
                            .font(.caption)
                            .foregroundStyle(Color.naviTextSecondary)
                            .multilineTextAlignment(.leading)
                    }
                    .astraCard(padding: 14)
                } else {
                    AstraRow(vehicle.name, subtitle: "Brak danych paliwa do oszacowania kosztu",
                             symbol: "fuelpump.fill", tint: .astraSuccess)
                        .astraCard(padding: 14)
                }
            } else {
                AstraRow("Oblicz koszt jazdy", subtitle: "Dodaj pojazd i jego zużycie",
                         symbol: "fuelpump.fill", tint: .astraSuccess)
                    .astraCard(padding: 14)
            }
        }
        .buttonStyle(.astraPress)
    }
}
