import SwiftUI

/// Pasy przed manewrem, od lewej do prawej. Pasy do wybrania tworzą jedno wypełnione pole,
/// a pozostałe są przygaszone. Widok nie pokazuje, na którym pasie jest teraz auto.
struct LaneGuidanceRoadView: View {
    let guidance: LaneGuidance
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var laneHeight: CGFloat { dynamicTypeSize.isAccessibilitySize ? 92 : 68 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(guidance.instruction)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.naviTextPrimary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 0) {
                ForEach(guidance.lanes.indices, id: \.self) { index in
                    laneTile(index)
                        .overlay(alignment: .leading) {
                            if index > 0, !(isSelected(index) && isSelected(index - 1)) { separator }
                        }
                }
            }
            .frame(height: laneHeight)
            .padding(4)
            .background(Color.naviTextPrimary.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: AstraGlass.Radius.tile, style: .continuous))
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 2)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private func isSelected(_ index: Int) -> Bool { guidance.selectedIndices.contains(index) }

    private func laneTile(_ index: Int) -> some View {
        let lane = guidance.lanes[index]
        let selected = isSelected(index)
        let alsoValid = !selected && (lane.valid || lane.active)
        return Canvas { context, size in
            drawArrows(of: lane, selected: selected, alsoValid: alsoValid, in: &context, size: size)
        }
        .background {
            if selected {
                selectionShape(index).fill(Color.accentColor.gradient)
            } else if alsoValid {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.opacity(0.18)).padding(2)
            }
        }
        // Dwa pasy nie rozciągają się na całą szerokość karty, a szesnaście nadal się mieści.
        .frame(maxWidth: 88)
    }

    /// Sąsiednie zalecane pasy łączą się w jedno pole.
    private func selectionShape(_ index: Int) -> UnevenRoundedRectangle {
        let radius = AstraGlass.Radius.tile - 4
        let left = isSelected(index - 1) ? 0 : radius, right = isSelected(index + 1) ? 0 : radius
        return UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left,
                                      bottomTrailingRadius: right, topTrailingRadius: right, style: .continuous)
    }

    private var separator: some View {
        VStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { _ in
                Capsule().fill(Color.naviTextPrimary.opacity(0.28)).frame(width: 2)
            }
        }
        .padding(.vertical, 10)
        .offset(x: -1)
    }

    private func drawArrows(of lane: TurnLaneGuidance, selected: Bool, alsoValid: Bool,
                            in context: inout GraphicsContext, size: CGSize) {
        let height = size.height * 0.74
        let found = Set(lane.indications.map(LaneRoadDirection.init))
        let shared = found.count > 1
        let width = min(size.width * 0.86, height * (shared ? 1.15 : 0.95))
        // Odnogi tylko po jednej stronie: cały rysunek zostaje na środku pasa.
        let sides = Set(found.map(\.side)).subtracting([0])
        let shift = shared && sides.count == 1 ? -(sides.first ?? 0) * width * 0.16 : 0
        let frame = CGRect(x: (size.width - width) / 2 + shift, y: (size.height - height) / 2,
                           width: width, height: height)
        let directions = found.isEmpty ? [.unknown] : found.sorted { $0.rawValue < $1.rawValue }
        let route = Set((lane.active ? lane.activeIndications : lane.validIndications).map(LaneRoadDirection.init))
        func leads(_ direction: LaneRoadDirection) -> Bool {
            (selected || alsoValid) && (route.isEmpty || route.contains(direction))
        }
        let main: Color = selected ? .astraOnAccent : (alsoValid ? .naviTextPrimary : .naviTextSecondary.opacity(0.6))
        // Kierunek zgodny z trasą rysujemy na końcu, nad przygaszonymi.
        for direction in directions.filter({ !leads($0) }) + directions.filter(leads) {
            let arrow = LaneArrow(direction, in: frame, shared: shared)
            let dimmed = (selected || alsoValid) && !leads(direction)
            var layer = context
            layer.opacity = dimmed ? 0.35 : 1
            layer.drawLayer { layer in
                layer.stroke(Path(arrow), with: .color(main),
                             style: StrokeStyle(lineWidth: arrow.lineWidth, lineCap: .butt, lineJoin: .round))
                if !arrow.head.isEmpty {
                    layer.fill(Path { $0.addLines(arrow.head); $0.closeSubpath() }, with: .color(main))
                }
            }
        }
    }

    private var accessibilityDescription: String {
        let lanes = guidance.lanes.enumerated().map { index, lane in
            let directions = lane.indications.map { LaneRoadDirection($0).label }.joined(separator: ", ")
            let status = isSelected(index) ? "zalecany do tego manewru"
                : (lane.valid || lane.active ? "również prowadzi trasą" : "nie prowadzi trasą tego manewru")
            return "Pas \(index + 1) od lewej: \(directions.isEmpty ? "kierunek nieokreślony" : directions), \(status)."
        }
        return (["Pasy przed manewrem.", guidance.instruction] + lanes).joined(separator: " ")
    }
}

private extension Path {
    init(_ arrow: LaneArrow) {
        self.init { path in
            path.move(to: arrow.start)
            for step in arrow.steps {
                switch step {
                case .line(let point): path.addLine(to: point)
                case .curve(let point, let control): path.addQuadCurve(to: point, control: control)
                }
            }
        }
    }
}
