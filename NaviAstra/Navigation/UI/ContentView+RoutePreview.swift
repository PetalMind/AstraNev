import SwiftUI
import AVFoundation
#if os(iOS)
import UIKit
#endif

extension ContentView {
    var maneuverCard: some View {
        let maneuver = navigationStore.state.progress?.nextManeuver
        let maneuverDistance = navigationStore.state.progress?.distanceToNextManeuver ?? .infinity
        let guidanceDistance = maneuverDistance.isFinite
            ? maneuverDistance
            : (navigationStore.state.progress?.remainingDistance ?? .infinity)
#if os(iOS)
        let isImmediate = currentStepGuidanceIsImmediate
#else
        let isImmediate = guidanceDistance <= (navigationStore.state.guidanceQuality?.immediateDistance ?? 25)
#endif
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 15) {
                ManeuverLens(maneuver: maneuver, size: 68)

                VStack(alignment: .leading, spacing: 2) {
                    Text(navigationStore.state.status == .rerouting
                         ? "Przeliczanie trasy…"
                         : (isImmediate ? "Teraz" : (guidanceDistance.isFinite ? distance(guidanceDistance) : "—")))
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(isImmediate ? Color.accentColor : Color.naviTextPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(maneuver?.displayInstruction ?? "Kontynuuj do celu")
                        .font(.headline)
                        .foregroundStyle(Color.naviTextPrimary)
                        .lineLimit(2)

                    if let streetLine = maneuver?.streetLine {
                        Text(streetLine)
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 6) {
                    if guidanceDistance.isFinite, guidanceDistance <= 25 {
                        Text(distance(guidanceDistance))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.naviTextSecondary)
                    }
#if !os(iOS)
                    laneGuidance
#endif
                }
            }

#if os(iOS)
            if let notices = maneuver?.information?.notices, !notices.isEmpty {
                Label(notices.joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.astraWarning)
            }
#else
            if let maneuver { ManeuverInformationView(maneuver: maneuver) }
#endif

            if let maneuver = navigationStore.state.progress?.nextManeuver,
               let exitNumber = maneuver.exitNumber {
                AstraBadge(title: ["Zjazd \(exitNumber)", maneuver.exitRoad,
                                   maneuver.exitToward.map { "kierunek \($0)" }]
                               .compactMap { $0 }.joined(separator: " · "),
                           symbol: "arrow.up.right.square", tint: .astraRoute)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // This dock belongs to the measured map panel, so the camera keeps the route above it.
    var navigationRoadAlertsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
#if !os(iOS)
            // W iOS znak lub kontrola ma pasek nad panelem.
            navigationRoadSafetyBanner
#endif
            navigationTrafficIncidentBanner
#if !os(iOS)
            navigationRoadDataFooter
#endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

#if os(iOS)
    /// Ostrzeżenia widoczne przez całą jazdę, w kolejności napotkania na trasie.
    var drivingAlertBanners: some View {
        let hazard = upcomingRouteHazard
        let traveled = navigationStore.state.roadAlertRouteDistance
        // Komunikat o wjeździe do strefy trwa kilka sekund i dotyczy bieżącego miejsca.
        let showsZone = Date() < navigationStore.state.roadZoneNoticeExpiresAt ?? .distantPast
        let signDistance = showsZone ? 0 : nextNavigationRoadSafetyAlert?.distanceAlongRoute ?? .infinity
        let hazardIsFirst = hazard.map { max(traveled, $0.start) <= max(traveled, signDistance) } ?? false

        return VStack(alignment: .leading, spacing: 8) {
            ForEach(hazardIsFirst ? [true, false] : [false, true], id: \.self) { showsHazard in
                if !showsHazard {
                    navigationRoadSafetyBanner
                } else if let hazard {
                    routeHazardBanner(hazard, distanceAhead: max(0, hazard.start - traveled))
                }
            }
        }
    }

    private func routeHazardBanner(_ hazard: RouteHazard, distanceAhead: Double) -> some View {
        NavigationAlertDisclosure(
            title: hazard.category.mapLabel,
            distanceText: distanceAhead < 10 ? "tutaj" : distance(distanceAhead),
            distance: distanceAhead,
            details: trafficIncidentDetails(hazard.incident),
            tint: .astraDanger,
            cornerRadius: AstraGlass.Radius.tile,
            symbol: AstraIconTile(symbol: hazard.category.mapSymbolName, tint: .astraDanger,
                                  size: 34, filled: true),
            isCritical: true)
            .id("\(navigationStore.state.route?.id.uuidString ?? "no-route")-\(hazard.id)")
    }
#endif

    @ViewBuilder
    var navigationTrafficIncidentBanner: some View {
        if isNavigating, navigationStore.state.transportMode == .car,
           let progress = navigationStore.state.progress,
           let incident = nextRouteTrafficIncident,
           let alert = incident.visualAlert,
           let incidentDistance = incident.distanceAlongRoute {
            let remainingDistance = max(0, incidentDistance - progress.traveledDistance)
            let incidentDetails = trafficIncidentDetails(incident)
            NavigationAlertDisclosure(
                title: alert.title,
                distanceText: distance(remainingDistance),
                distance: remainingDistance,
                details: incidentDetails,
                tint: incident.isRoadClosure ? .astraDanger : .astraWarning,
                cornerRadius: AstraGlass.Radius.tile,
                symbol: AstraIconTile(symbol: alert.symbolName,
                                      tint: incident.isRoadClosure ? .astraDanger : .astraWarning,
                                      size: 34, filled: true))
                .id("\(navigationStore.state.route?.id.uuidString ?? "no-route")-\(incident.id)")
        }
    }

    private func trafficIncidentDetails(_ incident: TrafficIncident) -> [String] {
        var details = [incident.severity.mapLabel] + incident.detailDescriptions
        if let delay = incident.routingDelaySeconds, delay > 0 {
            details.append("Opóźnienie około \(max(1, Int((Double(delay) / 60).rounded()))) min")
        }
        details += incident.community?.labels ?? []
        details.append("Źródło: " + incident.sources.map(\.title).joined(separator: ", "))
        if let updated = incident.sourceUpdatedAt {
            details.append("Stan źródła: " + updated.formatted(.dateTime.locale(Locale(identifier: "pl_PL")).day().month().hour().minute()))
        }
        return details
    }

    @ViewBuilder
    var navigationRoadDataFooter: some View {
        if case .loading = navigationStore.state.roadSafetyStatus,
           showsRoadSafetyLoadingStatus {
            Label("Pobieranie ostrzeżeń…", systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.naviTextSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        } else if case .partial(let message) = navigationStore.state.roadSafetyStatus {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.naviTextSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        } else if case .unavailable = navigationStore.state.roadSafetyStatus {
            Label("Ostrzeżenia drogowe niedostępne", systemImage: "wifi.slash")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.naviTextSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var showsRoadSafetyLoadingStatus: Bool {
#if os(iOS)
        !(isNavigating && isOnRoadDrivingLeg)
#else
        true
#endif
    }

    var nextRouteTrafficIncident: TrafficIncident? {
        guard let route = navigationStore.state.route,
              let progress = navigationStore.state.progress,
              progress.geometryRouteID == route.id else { return nil }
        let traveledDistance = progress.traveledDistance
#if os(iOS)
        // To zdarzenie ma już własny pasek nad panelem.
        let presentedHazardID = upcomingRouteHazard?.id
#else
        let presentedHazardID: String? = nil
#endif
        return SafetyAlertEngine.alerts(in: navigationStore.state.traffic?.incidents ?? [])
            .filter { incident in
                guard incident.id != presentedHazardID, incident.visualAlert != nil,
                      let distance = incident.distanceAlongRoute else { return false }
                return distance > traveledDistance && distance <= traveledDistance + 12_000
            }
            .min { ($0.distanceAlongRoute ?? .infinity) < ($1.distanceAlongRoute ?? .infinity) }
    }

    var transitNavigationHeader: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            transitNavigationHeaderContent(at: context.date)
        }
    }

    func transitNavigationHeaderContent(at date: Date) -> some View {
        let leg = activeTransitLeg
        let tracking = leg.flatMap { transitProgress(for: $0) }
        let isWalking = leg?.mode.uppercased() == "WALK"
        let liveNextStop = liveTransitTripDetails?.tripID == leg?.tripID
            ? liveTransitTripDetails?.nextStops.first { $0.arrival > date } : nil
        let liveTrackedStop = tracking?.nextStop.flatMap { trackedStop in
            liveTransitTripDetails?.tripID == leg?.tripID
                ? liveTransitTripDetails?.nextStops.first(where: { $0.stopID == trackedStop.stopID }) : nil
        }
        let nextStop = tracking?.nextStop ?? liveNextStop ?? leg?.transitStops.first { $0.arrival > date }
        let waitingForDeparture = !isWalking && tracking?.isOnVehicle != true && (leg?.departure ?? date) > date
        let walkingTime = leg.flatMap { transitWalkingRemainingTime(for: $0, at: date) }
        let title: String
        if isWalking {
            title = "Idź do \(leg?.to ?? "przystanku")"
        } else if waitingForDeparture {
            title = "Wsiądź na \(leg?.from ?? "przystanku")"
        } else if tracking?.isOnVehicle == true, tracking?.stopsUntilAlighting == 1 {
            title = "Wysiadaj na \(leg?.to ?? "następnym przystanku")"
        } else {
            title = "Następny · \(nextStop?.name ?? leg?.to ?? "przystanek")"
        }
        let eta: String
        if isWalking {
            eta = walkingTime.map(time) ?? "Trasa niedostępna"
        } else if waitingForDeparture {
            eta = transitETA(leg?.departure ?? date, now: date)
        } else if let liveTrackedStop {
            eta = transitETA(liveTrackedStop.arrival, now: date)
        } else if let nextStop {
            eta = transitETA(nextStop.arrival, now: date)
        } else {
            eta = "—"
        }

        let subtitle: String
        if isWalking {
            subtitle = walkingTime.map { "Pieszo · około \(time($0))" } ?? "Dojście: trasa niedostępna"
        } else if tracking?.isOnVehicle == true {
            subtitle = "Linia \(leg?.line ?? "MPK") · wysiadka: \(leg?.to ?? "cel") · \(tracking?.stopsUntilAlighting ?? 0) przyst."
        } else {
            subtitle = "Linia \(leg?.line ?? "MPK") · kierunek \(leg?.to ?? "")"
        }

        return HStack(spacing: 13) {
            if let leg, !isWalking {
                AstraLineBadge(line: leg.line ?? "MPK",
                               color: mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback),
                               large: true)
            } else {
                AstraIconTile(symbol: "figure.walk", size: 44, filled: true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.naviTextPrimary)
                Text(subtitle).font(.footnote).foregroundStyle(Color.naviTextSecondary)
            }
            .lineLimit(2)
            Spacer(minLength: 0)
            AstraMetric(value: eta,
                        caption: waitingForDeparture ? "do odjazdu" : "do przystanku",
                        alignment: .trailing)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .astraPanel(radius: AstraGlass.Radius.sheet, density: 0.6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    var laneGuidance: some View {
#if os(iOS)
        if isOnRoadDrivingLeg, navigationStore.state.status != .rerouting,
           let guidance = navigationStore.state.laneGuidance {
            LaneGuidanceRoadView(guidance: guidance)
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
        }
#else
        if let lanes = navigationStore.state.progress?.nextManeuver?.lanes, !lanes.isEmpty {
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    ForEach(lanes) { lane in laneGuidanceCell(lane) }
                }
                if let guidance = navigationStore.state.laneGuidance {
                    Text(guidance.instruction).font(.caption.weight(.medium))
                }
            }
            .padding(5)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(laneGuidanceAccessibilityLabel(lanes))
        }
#endif
    }

    private func laneGuidanceCell(_ lane: TurnLaneGuidance) -> some View {
        let indications = lane.indications.isEmpty ? ["unknown"] : lane.indications
        return HStack(spacing: indications.count > 1 ? 0 : 1) {
            ForEach(Array(indications.enumerated()), id: \.offset) { item in
                let indication = item.element
                let isActive = lane.active && indicationMatches(indication, lane.activeIndications)
                let isValid = !isActive && lane.valid && indicationMatches(indication, lane.validIndications)
                Image(systemName: laneArrowSymbol(for: indication))
                    .font(.system(size: indications.count > 1 ? 12 : 16, weight: .bold))
                    .foregroundStyle(isActive ? Color.white :
                                        isValid ? Color.accentColor : Color.naviTextSecondary.opacity(0.58))
                    .frame(width: indications.count > 1 ? 18 : 22, height: 28)
                    .background(isActive ? Color.accentColor :
                                    isValid ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.035),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.horizontal, indications.count > 1 ? 2 : 4)
        .frame(minWidth: indications.count > 1 ? 40 : 30, minHeight: 34)
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(lane.active ? Color.accentColor :
                            lane.valid ? Color.accentColor.opacity(0.42) : Color.clear,
                        lineWidth: lane.active ? 1.2 : 0.8)
        }
        .accessibilityLabel(laneCellAccessibilityLabel(lane))
    }

    private func laneGuidanceAccessibilityLabel(_ lanes: [TurnLaneGuidance]) -> String {
        let activeCount = lanes.filter(\.active).count
        let activeText = activeCount > 0
            ? ", " + String(activeCount) + " " + (activeCount == 1 ? "preferowany pas" : "preferowane pasy")
            : ", brak oznaczonego preferowanego pasa"
        return String(lanes.count) + " " + (lanes.count == 1 ? "pas" : "pasy") + activeText
    }

    private func laneCellAccessibilityLabel(_ lane: TurnLaneGuidance) -> String {
        let directions = lane.indications.map(laneDirectionLabel).joined(separator: ", ")
        let status = lane.active ? "preferowany" : (lane.valid ? "dopuszczalny" : "niedopuszczalny")
        return "Pas " + String(lane.id + 1) + ", "
            + (directions.isEmpty ? "kierunek nieokreślony" : directions) + ", " + status
    }

    private func indicationMatches(_ indication: String, _ selected: [String]) -> Bool {
        let key = laneDirectionKey(indication)
        guard key != "unknown" else { return false }
        guard !selected.isEmpty else { return true }
        return selected.contains { laneDirectionKey($0) == key }
    }

    private func laneDirectionKey(_ indication: String) -> String {
        let value = indication.lowercased().replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        if value.contains("uturn") || value.contains("u_turn") || value.contains("reverse") {
            if value.contains("right") { return "reverse_right" }
            if value.contains("left") { return "reverse_left" }
            return "reverse"
        }
        if value.contains("merge") && value.contains("left") { return "merge_left" }
        if value.contains("merge") && value.contains("right") { return "merge_right" }
        if value.contains("sharp") && value.contains("left") { return "sharp_left" }
        if value.contains("sharp") && value.contains("right") { return "sharp_right" }
        if value.contains("slight") && value.contains("left") { return "slight_left" }
        if value.contains("slight") && value.contains("right") { return "slight_right" }
        if value.contains("left") { return "left" }
        if value.contains("right") { return "right" }
        if value.contains("through") || value.contains("straight") || value == "none" {
            return "through"
        }
        return "unknown"
    }

    private func laneArrowSymbol(for indication: String) -> String {
        switch laneDirectionKey(indication) {
        case "sharp_left", "left", "slight_left": return "arrow.turn.up.left"
        case "through": return "arrow.up"
        case "slight_right", "right", "sharp_right": return "arrow.turn.up.right"
        case "reverse_left", "reverse": return "arrow.uturn.left"
        case "reverse_right": return "arrow.uturn.right"
        case "merge_left", "merge_right": return "arrow.merge"
        default: return "questionmark"
        }
    }

    private func laneDirectionLabel(_ indication: String) -> String {
        switch laneDirectionKey(indication) {
        case "sharp_left": return "ostro w lewo"
        case "left": return "w lewo"
        case "slight_left": return "lekko w lewo"
        case "through": return "prosto"
        case "slight_right": return "lekko w prawo"
        case "right": return "w prawo"
        case "sharp_right": return "ostro w prawo"
        case "reverse_left": return "zawracanie w lewo"
        case "reverse_right": return "zawracanie w prawo"
        case "reverse": return "zawracanie"
        case "merge_left": return "włączenie w lewo"
        case "merge_right": return "włączenie w prawo"
        default: return "kierunek nieokreślony"
        }
    }

    var destinationCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            AstraSectionHeader("Planowanie trasy", symbol: "arrow.triangle.turn.up.right.diamond.fill") {
                HStack(spacing: 4) {
                    AstraIconButton(destinationExpanded ? "Zwiń" : "Rozwiń",
                                    symbol: destinationExpanded ? "chevron.down" : "chevron.up", size: 36) {
                        withAnimation(reduceMotion ? nil : AstraGlass.spring) { destinationExpanded.toggle() }
                    }
                    AstraIconButton("Zamknij", symbol: "xmark", size: 36) { navigationStore.stop() }
                }
            }
            routeEndpointFields
            AstraActionButton("Wyznacz trasę", symbol: "arrow.triangle.turn.up.right.diamond.fill") {
                Task { await navigationStore.planRoute() }
            }
            if destinationExpanded, let destination = navigationStore.state.destination {
                HStack(spacing: 10) {
                    AstraActionButton("Zapisz", symbol: "heart", kind: .secondary) {
                        isSavingPlace = true
                        favoriteName = destination.name
                    }
                    if let url = URL(string: "https://maps.apple.com/?ll=\(destination.coordinate.latitude),\(destination.coordinate.longitude)") {
                        ShareLink(item: url) {
                            AstraActionLabel(title: "Udostępnij", symbol: "square.and.arrow.up", kind: .secondary)
                        }
                        .buttonStyle(.astraPress)
                    }
                }
                if isSavingPlace {
                    HStack(spacing: 10) {
                        TextField("Nazwa miejsca", text: $favoriteName)
                            .padding(.horizontal, 16)
                            .frame(minHeight: AstraGlass.target)
                            .astraPlate(in: Capsule())
                        Menu("Zapisz jako") {
                            ForEach(PlaceKind.allCases, id: \.self) { kind in
                                Button(kind.title) { saveCurrentPlace(as: kind); isSavingPlace = false }
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .astraPanel(radius: AstraGlass.Radius.sheet)
        .gesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height < -40 { destinationExpanded = true }
            if value.translation.height > 40 { destinationExpanded = false }
        })
    }

    var routeCalculatingCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ProgressView().controlSize(.large)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wyznaczanie trasy…").font(.headline)
                    if let destination = navigationStore.state.destination {
                        Text(destination.name)
                            .font(.subheadline)
                            .foregroundStyle(Color.naviTextSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                AstraIconButton("Anuluj", symbol: "xmark") { navigationStore.stop() }
            }
            if navigationStore.state.destination != nil {
                transportSelector
            }
        }
        .padding(18)
        .astraPanel(radius: AstraGlass.Radius.sheet)
    }

    var routePreviewCard: some View {
#if os(iOS)
        routePlanningSheet(maxHeight: 560, bottomInset: 0)
#else
        desktopRoutePreviewCard
#endif
    }

    var desktopRoutePreviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(role: .destructive) {
                navigationStore.stop()
            } label: {
                Label("Anuluj", systemImage: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(naviHex: NaviAstraColorPalette.danger))
            .accessibilityLabel("Anuluj trasę")

            routeEndpointFields
            HStack {
                Spacer()
                Button(action: toggleDestinationFavorite) {
                    Image(systemName: isDestinationFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(isDestinationFavorite ? Color.accentColor : Color.naviTextSecondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                        .scaleEffect(favoritePulseScale)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isDestinationFavorite ? "Usuń cel z ulubionych" : "Zapisz cel w ulubionych")
            }

            if isRouteOriginAwayFromUser, let origin = navigationStore.state.routeOrigin {
                VStack(alignment: .leading, spacing: 8) {
                    if let location = navigationStore.state.location {
                        Label("Start trasy: \(distance(origin.coordinate.distance(to: location.coordinate))) od Ciebie",
                              systemImage: "location.north.line")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.naviTextSecondary)
                    } else {
                        Label("Start trasy ustawiono poza bieżącą lokalizacją",
                              systemImage: "location.north.line")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                    Button {
                        Task { await navigationStore.setRouteOrigin(nil) }
                    } label: {
                        Label("Użyj mojej lokalizacji jako start", systemImage: "location.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 2)
            }

            transportSelector
            if navigationStore.state.transportMode == .transit {
                journeyTimeControl
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let route = navigationStore.state.route {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(time(route.expectedTravelTime))
                            .font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Text("PODRÓŻ")
                            .font(.caption2.weight(.semibold))
                            .tracking(1)
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(distance(route.distance))
                            .font(.system(size: 21, weight: .semibold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                        Text("TRASA")
                            .font(.caption2.weight(.semibold))
                            .tracking(1)
                            .foregroundStyle(Color.naviTextSecondary)
                    }
                }

                if navigationStore.state.transportMode == .car {
                    routeEnergyPreview(route)
                }

                HStack(spacing: 7) {
                    ForEach(Array(navigationStore.state.routeOptions.enumerated()), id: \.element.id) { item in
                        routeOption(item.element, index: item.offset + 1,
                                    selectedRoute: route, isSelected: item.element.id == route.id)
                    }
                }

                if navigationStore.state.transportMode == .transit, let journey = route.journey {
                    let transitLegs = journey.legs.filter { $0.mode != "WALK" }
                    if let firstRide = transitLegs.first {
                        let rideDuration = transitLegs.reduce(0.0) {
                            $0 + $1.arrival.timeIntervalSince($1.departure)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(journey.legs.enumerated()), id: \.element.id) { index, leg in
                                    if index > 0 {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.naviTextSecondary)
                                    }
                                    HStack(spacing: 5) {
                                        Image(systemName: transitLegSymbol(for: leg))
                                        if leg.mode.uppercased() == "WALK" {
                                            Text(transitMetricTime(leg.plannedWalkingDuration))
                                        } else {
                                            Text(leg.line ?? "Komunikacja")
                                        }
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(alignment: .bottom) {
                                        if leg.mode.uppercased() != "WALK" {
                                            Capsule().fill(mapTransitColor(leg.lineColorHex ?? NaviAstraColorPalette.transitFallback))
                                                .frame(height: 3).padding(.horizontal, 8)
                                        }
                                    }
                                }
                            }
                        }
                        .accessibilityLabel("Etapy połączenia")

                        VStack(alignment: .leading, spacing: 5) {
                            Text("Wsiądź na \(firstRide.from)")
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text("Kierunek: \(firstRide.direction ?? firstRide.to)")
                                .font(.caption).foregroundStyle(Color.naviTextSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(transitTimeSourceLabel(for: firstRide, in: journey))
                                .font(.caption).foregroundStyle(Color.naviTextSecondary)
                            if let delay = displayedTransitDelay(for: firstRide), abs(delay) >= 30 {
                                Label(delayLabel(TimeInterval(delay)), systemImage: "clock.badge.exclamationmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(transitDelayColor(delay))
                            }
                        }

                        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                            GridRow {
                                transitPreviewMetric("Odjazd", value: PolishRegionalFormat.time(firstRide.departure), symbol: "clock")
                                transitPreviewMetric("Przyjazd", value: PolishRegionalFormat.time(journey.arrival), symbol: "flag.checkered")
                            }
                            GridRow {
                                transitPreviewMetric("Pieszo", value: transitMetricTime(journey.walkingDuration), symbol: "figure.walk")
                                transitPreviewMetric("Przesiadki", value: journey.transferCount == 0 ? "Bez przesiadek" : "\(journey.transferCount)", symbol: "arrow.triangle.swap")
                            }
                            GridRow {
                                transitPreviewMetric("W pojazdach", value: transitMetricTime(rideDuration), symbol: "bus.fill")
                                transitPreviewMetric("Oczekiwanie", value: transitMetricTime(journey.waitingDuration), symbol: "hourglass")
                            }
                        }
                        .padding(14)
                        .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                        if let headway = journey.frequencyEstimateHeadwaySeconds {
                            Label("Odjazdy orientacyjne co \(max(1, Int((Double(headway) / 60).rounded()))) min",
                                  systemImage: "clock.badge.questionmark")
                                .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                        }
                        Button {
                            Task { await navigationStore.loadLaterTransitConnections(after: firstRide.departure) }
                        } label: {
                            HStack(spacing: 7) {
                                if navigationStore.state.isLoadingLaterTransitRoutes {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "clock.arrow.circlepath")
                                }
                                Text(navigationStore.state.isLoadingLaterTransitRoutes
                                     ? "Szukam późniejszych połączeń…"
                                     : "Pokaż późniejsze połączenia")
                            }
                            .font(.caption.weight(.semibold))
                            .frame(minHeight: 38)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        .disabled(navigationStore.state.isLoadingLaterTransitRoutes)
                    }
                    if journey.legs.contains(where: {
                        $0.mode == "WALK" && $0.walkingTimeIsApproximate
                    }) {
                        Label("Czasy dojść są szacunkowe.", systemImage: "info.circle")
                            .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                    } else if journey.legs.contains(where: {
                        $0.mode == "WALK" && !$0.hasResolvedWalkingGeometry
                    }) {
                        Label("Przebieg dojść jest pokazany orientacyjnie.", systemImage: "info.circle")
                            .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                    }
                }

                if navigationStore.state.didSearchLaterTransitRoutes && navigationStore.state.laterTransitRoutes.isEmpty {
                    Text("Nie znaleziono późniejszych połączeń w dostępnym rozkładzie.")
                        .font(.caption).foregroundStyle(Color.naviTextSecondary)
                } else if !navigationStore.state.laterTransitRoutes.isEmpty {
                    laterTransitConnections
                }

#if os(iOS)
                routeTrafficDelaySummary
#endif
                if routePreviewExpanded {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 15) {
                            routeEndpoints
                            waypointDetails
                            if !route.chargingStops.isEmpty {
                                VStack(alignment: .leading, spacing: 7) {
                                    Text("Ładowanie po drodze")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Szacowany czas postojów: \(Int((route.chargingDuration / 60).rounded())) min")
                                        .font(.caption).foregroundStyle(Color.naviTextSecondary)
                                    ForEach(route.chargingStops) { stop in
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(stop.destination.name).font(.caption.weight(.medium))
                                            Text("\(stop.connectorTypes.joined(separator: ", ")) · do \(Int(stop.maximumPowerKW.rounded())) kW · postój \(Int((stop.estimatedChargingTime / 60).rounded())) min")
                                                .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                                            Text(stop.availabilityKnown ? "Stacja oznaczona jako czynna" : "Dostępność ładowarki nieznana")
                                                .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                                            Text(stop.publicAccess == true ? "Dostęp publiczny" : "Dostęp publiczny niepotwierdzony")
                                                .font(.caption2).foregroundStyle(Color.naviTextSecondary)
                                        }
                                    }
                                }
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                Text("Opcje trasy")
                                    .font(.subheadline.weight(.semibold))
                                routePreferenceToggle("Unikaj autostrad", keyPath: \.avoidHighways)
                                routePreferenceToggle("Unikaj dróg płatnych", keyPath: \.avoidTolls)
                                routePreferenceToggle("Unikaj promów", keyPath: \.avoidFerries)
                            }

                            if let journey = route.journey {
                                routePlanningJourneyDetails(journey, darkStyle: false)
                            }

                            if navigationStore.state.transportMode == .car {
                                Button {
                                    appRouter.present(.trafficDetails)
                                } label: {
                                    Label("Szczegóły ruchu", systemImage: "car.side")
                                        .font(.subheadline.weight(.medium))
                                }
                                .buttonStyle(.plain)
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                                        isSavingPlace.toggle()
                                    }
                                    if !isSavingPlace { favoriteName = "" }
                                } label: {
                                    Label(isSavingPlace ? "Zamknij zapis" : "Zapisz miejsce",
                                          systemImage: isSavingPlace ? "checkmark" : "star")
                                        .font(.subheadline.weight(.medium))
                                }
                                .buttonStyle(.plain)

                                if isSavingPlace {
                                    HStack(spacing: 8) {
                                        TextField("Nazwa miejsca", text: $favoriteName)
                                            .textFieldStyle(.roundedBorder)
                                            .submitLabel(.done)
                                        Menu {
                                            ForEach(PlaceKind.allCases, id: \.self) { kind in
                                                Button(kind.title, systemImage: kind == .home ? "house" : kind == .work ? "briefcase" : "star") {
                                                    saveCurrentPlace(as: kind)
                                                }
                                            }
                                        } label: {
                                            Label("Zapisz jako", systemImage: "checkmark")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 2)
                    }
                    .frame(height: 240)
                    .scrollIndicators(.hidden)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                if navigationStore.state.transportMode != .transit {
                    beginRouteButton
                }
            } else if navigationStore.state.status == .routeCalculating {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(navigationStore.state.transportMode == .transit
                         ? "Szukam połączeń…"
                         : "Wyznaczanie trasy…")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                    Spacer()
                }
                .padding(.vertical, 8)
            } else {
                HStack {
                    Text(navigationStore.state.errorMessage ?? "Nie udało się wyznaczyć trasy.")
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                    Spacer()
                    Button("Spróbuj ponownie") { Task { await navigationStore.planRoute() } }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 7)
        .padding(.bottom, 11)
        .modifier(NavigationGlassSurface(radius: 26))
    }

    var beginRouteButton: some View {
        AstraActionButton(isRouteOriginAwayFromUser ? "Nawiguj do punktu startowego" : "Rozpocznij",
                          symbol: isRouteOriginAwayFromUser ? "location.magnifyingglass" :
                            (navigationStore.state.transportMode == .transit ? "tram.fill" : "location.fill")) {
            if isRouteOriginAwayFromUser {
                navigateToRouteOrigin()
            } else {
                navigationStore.begin()
            }
        }
        .disabled(navigationStore.state.status != .routePreview)
    }

    func navigateToRouteOrigin() {
        guard let point = navigationStore.state.routeOrigin, !point.isCurrentLocation else { return }
        let originDestination = point.destination
        navigationStore.state.routeOrigin = nil
        navigationStore.selectDestination(originDestination)
        Task { await navigationStore.planRoute() }
    }

    var transportSelector: some View {
        HStack(spacing: 4) {
            ForEach(TransportMode.allCases) { mode in
                let isSelected = navigationStore.state.transportMode == mode
                Button {
                    Task { await navigationStore.selectTransportMode(mode) }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: mode.symbol)
                        if isSelected {
                            Text(compactTitle(for: mode)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.astraOnAccent : Color.naviTextPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background {
                        if isSelected {
                            Capsule().fill(Color.accentColor.gradient)
                                .matchedGeometryEffect(id: "selected-transport", in: transportSelectionNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .layoutPriority(isSelected ? 1 : 0)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .astraPlate(in: Capsule())
        .animation(reduceMotion ? nil : AstraGlass.spring, value: navigationStore.state.transportMode)
    }

    var journeyTimeControl: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                isJourneyTimePickerPresented = true
            } label: {
                AstraRow(journeyTimeModeLabel, subtitle: journeyTimeSummary, symbol: journeyTimeModeSymbol,
                         tint: .astraInfo) {
                    Text("Zmień")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .buttonStyle(.astraPress)
            .accessibilityLabel("Czas podróży: \(journeyTimeModeLabel), \(journeyTimeSummary). Zmień")
            .disabled(isJourneyTimeControlDisabled)

            AstraRowDivider()
            planTripButton
        }
        .astraCard(padding: 14)
        .sheet(isPresented: $isJourneyTimePickerPresented) {
            JourneyTimePickerSheet(
                currentMode: navigationStore.state.journeyTimeMode,
                currentTime: navigationStore.state.journeyTargetTime,
                availableModes: availableJourneyTimeModes,
                actionTitle: navigationStore.state.route == nil ? "Wyznacz trasę" : "Przelicz trasę",
                isDisabled: isJourneyTimeControlDisabled
            ) { mode, time in
                navigationStore.setJourneyTimeMode(mode)
                if mode != .now { navigationStore.setJourneyTargetTime(time) }
                Task { await navigationStore.planRoute() }
            }
#if os(iOS)
            .presentationDetents([.height(520)])
            .presentationDragIndicator(.visible)
#endif
        }
    }

    var availableJourneyTimeModes: [JourneyTimeMode] {
        [.now, .departAt, .arriveBy]
    }

    var isJourneyTimeControlDisabled: Bool {
        navigationStore.state.destination == nil ||
            (navigationStore.state.status != .routePreview && navigationStore.state.status != .error)
    }

    var journeyTimeModeLabel: String {
        switch navigationStore.state.journeyTimeMode {
        case .now: "Teraz"
        case .departAt: "Odjazd o"
        case .arriveBy: "Przyjazd na"
        }
    }

    var journeyTimeModeSymbol: String {
        switch navigationStore.state.journeyTimeMode {
        case .now: "clock"
        case .departAt: "arrow.up.right"
        case .arriveBy: "mappin"
        }
    }

    var journeyTimeSummary: String {
        guard navigationStore.state.journeyTimeMode != .now else { return navigationStore.state.transportMode == .transit
            ? "Najbliższe dostępne połączenia" : "Wyjazd teraz" }
        return PolishRegionalFormat.dateTime(navigationStore.state.journeyTargetTime)
    }

    private func transitPreviewMetric(_ title: String, value: String, symbol: String) -> some View {
        AstraMetric(value: value, caption: title, symbol: symbol, emphasis: .compact)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    var laterTransitConnections: some View {
        VStack(alignment: .leading, spacing: 10) {
            AstraSectionHeader("Późniejsze połączenia")
            ForEach(navigationStore.state.laterTransitRoutes) { route in
                if let journey = route.journey,
                   let firstRide = journey.legs.first(where: { $0.mode != "WALK" }) {
                    Button {
                        navigationStore.selectLaterTransitConnection(route)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(PolishRegionalFormat.time(firstRide.departure)) → \(PolishRegionalFormat.time(journey.arrival))")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(Color.naviTextPrimary)
                                Text(([time(route.expectedTravelTime)] + journey.legs.filter { $0.mode != "WALK" }
                                    .map { $0.line ?? "MPK" }).joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(Color.naviTextSecondary).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if firstRide.realTime {
                                AstraBadge(title: firstRide.delaySeconds.map { delayLabel(TimeInterval($0)) }
                                               ?? transitTimeSourceLabel(for: firstRide, in: journey),
                                           symbol: "dot.radiowaves.left.and.right",
                                           tint: firstRide.delaySeconds.map { transitDelayColor($0) } ?? .accentColor)
                            } else {
                                Text("wg rozkładu")
                                    .font(.footnote).foregroundStyle(Color.naviTextSecondary)
                            }
                        }
                        .astraCard(padding: 14, radius: AstraGlass.Radius.tile)
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityHint("Wybierz późniejsze połączenie")
                }
            }
        }
    }

    func compactTitle(for mode: TransportMode) -> String {
        switch mode {
        case .car: "Auto"
        case .walking: "Pieszo"
        case .bicycle: "Rower"
        case .transit: "Komunikacja"
        }
    }

    @ViewBuilder
    var waypointDetails: some View {
        if !navigationStore.state.waypoints.isEmpty {
            AstraSectionHeader("Przystanki pośrednie",
                               subtitle: "\(navigationStore.state.waypoints.count) z 8 możliwych") {
                if navigationStore.state.waypoints.count >= 2 {
                    Button {
                        Task { await navigationStore.optimizeWaypoints() }
                    } label: {
                        AstraChip(title: "Optymalizuj", symbol: "arrow.triangle.swap")
                    }
                    .buttonStyle(.astraPress)
                    .disabled(navigationStore.state.status != .routePreview)
                }
            }
        }
    }

    var routeEndpoints: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Trasa")
                .font(.subheadline.weight(.semibold))
            Label(navigationStore.state.routeOrigin?.name ??
                  (navigationStore.state.location == nil ? "Pozycja niedostępna" : "Moja lokalizacja"),
                  systemImage: navigationStore.state.routeOrigin?.isCurrentLocation == false ? "a.circle.fill" : "location.fill")
                .font(.subheadline)
                .foregroundStyle(navigationStore.state.location == nil ? Color.naviTextSecondary : Color.naviTextPrimary)
            Label(navigationStore.state.destination?.name ?? "Cel podróży",
                  systemImage: "mappin.and.ellipse")
                .font(.subheadline)
                .foregroundStyle(Color.naviTextPrimary)
        }
    }

    func routePreferenceToggle(_ title: String,
                                      keyPath: WritableKeyPath<RoutingPreferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { navigationStore.state.routingPreferences[keyPath: keyPath] },
            set: { value in
                var preferences = navigationStore.state.routingPreferences
                preferences[keyPath: keyPath] = value
                Task { await navigationStore.updateRoutingPreferences(preferences) }
            }
        ))
        .font(.body)
        .tint(.accentColor)
        .frame(minHeight: AstraGlass.target)
    }

    func routeOption(_ route: NavigationRoute, index: Int,
                             selectedRoute: NavigationRoute, isSelected: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.3)) {
                navigationStore.select(route)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(routeOptionTime(route))
                    .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(isSelected ? Color.accentColor : Color.naviTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !isSelected {
                    Text(routeOptionDifference(route, from: selectedRoute))
                        .font(.system(size: 9, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(Color.naviTextSecondary)
                        .lineLimit(1)
                }
                if navigationStore.state.transportMode == .car,
                   let estimate = energyStore.estimate(vehicleID: energyStore.selectedVehicle?.id,
                       kilometers: route.distance / 1000, trips: placeStore.trips) {
                    Text("~\(estimate.cost.formatted(.currency(code: "PLN").locale(PolishRegionalFormat.locale)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(routeTransitSummary(route) ?? distance(route.distance))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.naviTextSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.82)
                if navigationStore.state.transportMode == .car,
                   DrivingLearningEngine.shared.isPreferred(route) {
                    Label("Preferowana trasa", systemImage: "heart.fill")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 9)
            .background(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.05))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Trasa \(index), \(time(route.previewTravelTime)), \(routeTransitSummary(route) ?? distance(route.distance))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    func routeTransitSummary(_ route: NavigationRoute) -> String? {
        guard let journey = route.journey else { return nil }
        let transitLegs = journey.legs.filter { $0.mode != "WALK" }
        let lines = transitLegs.compactMap(\.line)
        guard !lines.isEmpty else { return nil }
        let walkingMinutes = journey.legs.filter { $0.mode == "WALK" }
            .reduce(0) { $0 + max(0, Int(ceil($1.arrival.timeIntervalSince($1.departure) / 60))) }
        let span = "\(PolishRegionalFormat.time(journey.departure)) → \(PolishRegionalFormat.time(journey.arrival))"
        let walking = walkingMinutes > 0 ? "pieszo \(walkingMinutes) min" : nil
        let transfers = "\(journey.transferCount) \(transferCaption(journey.transferCount))"
        let delay = transitLegs.compactMap(\.delaySeconds).first(where: { abs($0) >= 60 })
            .map { delayLabel(TimeInterval($0)) }
        return ([span, lines.joined(separator: " → "), walking, transfers, delay].compactMap { $0 })
            .joined(separator: " · ")
    }

    func routeOptionTime(_ route: NavigationRoute) -> String {
        compactRouteTime(route.previewTravelTime)
    }

    func routeOptionDifference(_ route: NavigationRoute, from selectedRoute: NavigationRoute) -> String {
        let now = Date()
        let difference = route.previewTravelTime(at: now) - selectedRoute.previewTravelTime(at: now)
        let minutes = Int(ceil(abs(difference) / 60))
        guard minutes > 0 else { return "Podobny czas" }
        return difference > 0 ? "+\(minutes) min względem wybranej" : "\(minutes) min szybciej"
    }

    func compactRouteTime(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int(ceil(seconds / 60)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        guard hours > 0 else { return "\(totalMinutes) min" }
        return "\(hours):\(String(format: "%02d", minutes))"
    }

    func transitMetricTime(_ seconds: TimeInterval) -> String {
        seconds > 0 ? compactRouteTime(seconds) : "0 min"
    }
}

/// Ostrzeżenie na trasie: szklana kapsuła, która po stuknięciu odsłania szczegóły.
struct NavigationAlertDisclosure<Symbol: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let distanceText: String
    let distance: Double
    let details: [String]
    let tint: Color
    let cornerRadius: CGFloat
    let symbol: Symbol
    /// Wypadek i zamknięcie zachowują czerwień w każdej odległości.
    var isCritical = false

    @State private var isExpanded = false

    private var proximityStage: Int {
        if distance <= 100 { 3 }
        else if distance <= 500 { 2 }
        else if distance <= 1_000 { 1 }
        else { 0 }
    }

    private var stageTint: Color {
        if isCritical || proximityStage >= 3 { .astraDanger }
        else if proximityStage >= 2 { .astraWarning }
        else { tint }
    }

    private var proximityMessage: String? {
        switch proximityStage {
        case 1: "Ostrzeżenie w zasięgu 1 km"
        case 2: "Przygotuj się — mniej niż 500 m"
        case 3: "Uwaga — mniej niż 100 m"
        default: nil
        }
    }

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : AstraGlass.spring) { isExpanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 11) {
                    symbol
                        .frame(minWidth: 34)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.naviTextPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(distanceText)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(proximityStage >= 2 ? stageTint : Color.naviTextPrimary)
                        .contentTransition(.numericText())
                        .fixedSize()
                    AstraChevron(symbol: isExpanded ? "chevron.up" : "chevron.down")
                }

                if isExpanded {
                    VStack(alignment: .leading, spacing: 4) {
                        if let proximityMessage {
                            Text(proximityMessage)
                                .font(.footnote.weight(.bold))
                                .foregroundStyle(stageTint)
                        }
                        ForEach(Array(details.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.footnote)
                                .foregroundStyle(Color.naviTextSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 45)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .astraGlass(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                        tint: stageTint.opacity(proximityStage >= 2 ? 0.34 : 0.18), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel([title, distanceText, proximityMessage].compactMap { $0 }.joined(separator: ", "))
        .accessibilityValue(isExpanded ? "Rozwinięte" : "Zwinięte")
        .accessibilityHint(isExpanded ? "Stuknij, aby zwinąć ostrzeżenie" : "Stuknij, aby rozwinąć ostrzeżenie")
        .animation(reduceMotion ? nil : AstraGlass.spring, value: proximityStage)
    }
}

private struct JourneyTimePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMode: JourneyTimeMode
    @State private var selectedTime: Date

    let availableModes: [JourneyTimeMode]
    let actionTitle: String
    let isDisabled: Bool
    let onApply: (JourneyTimeMode, Date) -> Void

    init(
        currentMode: JourneyTimeMode,
        currentTime: Date,
        availableModes: [JourneyTimeMode],
        actionTitle: String,
        isDisabled: Bool,
        onApply: @escaping (JourneyTimeMode, Date) -> Void
    ) {
        self.availableModes = availableModes
        self.actionTitle = actionTitle
        self.isDisabled = isDisabled
        self.onApply = onApply

        let now = Date()
        let mode = availableModes.contains(currentMode) ? currentMode : .now
        let earliest = now.addingTimeInterval(60)
        let latest = now.addingTimeInterval(18 * 60 * 60)
        let time = mode == .now ? now : min(max(currentTime, earliest), latest)
        _selectedMode = State(initialValue: mode)
        _selectedTime = State(initialValue: time)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            AstraSectionHeader("Czas podróży", subtitle: "Wybierz teraz, odjazd lub przyjazd") {
                AstraIconButton("Zamknij wybór czasu", symbol: "xmark", size: 36) { dismiss() }
            }

            AstraSegmentedPicker(title: "Kiedy chcesz podróżować?",
                                 items: availableModes.map { .init(value: $0, title: title(for: $0)) },
                                 selection: $selectedMode)
                .onChange(of: selectedMode) { _, mode in
                    guard mode != .now, selectedTime < Date().addingTimeInterval(60) else { return }
                    selectedTime = Date().addingTimeInterval(3_600)
                }

            Group {
                if selectedMode == .now {
                    AstraEmptyState("Szukaj połączeń na teraz",
                                    message: "Pokażemy najbliższe dostępne odjazdy.", symbol: "clock.fill")
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Wybierz datę i godzinę \(selectedMode == .departAt ? "odjazdu" : "przyjazdu")")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.naviTextSecondary)
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                        journeyDateTimePicker
                            .frame(maxWidth: .infinity)
                            .clipped()
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 232)
            .astraPlate(radius: AstraGlass.Radius.card)

            Spacer(minLength: 0)

            AstraActionButton(actionTitle, symbol: "magnifyingglass") {
                onApply(selectedMode, selectedTime)
                dismiss()
            }
            .disabled(isDisabled)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .frame(maxWidth: 500, minHeight: 490, maxHeight: .infinity, alignment: .top)
        .environment(\.locale, Locale(identifier: "pl_PL"))
    }

    @ViewBuilder
    private var journeyDateTimePicker: some View {
#if os(iOS)
        DatePicker(
            selectedMode == .departAt ? "Data i godzina odjazdu" : "Data i godzina przyjazdu",
            selection: $selectedTime,
            in: Date()...Date().addingTimeInterval(18 * 60 * 60),
            displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.wheel)
            .labelsHidden()
            .tint(Color.accentColor)
#else
        DatePicker(
            selectedMode == .departAt ? "Data i godzina odjazdu" : "Data i godzina przyjazdu",
            selection: $selectedTime,
            in: Date()...Date().addingTimeInterval(18 * 60 * 60),
            displayedComponents: [.date, .hourAndMinute])
            .datePickerStyle(.compact)
            .tint(Color.accentColor)
#endif
    }

    private func title(for mode: JourneyTimeMode) -> String {
        switch mode {
        case .now: "Teraz"
        case .departAt: "Odjazd"
        case .arriveBy: "Przyjazd"
        }
    }
}
