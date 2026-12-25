import Foundation
import Testing
@testable import NaviAstra

/// Zła podpowiedź wysyła kierowcę na prywatny parking, obiecuje darmowy postój albo straszy zamkniętym celem.
@MainActor
struct DestinationAdviceCriticalTests {
    private let center = Coordinate(latitude: 52.2300, longitude: 21.0000)

    private func parking(_ id: Int, metersNorth: Double, _ tags: [String: String]) -> [String: Any] {
        let latitude = center.latitude + metersNorth / 111_195
        return ["type": "way", "id": id, "tags": tags.merging(["amenity": "parking"]) { $1 },
                "bounds": ["minlat": latitude - 0.00005, "maxlat": latitude + 0.00005,
                           "minlon": 20.9999, "maxlon": 21.0001]]
    }

    private func area(_ objects: [[String: Any]]) throws -> DestinationParkingArea {
        let data = try JSONSerialization.data(withJSONObject: objects)
        return DestinationParkingRules.area(
            from: try JSONDecoder().decode([DestinationParkingRules.Element].self, from: data), around: center)
    }

    @Test func offersOnlyPublicParkingAndEachStreetOnce() throws {
        let street: [String: Any] = ["type": "way", "id": 90, "tags": ["highway": "residential", "name": "Polna"],
            "geometry": [["lat": 52.2290, "lon": 21.0000], ["lat": 52.2330, "lon": 21.0000]]]
        let closed: [String: Any] = ["type": "way", "id": 91,
            "tags": ["highway": "residential", "name": "Leśna", "parking:both": "no", "parking:left:restriction": "no_stopping"],
            "geometry": [["lat": 52.2300, "lon": 21.0020], ["lat": 52.2310, "lon": 21.0020]]]
        let open: [String: Any] = ["type": "way", "id": 92,
            "tags": ["highway": "residential", "name": "Cicha", "parking:right": "lane", "parking:right:fee": "no"],
            "geometry": [["lat": 52.2300, "lon": 20.9970], ["lat": 52.2310, "lon": 20.9970]]]
        let result = try area([
            parking(1, metersNorth: 40, ["parking": "street_side", "fee": "yes", "capacity": "4"]),
            parking(2, metersNorth: 120, ["parking": "street_side", "fee": "yes", "capacity": "6"]),
            parking(3, metersNorth: 60, ["parking": "surface", "access": "private"]),
            parking(4, metersNorth: 80, ["parking": "surface", "access": "customers"]),
            parking(5, metersNorth: 90, ["parking": "street_side", "capacity": "2", "capacity:disabled": "2"]),
            parking(6, metersNorth: 200, ["parking": "underground", "name": "Garaż"]),
            street, closed, open
        ])
        #expect(result.options.map(\.id) == ["way-1", "way-6", "way-92"])
        #expect(result.options.first?.capacity == 10)
        #expect(result.options.first?.title == "Polna")
        // Dojazd do miejsca przy ulicy nie może zostać przeniesiony na inny parking.
        #expect(result.options.first?.destination.poi == nil)
        #expect(result.options.last?.tariff.status == .free)

        func target(_ metersNorth: Double) -> POINavigationTarget {
            POINavigationTarget(coordinate: Coordinate(latitude: center.latitude + metersNorth / 111_195, longitude: 21),
                                type: .parkingAccess, confidence: 1)
        }
        #expect(result.isOwnLot(target(80)))
        #expect(!result.isOwnLot(target(140)))
    }

    @Test func feeIsNeverPromisedAsFreeWithoutData() async {
        func fee(_ tags: [String: String], active: Bool?) async -> ParkingArrivalFee {
            await DestinationParkingRules.fee(.fromOSMTags(tags), value: tags["fee"]) { _ in active }
        }
        let paidHours = "yes @ (Mo-Fr 08:00-20:00)"
        #expect(await fee([:], active: nil) == .unknown)
        #expect(await fee(["fee": "no"], active: nil) == .free)
        #expect(await fee(["fee": "yes", "charge": "4.50 PLN/hour"], active: nil)
            == .paid(price: "4,50 zł/godz.", freeMinutes: nil))
        #expect(await fee(["fee:conditional": paidHours], active: true) == .paid(price: nil, freeMinutes: nil))
        #expect(await fee(["fee:conditional": paidHours], active: false) == .outsidePaidHours)
        #expect(await fee(["fee:conditional": paidHours], active: nil) == .timeDependent)
        // Sprzeczny zapis z Poznania: „płatny” i „płatny w godzinach”.
        #expect(await fee(["fee": "yes", "fee:conditional": paidHours], active: false) == .timeDependent)
        #expect(await fee(["fee": "Mo-Fr 08:00-18:00"], active: false) == .outsidePaidHours)
    }

    @Test func warnsOnlyAboutCertainClosureAtTheVisit() {
        let visit = Date(timeIntervalSince1970: 1_800_000_000)
        func notice(open: Bool?, changeAfter minutes: Double?) -> ArrivalHoursNotice? {
            ArrivalHoursNotice(placeID: UUID(), visit: visit, presentation: OpeningHoursPresentation(
                isAvailable: open != nil, isOpen: open, statusText: nil, weeklyRows: nil, failure: nil,
                nextChange: minutes.map { visit.addingTimeInterval($0 * 60) },
                nextChangeText: minutes == nil ? nil : "o 08:00"), timeZone: .current)
        }
        #expect(notice(open: false, changeAfter: 600)?.kind == .closed)
        #expect(notice(open: false, changeAfter: nil)?.kind == .closed)
        #expect(notice(open: true, changeAfter: 10)?.kind == .closingSoon)
        #expect(notice(open: true, changeAfter: 40) == nil)
        #expect(notice(open: true, changeAfter: nil) == nil)
        #expect(notice(open: nil, changeAfter: nil) == nil)
    }
}
