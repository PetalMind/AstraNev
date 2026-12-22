#if os(iOS)
import Foundation

/// Physical scale stays unchanged. Small projected objects use a coarse source
/// mesh; subpixel objects retain the map's existing fallback presentation.
struct MapEnvironmentModelPolicy {
    static let minimumZoom = 15.0
    /// Niżej las pokazuje płaski wzór koron.
    static let minimumForestZoom = 15.5
    let navigating: Bool
    let constrained: Bool
    var entrySpan: Double { navigating ? 1.8 : 2.8 }
    var retainedSpan: Double { navigating ? 1.3 : 2.0 }
    var standardSpan: Double { navigating ? 5 : 7 }
    var fullSpan: Double { navigating ? 14 : 16 }
    /// Dotyczy drzew z danych i wyposażenia ulic.
    var maximumTriangles: Int { constrained ? 20_000 : (navigating ? 95_000 : 125_000) }
    /// Posadzone drzewa mają osobny budżet: średnio około 90 trójkątów na drzewo.
    var maximumForestTrees: Int { constrained ? 120 : (navigating ? 600 : 800) }
    var forestRadius: Double { constrained ? 180 : (navigating ? 300 : 420) }
    var refreshInterval: TimeInterval { constrained ? 0.9 : (navigating ? 0.5 : 0.4) }
}
#endif
