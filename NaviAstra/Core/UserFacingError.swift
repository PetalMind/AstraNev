import Foundation
import OSLog

/// System frameworks describe failures in the device language and in technical terms.
/// The interface is always Polish, so only the app's own descriptions may reach it.
nonisolated enum UserFacingError {
    private static let logger = Logger(subsystem: "NaviAstra", category: "Errors")

    static func message(for error: Error, fallback: String) -> String {
        logger.error("\(fallback, privacy: .public) Szczegóły: \(String(describing: error), privacy: .private)")
        if let error = error as? URLError { return networkMessage(error.code) ?? fallback }
        if let error = error as? CocoaError { return fileMessage(error.code) ?? fallback }
        if error is DecodingError || error is EncodingError || error is CancellationError { return fallback }
        if let description = (error as? LocalizedError)?.errorDescription, !description.isEmpty { return description }
        return fallback
    }

    private static func networkMessage(_ code: URLError.Code) -> String? {
        switch code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            "Brak połączenia z internetem. Sprawdź sieć i spróbuj ponownie."
        case .timedOut:
            "Serwer nie odpowiedział na czas. Spróbuj ponownie za chwilę."
        case .networkConnectionLost:
            "Połączenie z internetem zostało przerwane. Spróbuj ponownie."
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .badServerResponse:
            "Usługa jest chwilowo niedostępna. Spróbuj ponownie później."
        default: nil
        }
    }

    private static func fileMessage(_ code: CocoaError.Code) -> String? {
        switch code {
        case .fileWriteOutOfSpace:
            "Brakuje miejsca na urządzeniu. Zwolnij pamięć i spróbuj ponownie."
        case .fileReadNoPermission, .fileWriteNoPermission:
            "Brak dostępu do pliku. Odblokuj urządzenie lub wybierz inny plik i spróbuj ponownie."
        case .fileReadNoSuchFile, .fileNoSuchFile:
            "Nie znaleziono pliku. Wybierz go ponownie."
        default: nil
        }
    }
}
