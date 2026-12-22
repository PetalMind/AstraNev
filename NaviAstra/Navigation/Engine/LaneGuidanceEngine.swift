import Foundation

nonisolated struct LaneGuidance: Sendable {
    let lanes: [TurnLaneGuidance]
    let selectedIndices: [Int]
    let providerPreferred: Bool
    let instruction: String

    /// Without the lane strip in view, "highlighted lanes" means nothing, so count from the left.
    var spokenInstruction: String? {
        guard selectedIndices.count < lanes.count, let first = selectedIndices.first,
              let last = selectedIndices.last else { return nil }
        if first == 0 || last == lanes.count - 1, last - first + 1 == selectedIndices.count { return instruction }
        if selectedIndices.count == 1 {
            return lanes.count == 3 ? "Zajmij środkowy pas." : "Zajmij pas numer \(first + 1) od lewej."
        }
        return "Zajmij pas numer \(selectedIndices.map { String($0 + 1) }.joined(separator: " lub ")) od lewej."
    }
}

nonisolated enum LaneGuidanceEngine {
    static func guidance(for maneuver: Maneuver) -> LaneGuidance? {
        let lanes = maneuver.lanes
        guard lanes.count >= 2, lanes.count <= 16 else { return nil }
        let active = lanes.indices.filter { lanes[$0].active }
        let valid = lanes.indices.filter { lanes[$0].valid || lanes[$0].active }
        guard !valid.isEmpty else { return nil }
        let selected = active.isEmpty ? valid : active
        let contiguous = zip(selected, selected.dropFirst()).allSatisfy { $1 == $0 + 1 }
        let instruction: String
        if selected.count == lanes.count {
            instruction = "Możesz korzystać ze wszystkich wskazanych pasów."
        } else if !contiguous {
            instruction = "Wybierz jeden z wyróżnionych pasów."
        } else {
            // Lane order is the router's physical order, also used by the arrow strip.
            let side = selected.last == lanes.count - 1 ? "praw" : selected.first == 0 ? "lew" : nil
            let action = active.isEmpty ? "Wybierz jeden z" : "Trzymaj się"
            if selected.count == 1, let side {
                instruction = active.isEmpty ? "Wybierz \(side)y pas." : "Trzymaj się \(side)ego pasa."
            } else if let side {
                let count = [2: "dwóch", 3: "trzech", 4: "czterech"][selected.count] ?? String(selected.count)
                instruction = "\(action) \(count) \(side)ych pasów."
            } else {
                instruction = "\(action) wyróżnionych pasów."
            }
        }
        return LaneGuidance(lanes: lanes, selectedIndices: selected,
                            providerPreferred: !active.isEmpty, instruction: instruction)
    }
}
