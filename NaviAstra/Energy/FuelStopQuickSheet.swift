import SwiftUI

struct FuelStopQuickSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: EnergyStore
    let stations: [FuelStopStation]
    let trips: [TripRecord]
    let onSaved: () -> Void
    @State private var selected: FuelStopStation?
    @State private var addingVehicle = false

    private var vehicle: EnergyVehicle? {
        if let selected = store.selectedVehicle, selected.powertrain != .electric { return selected }
        return store.vehicles.first { $0.powertrain != .electric }
    }

    var body: some View {
        Group {
            if let vehicle, let station = selected ?? (stations.count == 1 ? stations.first : nil) {
                EnergyEntryEditor(store: store, vehicle: vehicle, original: nil,
                                  coordinate: station.identity.coordinate, trips: trips, suggestedStation: station,
                                  onSaved: onSaved)
            } else {
                NavigationStack {
                    ScrollView {
                        Group {
                            if vehicle == nil { missingVehicle } else { stationList }
                        }
                        .padding(18)
                        .astraReadableColumn()
                    }
                    .astraScreen(tint: .astraSuccess)
                    .navigationTitle(vehicle == nil ? "Tankowanie" : "Na której stacji tankujesz?")
#if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
#endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Anuluj", systemImage: "xmark") { dismiss() }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $addingVehicle) { EnergyVehicleEditor(store: store, original: nil) }
    }

    private var missingVehicle: some View {
        AstraEmptyState("Dodaj pojazd do tankowania",
                        message: "Tankowanie wymaga pojazdu spalinowego lub hybrydowego. Wybrana stacja zostanie zachowana.",
                        symbol: "car.side.fill", tint: .astraSuccess) {
            AstraActionButton("Dodaj pojazd", symbol: "plus") { addingVehicle = true }
        }
        .astraPlate(radius: AstraGlass.Radius.sheet)
    }

    private var stationList: some View {
        let sorted = stations.sorted {
            let order = $0.identity.name.localizedStandardCompare($1.identity.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        return VStack(spacing: 0) {
            ForEach(sorted) { station in
                Button { selected = station } label: {
                    AstraRow(station.identity.name, symbol: "fuelpump.fill", tint: .astraSuccess)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.astraPress)
                if station.id != sorted.last?.id { AstraRowDivider() }
            }
        }
        .padding(.horizontal, 14)
        .astraPlate(radius: AstraGlass.Radius.card)
    }
}
