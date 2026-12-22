import SwiftUI

struct NavigationMarkerSettingsView: View {
    @Bindable var store: MapStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var modelColumnWidth = 96.0
    @State private var selectedTransport: NavigationPositionIcon = .car
    @State private var nightPreview = false
    @State private var tiltedPreview = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                preview
                settingCard("Wygląd", symbol: "location.north.circle.fill") {
                    Picker("Rodzaj znacznika", selection: $store.transportPositionIconsEnabled) {
                        Text("Model").tag(true)
                        Text("Strzałka").tag(false)
                    }
                    .modifier(MarkerAdaptivePickerStyle())
                    if store.transportPositionIconsEnabled {
                        Picker("Wygląd dla sposobu podróży", selection: $selectedTransport) {
                            Text("Auto").tag(NavigationPositionIcon.car)
                            Text("Rower").tag(NavigationPositionIcon.bicycle)
                            Text("Pieszo").tag(NavigationPositionIcon.pedestrian)
                        }
                        .modifier(MarkerAdaptivePickerStyle())
                    }
                }
                if store.transportPositionIconsEnabled { modelPicker }
                paintPicker
                settingCard("Wielkość", symbol: "arrow.up.left.and.arrow.down.right") {
                    Picker("Wielkość znacznika", selection: $store.markerAppearance.size) {
                        ForEach(NavigationMarkerSize.allCases) { Text($0.title).tag($0) }
                    }
                    .modifier(MarkerAdaptivePickerStyle())
                }
                VStack(alignment: .leading, spacing: 8) {
                    AstraFootnote("W komunikacji publicznej znacznik dopasowuje się do aktualnego etapu. Podczas dojścia i oczekiwania pokazuje pieszego.")
                    AstraFootnote("Przerywany obrys oznacza przybliżoną pozycję.")
                }
                .padding(.horizontal, 6)
            }
            .padding(18)
            .astraReadableColumn()
        }
        .astraScreen()
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("Twój znacznik")
        .onAppear { nightPreview = colorScheme == .dark }
    }

    private func settingCard<Content: View>(_ title: String, symbol: String,
                                            @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader(title, symbol: symbol)
            content()
        }
        .astraCard()
    }

    private var preview: some View {
        VStack(spacing: 14) {
            ZStack {
                MarkerPreviewMap(night: nightPreview)
                NavigationMarkerPreview(presentation: presentation())
                    .frame(width: 64 * store.markerAppearance.size.scale,
                           height: 64 * store.markerAppearance.size.scale)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: AstraGlass.Radius.tile, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Podgląd wyglądu: \(store.transportPositionIconsEnabled ? selectedModel.title : "Strzałka"), \(selectedPaint.title)")
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                Picker("Oświetlenie podglądu", selection: $nightPreview) {
                    Text("Dzień").tag(false)
                    Text("Noc").tag(true)
                }
                Picker("Perspektywa podglądu", selection: $tiltedPreview) {
                    Text("2D").tag(false)
                    Text("3D").tag(true)
                }
            }
            .modifier(MarkerAdaptivePickerStyle())
            AstraFootnote("Podgląd wyglądu na przykładowej mapie")
        }
        #if os(iOS)
        .astraCard(padding: 12)
        #else
        .padding(12)
        .modifier(NavigationGlassSurface(radius: 26))
        #endif
    }

    private var modelPicker: some View {
        settingCard("Model", symbol: "cube.fill") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: modelColumnWidth))], spacing: 10) {
                ForEach(models) { model in
                    let isSelected = selectedModel == model
                    Button {
                        if selectedTransport == .car { store.markerAppearance.car = model }
                        if selectedTransport == .bicycle { store.markerAppearance.bicycle = model }
                    } label: {
                        VStack(spacing: 6) {
                            NavigationMarkerPreview(presentation: presentation(model: model))
                                .frame(width: 64, height: 64)
                                .allowsHitTesting(false)
                            Text(model.title).font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.naviTextPrimary)
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected ? Color.accentColor : Color.naviTextSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: AstraGlass.Radius.small, style: .continuous)
                                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel(model.title)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            if selectedTransport == .car {
                Link("Modele: Kenney Car Kit · licencja CC0",
                     destination: URL(string: "https://kenney.nl/assets/car-kit")!)
                    .font(.footnote)
            }
        }
    }

    private var paintPicker: some View {
        VStack(alignment: .leading, spacing: 14) {
            AstraSectionHeader(store.transportPositionIconsEnabled ? "Kolor" : "Kolor strzałki", symbol: "paintpalette.fill") {
                Text(selectedPaint.title).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
                ForEach(NavigationMarkerPaint.allCases) { paint in
                    Button { setPaint(paint) } label: {
                        Circle().fill(Color(naviHex: paint.hex))
                            .frame(width: 38, height: 38)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.3), lineWidth: 1))
                            .overlay {
                                if selectedPaint == paint {
                                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(paint == .pearl || paint == .silver ? Color.black : Color.white)
                                }
                            }
                            .frame(width: 48, height: 48)
                            .overlay(Circle().strokeBorder(selectedPaint == paint ? Color.accentColor : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(.astraPress)
                    .accessibilityLabel(paint.title)
                    .accessibilityAddTraits(selectedPaint == paint ? [.isSelected] : [])
                }
            }
        }
        .astraCard()
    }

    private var models: [NavigationMarkerModel] {
        switch selectedTransport {
        case .car: NavigationMarkerModel.cars
        case .bicycle: NavigationMarkerModel.bicycles
        default: [.pedestrian]
        }
    }
    private var selectedModel: NavigationMarkerModel { store.markerAppearance.model(for: selectedTransport) }
    private var selectedPaint: NavigationMarkerPaint {
        store.transportPositionIconsEnabled
            ? store.markerAppearance.paint(for: selectedTransport)
            : store.markerAppearance.arrowPaint
    }
    private func setPaint(_ paint: NavigationMarkerPaint) {
        if !store.transportPositionIconsEnabled {
            store.markerAppearance.arrowPaint = paint
            return
        }
        switch selectedTransport {
        case .car: store.markerAppearance.carPaint = paint
        case .bicycle: store.markerAppearance.bicyclePaint = paint
        default: store.markerAppearance.pedestrianPaint = paint
        }
    }
    private func presentation(model: NavigationMarkerModel? = nil) -> NavigationMarkerPresentation {
        var value = NavigationMarkerPresentation()
        value.model = store.transportPositionIconsEnabled ? model ?? selectedModel : nil
        value.paint = selectedPaint
        value.bearing = 24
        value.direction = 24
        value.pitch = tiltedPreview ? 45 : 0
        value.night = nightPreview
        value.increasedContrast = contrast == .increased
        value.scale = model == nil ? store.markerAppearance.size.scale : 1
        return value
    }
}

private struct MarkerAdaptivePickerStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if dynamicTypeSize.isAccessibilitySize {
            content.pickerStyle(.menu)
        } else {
            content.pickerStyle(.segmented)
        }
        #else
        content.pickerStyle(.segmented)
        #endif
    }
}

/// Explicitly illustrative, local preview; no synthetic GPS or map-provider data.
private struct MarkerPreviewMap: View {
    var night: Bool
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .color(Color(naviHex: night ? 0x171C24 : 0xF3F2EF)))
            for row in 0..<3 {
                for column in 0..<5 {
                    let rect = CGRect(x: Double(column) * 82 - 25, y: Double(row) * 72 - 22,
                                      width: 56, height: 46)
                    context.fill(Path(roundedRect: rect, cornerRadius: 6),
                                 with: .color(Color(naviHex: night ? 0x272F39 : 0xE4E2DE)))
                }
            }
            var cross = Path()
            cross.move(to: CGPoint(x: 0, y: size.height * 0.72))
            cross.addLine(to: CGPoint(x: size.width, y: size.height * 0.72))
            context.stroke(cross, with: .color(Color(naviHex: night ? 0x36414D : 0xFFFFFF)),
                           style: StrokeStyle(lineWidth: 18))
            var road = Path()
            road.move(to: CGPoint(x: size.width * 0.32, y: size.height + 20))
            road.addLine(to: CGPoint(x: size.width * 0.66, y: -20))
            context.stroke(road, with: .color(Color(naviHex: night ? 0x465565 : 0xFFFFFF)),
                           style: StrokeStyle(lineWidth: 28))
            context.stroke(road, with: .color(Color(naviHex: night ? 0x5AA2FF : 0x1E5FE0)),
                           style: StrokeStyle(lineWidth: 7, lineCap: .round))
        }
    }
}
