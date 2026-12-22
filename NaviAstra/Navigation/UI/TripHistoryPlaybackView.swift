import SwiftUI
import MapKit

/// Owns the playback clock so map updates do not rebuild the trip's statistics.
struct TripHistoryPlaybackView: View {
    let trip: TripRecord
    private let timeline: TripPlaybackTimeline
    private let overview: MKCoordinateRegion
    private let hasSpeedData: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var elapsed = 0.0
    @State private var playing = false
    @State private var rate = 5.0
    @State private var seekGeneration = 0
    @State private var scrubbing = false
    @State private var resumeAfterScrubbing = false
    @State private var followsPosition = false
    @State private var cameraDistance = 1_200.0
    @State private var lastCameraUpdate = -Double.infinity
    @State private var mapPosition: MapCameraPosition

    init(trip: TripRecord) {
        self.trip = trip
        let timeline = TripPlaybackTimeline(trip: trip)
        self.timeline = timeline
        let overview = Self.overviewRegion(for: timeline.points)
        self.overview = overview
        hasSpeedData = timeline.points.contains { $0.speedKph != nil }
        _mapPosition = State(initialValue: .region(overview))
    }

    var body: some View {
        let position = timeline.position(at: elapsed)
        VStack(alignment: .leading, spacing: AstraGlass.Space.section) {
            HistoryDetailSection(title: "Przebieg trasy", symbol: "map") {
                if let position {
                    traceMap(position: position)
                    mapActions(position: position)
                    playbackControls(position: position)
                    traceAnalysisLink
                } else {
                    AstraEmptyState("Brak śladu GPS", message: trip.traceAvailabilityDescription, symbol: "map")
                }
            }
            if hasSpeedData {
                TripHistorySpeedChart(tripID: trip.id, startedAt: trip.startedAt,
                    timeline: timeline, elapsed: $elapsed, onSeek: { seek(to: $0, resume: false) })
            }
        }
        .environment(\.locale, TripHistoryFormat.locale)
        .task(id: PlaybackRun(playing: playing, rate: rate, generation: seekGeneration)) {
            guard playing, timeline.duration > 0 else { return }
            let base = elapsed
            let started = ProcessInfo.processInfo.systemUptime
            let activeRate = rate
            let activeGeneration = seekGeneration
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                // A cancelled sleep/task must never overwrite a seek or a pause.
                guard !Task.isCancelled, playing, !scrubbing, scenePhase == .active,
                      seekGeneration == activeGeneration, rate == activeRate else { return }
                elapsed = timeline.clampedElapsed(base +
                    (ProcessInfo.processInfo.systemUptime - started) * activeRate)
                updateFollowingCamera()
                if elapsed >= timeline.duration {
                    playing = false
                    return
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { pause() }
        }
        .onDisappear { pause() }
    }

    private func traceMap(position: TripPlaybackPosition) -> some View {
        Map(position: $mapPosition, interactionModes: [.pan, .zoom, .rotate]) {
            ForEach(timeline.segments) { segment in
                if segment.coordinates.count > 1 {
                    MapPolyline(coordinates: segment.coordinates)
                        .stroke(Color.astraRoute, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }
            }
            if let first = timeline.points.first {
                Marker("Pierwszy pomiar GPS", systemImage: "flag", coordinate: first.coordinate.cl)
                    .tint(Color.astraSuccess)
            }
            if timeline.points.count > 1, let last = timeline.points.last {
                Marker("Ostatni pomiar GPS", systemImage: "flag.checkered", coordinate: last.coordinate.cl)
                    .tint(Color.accentColor)
            }
            Annotation("Pozycja odtwarzania", coordinate: position.coordinate.cl, anchor: .center) {
                ZStack {
                    Circle().fill(positionColor(position.kind).opacity(0.2)).frame(width: 38, height: 38)
                    Circle().fill(positionColor(position.kind)).frame(width: 22, height: 22)
                        .overlay(Circle().stroke(.background, lineWidth: 3))
                    if position.kind == .gap || position.kind == .afterLastFix {
                        Image(systemName: "clock").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .shadow(color: .black.opacity(0.25), radius: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(positionTitle(position.kind))
                .accessibilityValue(positionDetail(position))
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass(); MapScaleView() }
        .onMapCameraChange(frequency: .continuous) { context in
            // Direct map interaction takes precedence over automatic following.
            if mapPosition.positionedByUser {
                followsPosition = false
                cameraDistance = context.camera.distance
            }
        }
        .frame(height: 340)
        .clipShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.tile, style: .continuous))
    }

    private func mapActions(position: TripPlaybackPosition) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { overviewButton; followButton }
            VStack(alignment: .leading, spacing: 8) { overviewButton; followButton }
        }
        .buttonStyle(.astraPress)
    }

    private var overviewButton: some View {
        Button {
            followsPosition = false
            mapPosition = .region(overview)
        } label: {
            AstraChip(title: "Cała trasa", symbol: "arrow.up.left.and.arrow.down.right")
        }
        .accessibilityHint("Dopasowuje mapę do całego zapisanego przebiegu.")
    }

    private var followButton: some View {
        Button {
            followsPosition.toggle()
            if followsPosition {
                cameraDistance = min(3_000, max(300, cameraDistance))
                updateFollowingCamera(force: true)
            }
        } label: {
            AstraChip(title: followsPosition ? "Śledzenie włączone" : "Śledź znacznik",
                      symbol: followsPosition ? "location.fill" : "location", selected: followsPosition)
        }
        .accessibilityValue(followsPosition ? "Włączone" : "Wyłączone")
        .accessibilityHint("Ręczne przesunięcie mapy wyłącza podążanie za znacznikiem.")
    }

    private func playbackControls(position: TripPlaybackPosition) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if timeline.duration > 0 {
                VStack(spacing: 6) {
                    Slider(value: Binding(get: { elapsed }, set: { value in
                        // VoiceOver adjustments also use this setter; they do not
                        // necessarily deliver the touch editing callbacks.
                        if !scrubbing { pause() }
                        elapsed = timeline.clampedElapsed(value)
                        seekGeneration &+= 1
                        updateFollowingCamera(force: true)
                    }), in: 0...timeline.duration, onEditingChanged: handleScrubbing)
                    .accessibilityLabel("Pozycja na osi czasu podróży")
                    .accessibilityValue("\(TripHistoryFormat.duration(elapsed)) z \(TripHistoryFormat.duration(timeline.duration))")
                    .accessibilityHint("Zmienia odtwarzany moment podróży.")
                    PlaybackGapTrack(gaps: timeline.gaps, duration: timeline.duration)
                    HStack(alignment: .firstTextBaseline) {
                        Text(TripHistoryFormat.duration(elapsed))
                        Spacer(minLength: 8)
                        Text(TripHistoryFormat.duration(timeline.duration))
                    }
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Color.naviTextSecondary)
                }
            }
            HStack(spacing: 26) {
                backwardButton
                playButton
                forwardButton
            }
            .frame(maxWidth: .infinity)
            .buttonStyle(.astraPress)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { restartButton; Spacer(minLength: 0); ratePicker }
                VStack(alignment: .leading, spacing: 8) { restartButton; ratePicker }
            }
            AstraRowDivider(inset: 0)
            HStack(alignment: .top, spacing: 13) {
                AstraIconTile(symbol: positionSymbol(position.kind), tint: positionColor(position.kind))
                VStack(alignment: .leading, spacing: 3) {
                    Text(positionTitle(position.kind)).font(.headline)
                    Text(playbackDate(position.timelineDate)).font(.subheadline.monospacedDigit())
                    AstraFootnote(positionDetail(position))
                }
            }
            .accessibilityElement(children: .combine)
            AstraMetric(value: position.speedKph.map {
                $0.formatted(.number.precision(.fractionLength(0)).locale(TripHistoryFormat.locale)) + " km/h"
            } ?? "Brak danych", caption: "Prędkość w tym momencie", symbol: "speedometer")
            if position.kind == .gap || position.kind == .beforeFirstFix,
               let next = position.nextMeasurementElapsed {
                AstraActionButton("Do następnego pomiaru", symbol: "forward.end", kind: .secondary) {
                    seek(to: next, resume: playing)
                }
            } else if position.kind == .afterLastFix, elapsed < timeline.duration {
                AstraActionButton("Przejdź do końca zapisu", symbol: "forward.end", kind: .secondary) {
                    seek(to: timeline.duration, resume: false)
                }
            }
            if elapsed >= timeline.duration, timeline.duration > 0 {
                AstraBadge(title: "Odtwarzanie zakończone", symbol: "checkmark.circle.fill", tint: .astraSuccess)
            }
            if !timeline.gaps.isEmpty {
                AstraFootnote("Pomarańczowe odcinki osi czasu oznaczają brak ciągłego zapisu GPS. Znacznik pozostaje na ostatniej znanej pozycji; nie oznacza to postoju.")
            }
        }
    }

    private var playButton: some View {
        Button {
            if playing { pause() }
            else {
                if elapsed >= timeline.duration { elapsed = 0 }
                seekGeneration &+= 1
                playing = true
                updateFollowingCamera(force: true)
            }
        } label: {
            Image(systemName: playing ? "pause.fill" : "play.fill")
                .font(.system(size: 28, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(Color.astraOnAccent)
                .frame(width: 72, height: 72)
                .background(Color.accentColor.gradient, in: Circle())
                .contentShape(Circle())
        }
        .accessibilityLabel(playing ? "Pauza" : (elapsed >= timeline.duration ? "Odtwórz ponownie" : "Odtwórz"))
        .disabled(timeline.duration == 0)
    }

    private var backwardButton: some View {
        Button { seek(to: elapsed - 15, resume: playing) } label: {
            AstraIconLabel(symbol: "gobackward.15", size: 52)
        }
        .accessibilityLabel("Cofnij o 15 sekund")
        .disabled(elapsed <= 0)
    }

    private var forwardButton: some View {
        Button { seek(to: elapsed + 15, resume: playing) } label: {
            AstraIconLabel(symbol: "goforward.15", size: 52)
        }
        .accessibilityLabel("Przewiń o 15 sekund")
        .disabled(elapsed >= timeline.duration)
    }

    private var restartButton: some View {
        Button { seek(to: 0, resume: false) } label: {
            AstraChip(title: "Od początku", symbol: "backward.end")
        }
        .buttonStyle(.astraPress)
        .disabled(elapsed == 0 && !playing)
    }

    private var ratePicker: some View {
        AstraSegmentedPicker(title: "Tempo odtwarzania",
                             items: [1.0, 5.0, 20.0, 100.0].map { .init(value: $0, title: "\(Int($0))×") },
                             selection: $rate)
            .frame(maxWidth: 240)
            .accessibilityValue("\(Int(rate)) razy")
    }

    @ViewBuilder private var traceAnalysisLink: some View {
        if let mode = trip.transportMode, mode != .transit {
            NavigationLink {
                ValhallaTraceView(endpoint: URL(string: UserDefaults.standard.string(forKey: "routingServer")
                    ?? "https://valhalla1.openstreetmap.de") ?? URL(string: "https://valhalla1.openstreetmap.de")!,
                    preferences: (UserDefaults.standard.data(forKey: "routingPreferences")
                        .flatMap { try? JSONDecoder().decode(RoutingPreferences.self, from: $0) }) ?? RoutingPreferences(),
                    initialTrace: trip.valhallaTraceSegments, initialMode: mode)
            } label: {
                AstraRow("Analizuj ślad i dopasuj do dróg", symbol: "waveform.path")
            }
            .buttonStyle(.astraPress)
        }
    }

    private func handleScrubbing(_ editing: Bool) {
        if editing {
            resumeAfterScrubbing = playing
            scrubbing = true
            playing = false
            seekGeneration &+= 1
        } else {
            scrubbing = false
            playing = resumeAfterScrubbing && scenePhase == .active && elapsed < timeline.duration
            resumeAfterScrubbing = false
            seekGeneration &+= 1
            updateFollowingCamera(force: true)
        }
    }

    private func pause() {
        playing = false
        scrubbing = false
        resumeAfterScrubbing = false
        seekGeneration &+= 1
    }

    private func seek(to value: Double, resume: Bool) {
        elapsed = timeline.clampedElapsed(value)
        resumeAfterScrubbing = false
        seekGeneration &+= 1
        playing = resume && scenePhase == .active && elapsed < timeline.duration
        updateFollowingCamera(force: true)
    }

    private func updateFollowingCamera(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        guard followsPosition, force || now - lastCameraUpdate >= 0.2,
              let point = timeline.position(at: elapsed) else { return }
        lastCameraUpdate = now
        // No implicit camera/marker animation: seeks and gaps must not invent
        // movement through places for which the recording contains no fixes.
        mapPosition = .camera(MapCamera(centerCoordinate: point.coordinate.cl, distance: cameraDistance))
    }

    private func playbackDate(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: Calendar.current.isDate(date, inSameDayAs: trip.startedAt)
            ? .omitted : .abbreviated, time: .standard).locale(TripHistoryFormat.locale))
    }

    private func positionTitle(_ kind: TripPlaybackKind) -> String {
        switch kind {
        case .recorded: "Zapisana pozycja GPS"
        case .interpolated: "Pozycja między pomiarami"
        case .gap, .afterLastFix: "Ostatnia znana pozycja"
        case .beforeFirstFix: "Przed pierwszym pomiarem GPS"
        }
    }

    private func positionSymbol(_ kind: TripPlaybackKind) -> String {
        switch kind {
        case .recorded, .interpolated: "location.fill"
        case .gap, .afterLastFix: "antenna.radiowaves.left.and.right.slash"
        case .beforeFirstFix: "clock"
        }
    }

    private func positionColor(_ kind: TripPlaybackKind) -> Color {
        switch kind {
        case .recorded, .interpolated: .accentColor
        case .gap, .afterLastFix: .astraWarning
        case .beforeFirstFix: .naviTextSecondary
        }
    }

    private func positionDetail(_ position: TripPlaybackPosition) -> String {
        switch position.kind {
        case .recorded:
            "Zapis GPS: \(playbackDate(position.measurementDate))."
        case .interpolated:
            "Pozycja i dostępna prędkość są przybliżone na podstawie sąsiednich pomiarów GPS."
        case .gap, .afterLastFix:
            "Brak pomiaru od \(TripHistoryFormat.duration(position.missingDuration)). Ostatni zapis: \(playbackDate(position.measurementDate))."
        case .beforeFirstFix:
            "Znacznik pokazuje pierwszy zapisany punkt, dostępny za \(TripHistoryFormat.duration(position.missingDuration)). To nie jest pozycja z wybranego momentu."
        }
    }

    private static func overviewRegion(for points: [TripTracePoint]) -> MKCoordinateRegion {
        guard !points.isEmpty else {
            return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 52, longitude: 19),
                span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 10))
        }
        let latitudes = points.map { min(85, max(-85, $0.coordinate.latitude)) }
        let longitudes = points.map { ($0.coordinate.longitude + 360).truncatingRemainder(dividingBy: 360) }.sorted()
        var largestGap = -1.0
        var arcStart = longitudes[0]
        for index in longitudes.indices {
            let next = index + 1 < longitudes.count ? longitudes[index + 1] : longitudes[0] + 360
            if next - longitudes[index] > largestGap {
                largestGap = next - longitudes[index]
                arcStart = next.truncatingRemainder(dividingBy: 360)
            }
        }
        let longitudeSpan = max(0, 360 - largestGap)
        let centerLongitude = (arcStart + longitudeSpan / 2 + 540).truncatingRemainder(dividingBy: 360) - 180
        let minLatitude = latitudes.min() ?? 0
        let maxLatitude = latitudes.max() ?? 0
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (minLatitude + maxLatitude) / 2,
                longitude: centerLongitude),
            span: MKCoordinateSpan(latitudeDelta: min(170, max(0.005, (maxLatitude - minLatitude) * 1.3)),
                longitudeDelta: min(360, max(0.005, longitudeSpan * 1.3))))
    }
}

private struct PlaybackRun: Equatable {
    let playing: Bool
    let rate: Double
    let generation: Int
}

private struct PlaybackGapTrack: View {
    let gaps: [TripPlaybackGap]
    let duration: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.accentColor.opacity(0.2))
                ForEach(gaps) { gap in
                    Rectangle().fill(Color.astraWarning)
                        .frame(width: max(1, geometry.size.width * gap.duration / duration))
                        .offset(x: geometry.size.width * gap.startElapsed / duration)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
