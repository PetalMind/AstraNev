import SwiftUI

extension ContentView {
    private var weatherForecastRoute: NavigationRoute? {
        guard weatherRouteForecast, let route = navigationStore.state.route,
              route.coordinates.count > 1, route.distance.isFinite, route.distance >= 0,
              route.expectedTravelTime.isFinite, route.expectedTravelTime >= 0 else { return nil }
        if route.journey?.legs.contains(where: {
            $0.mode.uppercased() == "WALK" && !$0.hasResolvedWalkingGeometry
        }) == true { return nil }
        return route
    }

    var weatherConfiguration: WeatherVisualConfiguration {
        WeatherVisualEngine.configuration(state: weatherStore.current, intensity: weatherIntensity,
                                          animations: weatherAnimations && !ProcessInfo.processInfo.isLowPowerModeEnabled, colors: weatherMapColors,
                                          duringNavigation: weatherDuringNavigation, navigating: isNavigating,
                                          reduceMotion: reduceMotion)
    }

    var weatherRequestKey: String {
        let location = navigationStore.state.location?.coordinate
        let latitude = Int(((location?.latitude ?? 0) * 20).rounded())
        let longitude = Int(((location?.longitude ?? 0) * 20).rounded())
        return "\(scenePhase == .active)-\(weatherEnabled)-\(weatherRouteForecast)-\(latitude)-\(longitude)-\(location != nil)-\(navigationStore.state.route?.id.uuidString ?? "none")-\(isNavigating)-\(navigationStore.state.journeyTimeMode)-\(navigationStore.state.journeyTargetTime.timeIntervalSince1970)"
    }

    func updateWeather() async {
        guard weatherEnabled else { weatherStore.clear(); return }
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
            let state = navigationStore.state
            let departure: Date
            if !isNavigating && state.journeyTimeMode != .now {
                departure = state.journeyTimeMode == .arriveBy
                    ? state.journeyTargetTime.addingTimeInterval(-(state.route?.expectedTravelTime ?? 0))
                    : state.journeyTargetTime
            } else { departure = Date() }
            await weatherStore.refresh(location: state.location?.coordinate, route: weatherForecastRoute,
                                       progress: isNavigating ? state.routeGeometryProgress : 0,
                                       remainingTime: isNavigating ? state.progress?.remainingTime : nil,
                                       departure: max(Date(), departure))
            do { try await Task.sleep(for: .seconds(600)) } catch { return }
        }
    }

    var visibleWeatherSamples: [RouteWeatherSample] {
        guard weatherEnabled, let route = weatherForecastRoute, weatherStore.routeID == route.id,
              let date = weatherStore.updatedAt, Date().timeIntervalSince(date) < 1800 else { return [] }
        return weatherStore.samples.filter { $0.weather.condition.isHazard }
    }

    private var upcomingWeatherSample: RouteWeatherSample? {
        let state = navigationStore.state
        let position = (isNavigating ? state.routeGeometryProgress : 0) *
            (state.route.map { RouteGeometrySplitter.length(of: $0.coordinates) } ?? 0)
        return visibleWeatherSamples.first { $0.endDistance > position }
    }

    private var weatherControlState: WeatherVisualState? {
        upcomingWeatherSample?.weather ?? weatherStore.current
    }

    private var weatherNoticeText: String {
        let state = navigationStore.state
        return (weatherForecastRoute != nil
            ? weatherStore.upcoming(progress: isNavigating ? state.routeGeometryProgress : 0,
                                    route: state.route, remainingTime: state.progress?.remainingTime) : nil)
            ?? weatherStore.current?.condition.title ?? weatherStore.status
    }

    private var weatherDistanceLabel: String? {
        guard let sample = upcomingWeatherSample else { return nil }
        let state = navigationStore.state
        let position = (isNavigating ? state.routeGeometryProgress : 0) *
            (state.route.map { RouteGeometrySplitter.length(of: $0.coordinates) } ?? 0)
        let meters = max(0, sample.startDistance - position)
        if meters < 500 { return "Tutaj" }
        return "~\(max(1, Int((meters / 1000).rounded()))) km"
    }

    @ViewBuilder var weatherMapControl: some View {
        if weatherEnabled {
            Button { showsWeatherDetails = true } label: {
                HStack(spacing: 7) {
                    WeatherIcon(state: weatherControlState, size: 32, showsBackground: false)
                    if let label = weatherDistanceLabel ?? weatherControlState?.condition.title {
                        Text(label)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.naviTextPrimary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                }
                .padding(.leading, 9)
                .padding(.trailing, 15)
                .frame(minHeight: 48)
                .contentShape(Capsule())
                .astraGlass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Pogoda: \(weatherNoticeText)")
            .accessibilityHint("Pokaż szczegóły pogody")
            .popover(isPresented: $showsWeatherDetails) {
                weatherDetails
                    .presentationCompactAdaptation(.popover)
            }
        }
    }

    @ViewBuilder private var weatherDetails: some View {
#if os(iOS)
        ScrollView {
            weatherDetailsContent
        }
        .frame(idealWidth: 380, maxWidth: 480, maxHeight: 620)
#else
        weatherDetailsContent
#endif
    }

    private var weatherDetailsContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                WeatherIcon(state: weatherControlState, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(upcomingWeatherSample == nil ? "Pogoda w okolicy" : "Pogoda na trasie")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.naviTextSecondary)
                    Text(weatherControlState?.condition.title ?? "Brak danych")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.naviTextPrimary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 9) {
                if let distance = weatherDistanceLabel {
                    AstraBadge(title: distance == "Tutaj" ? "Na tym odcinku" : "Za \(distance)",
                               symbol: "point.topleft.down.to.point.bottomright.curvepath")
                }
                Text(weatherNoticeText)
                    .font(.body)
                    .foregroundStyle(Color.naviTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let state = weatherControlState {
                WeatherMetricsGrid(precipitation: "\(weatherNumber(state.precipitation)) mm",
                                   wind: "\(weatherNumber(state.windSpeed * 3.6)) km/h",
                                   visibility: weatherVisibilityLabel(state.visibility))
            }

            if upcomingWeatherSample != nil, let current = weatherStore.current {
                HStack(spacing: 11) {
                    WeatherIcon(state: current, size: 34, showsBackground: false)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Teraz w okolicy").font(.caption).foregroundStyle(Color.naviTextSecondary)
                        Text(current.condition.title).font(.subheadline.weight(.semibold))
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .astraPlate()
            }

            Label(weatherStore.updatedAt.map { "Prognoza z godziny \(PolishRegionalFormat.time($0))" }
                    ?? weatherStore.status, systemImage: "clock")
                .font(.footnote)
                .foregroundStyle(Color.naviTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func weatherNumber(_ value: Double) -> String {
        value.formatted(.number.locale(PolishRegionalFormat.locale).precision(.fractionLength(0...1)))
    }

    private func weatherVisibilityLabel(_ meters: Double?) -> String {
        guard let meters else { return "Brak danych" }
        return meters >= 1000 ? "\(weatherNumber(meters / 1000)) km" : "\(Int(meters.rounded())) m"
    }

    var settingsWeatherSection: some View {
        Section {
            Toggle("Pogoda na mapie", isOn: $weatherEnabled)
            if weatherEnabled {
                Picker("Intensywność efektów", selection: $weatherIntensity) {
                    ForEach(WeatherEffectIntensity.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("Animacje pogodowe", isOn: $weatherAnimations)
                Toggle("Dopasowanie kolorów mapy", isOn: $weatherMapColors)
                Toggle("Efekty podczas nawigacji", isOn: $weatherDuringNavigation)
                Toggle("Prognoza na trasie", isOn: $weatherRouteForecast)
                Text(weatherStore.status).font(.footnote).foregroundStyle(.secondary)
                Link("Dane pogodowe: Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                Link("Ikony: Meteocons · Bas Milius · MIT",
                     destination: URL(string: "https://github.com/basmilius/meteocons")!)
                DisclosureGroup("Licencja ikon pogodowych") {
                    Text(WeatherIconLicense.text)
                        .font(.caption).textSelection(.enabled)
                }
            }
        } header: { Text("Efekty pogodowe · automatyczne")
        } footer: {
            Text("Prognoza korzysta z lokalizacji i maksymalnie 12 punktów trasy wysyłanych do Open-Meteo. Kolorowe odcinki pokazują przybliżone warunki w czasie przejazdu, nie granice opadów ani radar. Podczas nawigacji efekty są ograniczone, a błyski wyłączone.")
        }
    }
}

private struct WeatherMetricsGrid: View {
    @ScaledMetric(relativeTo: .body) private var minimumWidth: CGFloat = 96
    let precipitation: String
    let wind: String
    let visibility: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 8)], spacing: 8) {
            tile("Opady", symbol: "drop.fill", value: precipitation, tint: .astraRoute)
            tile("Wiatr", symbol: "wind", value: wind, tint: .astraSuccess)
            tile("Widoczność", symbol: "eye.fill", value: visibility, tint: .accentColor)
        }
    }

    private func tile(_ title: String, symbol: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.headline).foregroundStyle(tint).accessibilityHidden(true)
            AstraMetric(value: value, caption: title, emphasis: .compact)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .astraPlate()
    }
}
