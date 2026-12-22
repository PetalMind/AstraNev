import Foundation
import Testing
@testable import NaviAstra

/// A misread query sends the driver to another place, so interpretation is critical.
@MainActor struct SearchQueryCriticalTests {
    @Test func onlyBuildingNumbersActAsHouseNumbers() {
        let cases: [(String, String?)] = [
            ("Długa 12, Warszawa", "12"), ("Długa 12A", "12a"), ("Kowalewko 12", "12"),
            ("3 Maja 5, Sopot", "5"), ("11 Listopada 11", "11"), ("Piotrkowska 10/5", "10/5"),
            ("Piotrkowska 10 m. 5, Łódź", "10"), ("Piotrkowska 10 lok. 5", "10"),
            ("3 Maja", nil), ("ul. 11 Listopada, Warszawa", nil), ("3-go Maja", nil),
            ("Aleja 1000-lecia", nil), ("Szkoła Podstawowa nr 12", nil), ("62-200 Gniezno", nil)
        ]
        for (query, expected) in cases {
            #expect(PhotonSearchProvider.houseNumber(in: query) == expected, "\(query)")
        }
    }

    @Test func coordinatesAreReadInEveryCommonNotation() throws {
        let queries = [
            "52.2297, 21.0122", "52,2297 21,0122", "52,2297; 21,0122", "52.2297° N, 21.0122° E",
            "E 21.0122 N 52.2297", "52°13'46.92\"N 21°0'43.92\"E", "geo:52.2297,21.0122?z=16",
            "https://maps.apple.com/?ll=52.2297,21.0122&q=Cel",
            "https://www.google.com/maps/place/Cel/@52.1,21.5,17z/data=!3d52.2297!4d21.0122"
        ]
        for query in queries {
            let coordinate = try #require(CoordinateQueryParser.coordinate(in: query), "\(query)")
            #expect(abs(coordinate.latitude - 52.2297) < 0.0001, "\(query)")
            #expect(abs(coordinate.longitude - 21.0122) < 0.0001, "\(query)")
        }
        let southWest = try #require(CoordinateQueryParser.coordinate(in: "33.86 S, 70.6 W"))
        #expect(southWest.latitude == -33.86 && southWest.longitude == -70.6)
        for query in ["Długa 12", "62-200 Gniezno", "95.0, 21.0", "3 Maja 5"] {
            #expect(CoordinateQueryParser.coordinate(in: query) == nil, "\(query)")
        }
    }

    @Test func aNameAfterACategoryIsNotBlindlyTreatedAsACity() {
        let classifier = QueryClassifier()
        for query in ["Hotel Europejski", "Restauracja Sphinx", "apteka Gemini"] {
            let intent = classifier.classify(query)
            #expect(intent.intent == .category)
            #expect(intent.namedPlaceText == QueryClassifier.normalize(query))
        }
        for query in ["hotel w Krakowie", "hotel, Kraków", "apteka przy Długiej"] {
            let intent = classifier.classify(query)
            #expect(intent.intent == .category && intent.location != nil)
            #expect(intent.namedPlaceText == nil, "\(query)")
        }
        let pizza = classifier.classify("Pizza Hut")
        #expect(pizza.intent == .brand && pizza.location == nil)
        #expect(classifier.classify("apteka w pobliżu").location == nil)
        #expect(QueryClassifier.original("lodz, dluga", in: "apteka  Łódź, Długa") == "Łódź, Długa")
    }

    @Test func aLocalityMustCarryTheRequestedName() {
        func area(_ name: String, category: String, key: String = "place") -> SearchResult {
            SearchResult(destination: Destination(name: name, coordinate: Coordinate(latitude: 50, longitude: 20)),
                         category: category, placeKey: key)
        }
        #expect(SearchLocality.names(area("Kraków", category: "city"), location: "krakowie"))
        #expect(SearchLocality.names(area("Długa", category: "residential", key: "highway"), location: "długiej"))
        #expect(!SearchLocality.names(area("Krakowska", category: "residential", key: "highway"), location: "krakowie"))
        #expect(!SearchLocality.names(area("Sfinksa", category: "residential", key: "highway"), location: "sphinx"))
        #expect(SearchLocality.townRank(area("Kraków", category: "city"))
            > SearchLocality.townRank(area("Kraków", category: "hamlet")))
        // A distant village must not outrank the street next to the driver.
        #expect(SearchLocality.scopeRank(area("Długa", category: "hamlet"))
            == SearchLocality.scopeRank(area("Długa", category: "residential", key: "highway")))
    }

    @Test func villageAddressesKeepTheVillageNextToTheNumber() {
        #expect(PostalAddressText.line(street: nil, houseNumber: "12", place: nil,
            postcode: "62-200", city: "Kowalewko") == "Kowalewko 12, 62-200")
        #expect(PostalAddressText.line(street: "Długa", houseNumber: "12", place: nil,
            postcode: "00-238", city: "Warszawa") == "Długa 12, 00-238 Warszawa")
    }

    @Test func contactLinksUseOneCompleteValue() throws {
        var details = try #require(PlaceDetails.partial(for: SearchResult(
            destination: Destination(name: "Miejsce", coordinate: Coordinate(latitude: 52, longitude: 21)))))
        for (phone, expected) in [
            ("+48 22 123 45 67;+48 22 765 43 21", "tel:+48221234567"), ("22 123 45 67 wew. 12", "tel:221234567"),
            ("022/123 45 67", "tel:0221234567"), ("22 123 45 67 / 22 765 43 21", "tel:221234567")
        ] {
            details.phone = phone
            #expect(details.phoneURL?.absoluteString == expected, "\(phone)")
        }
        details.website = "https://a.pl; https://b.pl"
        #expect(details.websiteURL?.absoluteString == "https://a.pl")
    }

    @Test func rawMapValuesNeverReachTheInterface() {
        #expect(OSMValueText.parkingType("multi-storey") == "wielopoziomowy")
        #expect(OSMValueText.parkingType("some_new_value") == nil)
        #expect(OSMValueText.schedule("Mo-Fr 08:00-18:00; PH off") == "pn–pt 08:00–18:00; święta zamknięte")
        #expect(OSMValueText.condition("no @ (Mo-Fr 08:00-18:00)") == "nie: pn–pt 08:00–18:00")
        #expect(OSMValueText.price("5 PLN/hour") == "5 zł/godz.")
    }
}
