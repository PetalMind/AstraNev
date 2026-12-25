import Foundation

/// Opłata w chwili przyjazdu. Brak danych nigdy nie oznacza parkingu bezpłatnego.
enum ParkingArrivalFee: Equatable, Sendable {
    case free
    case paid(price: String?, freeMinutes: Int?)
    /// Zapis mówi, że opłata obowiązuje w innych godzinach.
    case outsidePaidHours
    case timeDependent
    case unknown

    var title: String {
        switch self {
        case .free: "Bezpłatny"
        case .paid(let price, let freeMinutes):
            ["Płatny", price, freeMinutes.map { "bezpłatnie do \($0) min" }].compactMap { $0 }.joined(separator: " · ")
        case .outsidePaidHours: "O tej porze bez opłat"
        case .timeDependent: "Opłata zależy od godziny"
        case .unknown: "Brak danych o opłacie"
        }
    }

    var isFree: Bool { self == .free || self == .outsidePaidHours }
}

struct DestinationParkingOption: Identifiable, Equatable, Sendable {
    let id: String
    let destination: Destination
    let isStreet: Bool
    let tariff: ParkingTariff
    /// Surowe `fee`; bywa zapisane jako godziny płatności.
    let feeValue: String?
    var capacity: Int?
    let openingHours: String?
    /// Tylko do wstępnego wyboru. Na ekran trafia wyłącznie wyznaczony czas dojścia.
    let directDistance: Double
    var fee: ParkingArrivalFee = .unknown
    var walkingTime: TimeInterval?

    /// W krótkim wierszu wystarczy nazwa ulicy, bo rodzaj miejsca jest pod nią.
    var title: String { isStreet ? destination.address ?? "Bez nazwy ulicy" : destination.name }
    var details: String { isStreet ? "Przy ulicy · \(fee.title)" : fee.title }
    var walkingMinutes: Int? { walkingTime.map { max(1, Int(($0 / 60).rounded(.up))) } }
    var walkingText: String { walkingMinutes.map { "\($0) min pieszo" } ?? "Czas dojścia niedostępny" }
}

/// Parkingi i miejsca przy ulicy wokół jednego celu.
struct DestinationParkingArea: Sendable {
    struct Lot: Equatable, Sendable {
        let south: Double, west: Double, north: Double, east: Double
        let isPaid: Bool

        func contains(_ point: Coordinate, margin: Double = 25) -> Bool {
            let latitudeMargin = margin / 111_195
            let longitudeMargin = latitudeMargin / max(0.1, cos(point.latitude * .pi / 180))
            return point.latitude >= south - latitudeMargin && point.latitude <= north + latitudeMargin
                && point.longitude >= west - longitudeMargin && point.longitude <= east + longitudeMargin
        }
    }

    static let maximumWalk: TimeInterval = 15 * 60
    var options: [DestinationParkingOption]
    /// Wydzielone place wraz z parkingami dla klientów, których aplikacja nie proponuje.
    var lots: [Lot]
    var countryCode: String?
    var timeZoneIdentifier: String?
    var hasWalkingTimes = false

    /// Trasa już prowadzi na plac tego miejsca. Pojedyncze miejsca przy ulicy i płatne parkingi się nie liczą.
    func isOwnLot(_ target: POINavigationTarget?) -> Bool {
        guard let target, target.type == .parking || target.type == .parkingAccess else { return false }
        return lots.contains { !$0.isPaid && $0.contains(target.coordinate) }
    }

    func options(at arrival: Date) async -> [DestinationParkingOption] {
        var result: [DestinationParkingOption] = []
        for var option in options {
            guard !Task.isCancelled else { return [] }
            if hasWalkingTimes {
                guard let time = option.walkingTime, time <= Self.maximumWalk else { continue }
            }
            if let hours = option.openingHours,
               await isActive(hours, at: arrival, near: option.destination.coordinate) == false { continue }
            option.fee = await DestinationParkingRules.fee(option.tariff, value: option.feeValue) {
                await isActive($0, at: arrival, near: option.destination.coordinate)
            }
            result.append(option)
        }
        return result.sorted {
            let left = $0.walkingTime ?? $0.directDistance, right = $1.walkingTime ?? $1.directDistance
            return left == right ? $0.id < $1.id : left < right
        }
    }

    private func isActive(_ hours: String, at date: Date, near coordinate: Coordinate) async -> Bool? {
        await PlaceOpeningHours(rawValue: hours, coordinate: coordinate, countryCode: countryCode,
                                timeZoneIdentifier: timeZoneIdentifier).presentation(at: date).isOpen
    }
}

/// Reguły wyboru z danych OSM. Bez sieci, żeby dało się je sprawdzić testem.
enum DestinationParkingRules {
    nonisolated struct Element: Decodable, Sendable {
        nonisolated struct Point: Decodable, Sendable { let lat: Double; let lon: Double }
        nonisolated struct Bounds: Decodable, Sendable { let minlat: Double; let minlon: Double; let maxlat: Double; let maxlon: Double }
        let type: String
        let id: Int64
        let lat: Double?
        let lon: Double?
        let bounds: Bounds?
        let geometry: [Point?]?
        let tags: [String: String]?

        var coordinate: Coordinate? {
            if let lat, let lon { return Coordinate(latitude: lat, longitude: lon) }
            return bounds.map { Coordinate(latitude: ($0.minlat + $0.maxlat) / 2, longitude: ($0.minlon + $0.maxlon) / 2) }
        }
        var line: [Coordinate] {
            (geometry ?? []).compactMap { $0.map { Coordinate(latitude: $0.lat, longitude: $0.lon) } }
        }
    }

    private static let closedAccess: Set<String> = [
        "private", "no", "permit", "residents", "employees", "delivery", "disabled", "customers", "military",
        "emergency", "forestry", "agricultural", "guests", "staff"
    ]
    private static let streetTypes: Set<String> = ["street_side", "lane", "on_kerb", "half_on_kerb", "shoulder"]
    /// Wartości nowego `parking:strona` i starszego `parking:lane:strona`, które oznaczają dozwolony postój.
    private static let sideTypes: Set<String> = streetTypes.union(["yes", "parallel", "diagonal", "perpendicular", "marked"])
    private static let closedConditions: Set<String> = [
        "private", "residents", "customers", "disabled", "loading", "no_parking", "no_stopping", "no_standing", "permit"
    ]

    static func area(from elements: [Element], around center: Coordinate) -> DestinationParkingArea {
        var known = Set<String>()
        let unique = elements.filter { known.insert("\($0.type)-\($0.id)").inserted }
        let roads = unique.compactMap { element -> (name: String, line: [Coordinate], box: DestinationParkingArea.Lot)? in
            guard let tags = element.tags, tags["highway"] != nil, let name = tags["name"] else { return nil }
            let line = element.line
            guard line.count > 1, let south = line.map(\.latitude).min(), let north = line.map(\.latitude).max(),
                  let west = line.map(\.longitude).min(), let east = line.map(\.longitude).max() else { return nil }
            return (name, line, .init(south: south, west: west, north: north, east: east, isPaid: false))
        }
        var found: [DestinationParkingOption] = []
        var streetNames: [String: String] = [:]
        var lots: [DestinationParkingArea.Lot] = []

        func streetName(at coordinate: Coordinate) -> String? {
            var best: (name: String, distance: Double)?
            for road in roads where road.box.contains(coordinate, margin: 35) {
                guard let near = nearestPoint(to: coordinate, on: road.line), near.distance < best?.distance ?? 35 else { continue }
                best = (road.name, near.distance)
            }
            return best?.name
        }

        for element in unique {
            guard let tags = element.tags else { continue }
            let id = "\(element.type)-\(element.id)"
            if tags["amenity"] == "parking" {
                guard let coordinate = element.coordinate else { continue }
                let type = tags["parking"] ?? "surface"
                let isStreet = streetTypes.contains(type)
                let tariff = ParkingTariff.fromOSMTags(tags)
                let isPaid = tariff.status == .paid || tariff.status == .conditional
                if !isStreet, let bounds = element.bounds {
                    lots.append(.init(south: bounds.minlat, west: bounds.minlon, north: bounds.maxlat,
                                      east: bounds.maxlon, isPaid: isPaid))
                }
                guard isPublic(tags) else { continue }
                let street = streetName(at: coordinate)
                let name = isStreet ? streetSpacesName(street)
                    : tags["name"] ?? tags["official_name"]
                        ?? [lotTitle(type, parkAndRide: tags["park_ride"]), street].compactMap { $0 }.joined(separator: ", ")
                // Miejsce przy ulicy bez metadanych POI: inaczej wybór dojazdu mógłby przenieść cel na inny parking.
                let poi = isStreet ? nil : POIMetadata(provider: .openStreetMap, osmID: "\(element.type):\(element.id)",
                                                       category: "parking", brand: tags["brand"],
                                                       operatorName: tags["operator"])
                if isStreet, let street { streetNames[id] = street }
                found.append(DestinationParkingOption(
                    id: id, destination: Destination(name: name, coordinate: coordinate, address: street, poi: poi),
                    isStreet: isStreet, tariff: tariff, feeValue: tags["fee"],
                    capacity: tags["capacity"].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil },
                    openingHours: tags["opening_hours"], directDistance: coordinate.distance(to: center)))
            } else if tags["highway"] != nil, let sides = ParkingInformation.fromOSMTags(tags)?.streetSides,
                      let side = usableSide(sides), let near = nearestPoint(to: center, on: element.line) {
                let feeTags = sideFeeTags(side)
                if let name = tags["name"] { streetNames[id] = name }
                found.append(DestinationParkingOption(
                    id: id, destination: Destination(name: streetSpacesName(tags["name"]),
                                                     coordinate: near.point, address: tags["name"]),
                    isStreet: true, tariff: .fromOSMTags(feeTags), feeValue: feeTags["fee"], capacity: nil,
                    openingHours: side.openingHours, directDistance: near.distance))
            }
        }
        return DestinationParkingArea(options: merged(found, streetNames: streetNames), lots: lots)
    }

    private static func isPublic(_ tags: [String: String]) -> Bool {
        for key in ["access", "motor_vehicle", "motorcar"] {
            if let value = tags[key]?.lowercased(), closedAccess.contains(value) { return false }
        }
        if ["garage_boxes", "carports", "sheds"].contains(tags["parking"] ?? "") { return false }
        // „Tylko dla autokarów” lub „tylko dla osób z niepełnosprawnością”.
        if ["bus", "coach", "tourist_bus", "hgv", "disabled", "taxi"].contains(where: { tags[$0] == "designated" }) { return false }
        if let capacity = tags["capacity"].flatMap(Int.init), capacity > 0,
           let disabled = tags["capacity:disabled"].flatMap(Int.init), disabled >= capacity { return false }
        return true
    }

    private static func usableSide(_ sides: [ParkingSideRule]) -> ParkingSideRule? {
        let usable = sides.filter { side in
            guard let type = side.parkingType, sideTypes.contains(type) else { return false }
            if let access = side.access, closedAccess.contains(access) { return false }
            if let condition = side.parkingCondition, closedConditions.contains(condition) { return false }
            return side.restriction == nil || side.restriction == "none" || side.restriction == "no"
        }
        return usable.first { sideFeeTags($0)["fee"] != nil } ?? usable.first
    }

    private static func sideFeeTags(_ side: ParkingSideRule) -> [String: String] {
        var tags: [String: String] = [:]
        tags["fee"] = side.fee ?? ["free": "no", "disc": "no", "ticket": "yes"][side.parkingCondition ?? ""]
        tags["fee:conditional"] = side.feeCondition
        tags["charge"] = side.charge
        tags["charge:conditional"] = side.chargeConditional
        return tags
    }

    private static func streetSpacesName(_ street: String?) -> String {
        ["Parking uliczny", street].compactMap { $0 }.joined(separator: ", ")
    }

    private static func lotTitle(_ type: String, parkAndRide: String?) -> String {
        switch type {
        case "underground": "Parking podziemny"
        case "multi-storey", "multistorey": "Parking wielopoziomowy"
        case "rooftop": "Parking na dachu"
        default: parkAndRide != nil && parkAndRide != "no" ? "Parking P+R" : "Parking"
        }
    }

    /// Jedna ulica to w danych często kilkanaście małych pól. Lista pokazuje ulicę raz, w miejscu najbliższym celu.
    private static func merged(_ options: [DestinationParkingOption],
                               streetNames: [String: String]) -> [DestinationParkingOption] {
        var result: [DestinationParkingOption] = []
        for option in options.sorted(by: { $0.directDistance == $1.directDistance ? $0.id < $1.id : $0.directDistance < $1.directDistance }) {
            let same = result.firstIndex { other in
                guard other.isStreet == option.isStreet else { return false }
                let gap = other.destination.coordinate.distance(to: option.destination.coordinate)
                guard option.isStreet else { return gap < 25 }
                guard other.tariff == option.tariff, other.feeValue == option.feeValue else { return false }
                if let name = streetNames[option.id] { return streetNames[other.id] == name }
                return streetNames[other.id] == nil && gap < 120
            }
            if let same {
                if option.isStreet {
                    result[same].capacity = result[same].capacity.flatMap { left in option.capacity.map { left + $0 } }
                }
            } else { result.append(option) }
        }
        return result
    }

    /// Najbliższe dojściem, z co najmniej jednym bezpłatnym, jeśli taki jest w zasięgu krótkiego spaceru.
    static func suggestions(from options: [DestinationParkingOption], limit: Int = 3) -> [DestinationParkingOption] {
        // Ta sama ulica z inną opłatą zajmowałaby drugie miejsce na krótkiej liście.
        var names = Set<String>()
        let unique = options.filter { !$0.isStreet || names.insert($0.destination.name).inserted }
        var picked = Array(unique.prefix(limit))
        if picked.count == limit, !picked.contains(where: { $0.fee.isFree }),
           let free = options.first(where: { $0.fee.isFree && ($0.walkingTime ?? .infinity) <= 600 }) {
            picked[picked.firstIndex { $0.isStreet && $0.destination.name == free.destination.name } ?? limit - 1] = free
        }
        return picked
    }

    /// Do macierzy trafiają najbliższe pozycje i kilka dalszych bezpłatnych.
    static func candidates(_ options: [DestinationParkingOption], limit: Int = 16) -> [DestinationParkingOption] {
        Array(options.prefix(limit)) + options.dropFirst(limit).filter { $0.tariff.status == .free }.prefix(4)
    }

    static func fee(_ tariff: ParkingTariff, value: String?,
                    isActive: (String) async -> Bool?) async -> ParkingArrivalFee {
        let price = tariff.hourlyRate == nil && tariff.dailyRate == nil ? nil : tariff.chargeDescription.map {
            OSMValueText.price($0).replacingOccurrences(of: #"(?<=\d)\.(?=\d)"#, with: ",", options: .regularExpression)
        }
        let paid = ParkingArrivalFee.paid(price: price, freeMinutes: tariff.freeMinutes)
        let fixed = value?.lowercased()
        // `fee=Mo-Fr 08:00-18:00` jest dozwolonym zapisem godzin płatności.
        if let value, fixed != "yes", fixed != "no", value.contains(where: \.isNumber) {
            return switch await isActive(value) {
            case true?: paid
            case false?: .outsidePaidHours
            case nil: .timeDependent
            }
        }
        if let rule = tariff.feeCondition.flatMap(hoursRule) {
            switch (await isActive(rule.hours), rule.isPaid) {
            case (true?, true): return paid
            case (true?, false): return .free
            case (false?, true):
                // `fee=yes` razem z godzinami opłat jest sprzeczne; nie obiecujemy darmowego postoju.
                return fixed == "yes" ? .timeDependent : .outsidePaidHours
            case (false?, false): return fixed == "yes" ? paid : .timeDependent
            case (nil, _): return .timeDependent
            }
        }
        switch tariff.status {
        case .free: return .free
        case .paid: return paid
        case .conditional: return .timeDependent
        case .unknown: return .unknown
        }
    }

    /// `yes @ (Mo-Fr 8:00-20:00)`. Złożone warunki i zależne od długości postoju zostają nierozstrzygnięte.
    private static func hoursRule(_ condition: String) -> (isPaid: Bool, hours: String)? {
        let parts = condition.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let value = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
        let hours = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "() "))
        guard value == "yes" || value == "no", !hours.isEmpty,
              !hours.contains("stay"), !hours.contains("duration") else { return nil }
        return (value == "yes", hours)
    }

    static func nearestPoint(to target: Coordinate, on line: [Coordinate]) -> (point: Coordinate, distance: Double)? {
        guard line.count > 1 else { return nil }
        let metersPerLatitude = 111_195.0
        let metersPerLongitude = metersPerLatitude * cos(target.latitude * .pi / 180)
        var best: (x: Double, y: Double, distance: Double)?
        for (start, end) in zip(line, line.dropFirst()) {
            let x1 = (start.longitude - target.longitude) * metersPerLongitude
            let y1 = (start.latitude - target.latitude) * metersPerLatitude
            let dx = (end.longitude - start.longitude) * metersPerLongitude
            let dy = (end.latitude - start.latitude) * metersPerLatitude
            let length = dx * dx + dy * dy
            let share = length > 0 ? min(1, max(0, -(x1 * dx + y1 * dy) / length)) : 0
            let x = x1 + share * dx, y = y1 + share * dy, distance = hypot(x, y)
            if distance < best?.distance ?? .infinity { best = (x, y, distance) }
        }
        return best.map {
            (Coordinate(latitude: target.latitude + $0.y / metersPerLatitude,
                        longitude: target.longitude + $0.x / metersPerLongitude), $0.distance)
        }
    }
}

@MainActor
enum DestinationParkingProvider {
    nonisolated private struct Response: Decodable, Sendable {
        let elements: [DestinationParkingRules.Element]
        let remark: String?
    }
    private static var cache: [String: (area: DestinationParkingArea, loadedAt: Date)] = [:]

    /// `walkingTimes` zwraca czas dojścia z każdego punktu do wejścia albo `nil`, gdy usługa nie odpowiada.
    static func area(around center: Coordinate, urgent: Bool,
                     walkingTimes: ([Coordinate]) async -> [TimeInterval?]?) async throws -> DestinationParkingArea {
        let key = "\(Int((center.latitude * 10_000).rounded()))/\(Int((center.longitude * 10_000).rounded()))"
        var area: DestinationParkingArea
        if let cached = cache[key], Date().timeIntervalSince(cached.loadedAt) < 3_600 {
            area = cached.area
            if area.hasWalkingTimes || area.options.isEmpty { return area }
        } else {
            area = DestinationParkingRules.area(from: try await load(around: center, urgent: urgent), around: center)
            area.options = DestinationParkingRules.candidates(area.options)
            if !area.options.isEmpty {
                let context = await PlaceTimeZoneResolver.context(for: center)
                area.timeZoneIdentifier = context?.timeZoneIdentifier
                area.countryCode = context?.countryCode
            }
        }
        if !area.options.isEmpty, let times = await walkingTimes(area.options.map(\.destination.coordinate)),
           times.count == area.options.count, times.contains(where: { $0 != nil }) {
            for index in area.options.indices { area.options[index].walkingTime = times[index] }
            area.hasWalkingTimes = true
        }
        try Task.checkCancellation()
        if cache.count >= 12 { cache.removeAll() }
        cache[key] = (area, Date())
        return area
    }

    private static func load(around center: Coordinate, urgent: Bool) async throws -> [DestinationParkingRules.Element] {
        let point = "\(center.latitude),\(center.longitude)"
        let query = """
        [out:json][timeout:10];
        nwr(around:600,\(point))[amenity=parking];
        out tags bb;
        (
          way(around:400,\(point))[highway][~"^parking:(lane:)?(left|right|both)$"~"."];
          way(around:640,\(point))[highway~"^(trunk|primary|secondary|tertiary|unclassified|residential|living_street|pedestrian)$"][name];
        );
        out tags geom;
        """
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "data", value: query)]
        var request = URLRequest(url: MapRoadPOIEndpoint.url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await OSMRequestTransport.shared.data(
            for: request, priority: urgent, maximumDuration: 15)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NearbyPlaceError.unavailable
        }
        let decoded = try await decode(data)
        guard decoded.remark == nil else { throw NearbyPlaceError.unavailable }
        return decoded.elements
    }

    @concurrent private static func decode(_ data: Data) async throws -> Response {
        try JSONDecoder().decode(Response.self, from: data)
    }
}
