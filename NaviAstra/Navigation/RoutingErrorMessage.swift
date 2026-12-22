import CoreLocation
import Foundation
import MapKit

/// The visible text of a planning failure. System frameworks describe their
/// errors in English or with domain codes; those belong in logs and diagnostics.
enum RoutingErrorMessage {
    static func text(for error: Error) -> String {
        if let error = error as? URLError { return text(for: error.code) }
        if error is DecodingError || error is EncodingError {
            return "Usługa zwróciła nieprawidłowe dane. Spróbuj ponownie później."
        }
        if error is CancellationError { return "Przerwano wyznaczanie." }
        // Errors defined by the app have reviewed Polish descriptions.
        if let description = (error as? LocalizedError)?.errorDescription, !isSystemError(error) {
            return description
        }
        let system = error as NSError
        switch system.domain {
        case NSURLErrorDomain:
            return text(for: URLError.Code(rawValue: system.code))
        case MKErrorDomain:
            switch MKError.Code(rawValue: UInt(max(0, system.code))) {
            case .loadingThrottled: return "Mapy Apple ograniczyły liczbę zapytań. Odczekaj chwilę i spróbuj ponownie."
            case .placemarkNotFound: return "Nie znaleziono wskazanego miejsca w Mapach Apple."
            case .directionsNotFound: return "Nie znaleziono trasy między wybranymi punktami."
            default: return "Mapy Apple są chwilowo niedostępne. Spróbuj ponownie później."
            }
        case kCLErrorDomain:
            return "Nie udało się ustalić lokalizacji. Sprawdź dostęp do lokalizacji i sygnał GPS."
        default:
            return "Wystąpił nieoczekiwany błąd. Spróbuj ponownie."
        }
    }

    private static func isSystemError(_ error: Error) -> Bool {
        let domain = (error as NSError).domain
        return [NSURLErrorDomain, NSCocoaErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain,
                MKErrorDomain, kCLErrorDomain].contains(domain)
    }

    private static func text(for code: URLError.Code) -> String {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff, .callIsActive:
            return "Brak połączenia z internetem. Sprawdź sieć i spróbuj ponownie."
        case .timedOut:
            return "Serwer nie odpowiedział na czas. Spróbuj ponownie."
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "Nie można połączyć się z serwerem. Sprawdź internet lub adres serwera."
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
            return "Nie udało się nawiązać bezpiecznego połączenia z serwerem."
        default:
            return "Usługa jest chwilowo niedostępna. Spróbuj ponownie później."
        }
    }
}
