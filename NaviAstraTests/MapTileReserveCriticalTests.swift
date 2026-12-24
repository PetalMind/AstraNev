import Foundation
import Testing
@testable import NaviAstra

/// Zapas stoi na drodze każdego kafla mapy, więc nie może oddać niczego poza gotowym kaflem.
struct MapTileReserveCriticalTests {
    @Test func reserveServesOnlyCompleteTilesAndLeavesOtherRequestsToTheMap() throws {
        let reserve = MapTileReserve()
        let ready = try #require(URL(string: "https://tiles.example/planet/20260101_pt/14/9148/5394.pbf?key=a"))
        let missing = try #require(URL(string: "https://tiles.example/planet/20260101_pt/14/9148/5395.pbf?key=a"))
        let style = try #require(URL(string: "https://tiles.example/styles/liberty"))
        reserve.store(Data([1, 2, 3]), headers: ["ETag": "x"], for: ready)

        var validation = URLRequest(url: ready)
        validation.setValue("x", forHTTPHeaderField: "If-None-Match")
        #expect(!reserve.serves(validation))
        #expect(!reserve.serves(URLRequest(url: missing)))
        #expect(!reserve.serves(URLRequest(url: style)))
        #expect(reserve.serves(URLRequest(url: ready)))
        #expect(reserve.take(ready)?.data == Data([1, 2, 3]))
        #expect(!reserve.serves(URLRequest(url: ready)))

        // Mapa może jeszcze korzystać z poprzedniego wydania tych samych kafli.
        let current = try #require(MapTileTemplate(template: "https://tiles.example/planet/20260108_pt/{z}/{x}/{y}.pbf?key=a"))
        #expect(current.matchingRelease(in: reserve.observedTemplates).url(.init(z: 14, x: 9148, y: 5394)) == ready)
    }
}
