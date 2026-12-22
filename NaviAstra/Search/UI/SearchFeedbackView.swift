import SwiftUI

/// A presentation-only state: requests and cancellation remain owned by SearchStore.
struct SearchFeedbackView: View {
    enum State {
        case minimumQuery
        case loading(hasResults: Bool)
        case failure(message: String, canRetry: Bool)
        case noResults(query: String)
    }

    let state: State
    var onRetry: () -> Void = {}
    var onEditQuery: (() -> Void)? = nil

    var body: some View {
        Group {
            switch state {
            case .minimumQuery:
                AstraNotice("Wpisz co najmniej 2 znaki, aby wyszukać.", symbol: "character.cursor.ibeam", tint: .astraInfo)
            case .loading(let hasResults):
                AstraLoadingRow(title: hasResults ? "Uzupełnianie wyników…" : "Wyszukiwanie miejsc…")
            case .failure(let message, let canRetry):
                AstraEmptyState("Wyszukiwanie niedostępne",
                                message: canRetry ? message : message + "\n\nMożesz też zmienić obszar wyszukiwania.",
                                symbol: "exclamationmark.magnifyingglass", tint: .astraWarning) {
                    if canRetry {
                        AstraActionButton("Ponów wyszukiwanie", symbol: "arrow.clockwise", action: onRetry)
                    }
                }
            case .noResults(let query):
                AstraEmptyState("Brak wyników",
                                message: "Nie znaleziono miejsc dla „\(query)”. Dopisz miejscowość, zmień nazwę lub obszar wyszukiwania.",
                                symbol: "mappin.slash") {
                    if let onEditQuery {
                        AstraActionButton("Zmień zapytanie", symbol: "pencil", kind: .secondary, action: onEditQuery)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
