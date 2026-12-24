import CoreLocation
import Foundation
import MapLibre
import OSLog

/// Adres kafla rozbity na część przed i po numerach, żeby porównywać i budować adresy bez zgadywania.
nonisolated struct MapTileTemplate: Hashable, Sendable {
    let prefix: String
    let suffix: String

    /// Szablon z TileJSON. Inne układy (np. z subdomenami) zostawiamy samemu MapLibre.
    init?(template: String) {
        let parts = template.components(separatedBy: "{z}/{x}/{y}")
        guard parts.count == 2, parts[0].hasPrefix("https://"), !(parts[0] + parts[1]).contains("{") else { return nil }
        prefix = parts[0]; suffix = parts[1]
    }

    /// Szablon odczytany z adresu, o który poprosiła mapa. Dotyczy wyłącznie kafli wektorowych.
    init?(url: URL) {
        guard url.scheme == "https", let host = url.host, !host.hasSuffix(".invalid") else { return nil }
        let text = url.absoluteString
        let query = text.firstIndex(of: "?") ?? text.endIndex
        let parts = text[..<query].split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 6, let last = parts.last else { return nil }
        let row = last.prefix { $0 != "." }, format = last.dropFirst(row.count)
        guard ["", ".pbf", ".mvt"].contains(String(format)),
              [parts[parts.count - 3], parts[parts.count - 2], row].allSatisfy({ Int($0) != nil }) else { return nil }
        prefix = parts.dropLast(3).joined(separator: "/") + "/"
        suffix = String(format) + String(text[query...])
    }

    func url(_ tile: MapTileAddress) -> URL? {
        URL(string: prefix + "\(tile.z)/\(tile.x)/\(tile.y)" + suffix)
    }

    /// Dostawca zmienia datę wydania w ścieżce, a mapa może jeszcze korzystać z poprzedniego.
    /// Wyprzedzenie ma sens tylko dla tych adresów, o które mapa rzeczywiście poprosi.
    func matchingRelease(in observed: [MapTileTemplate]) -> MapTileTemplate {
        guard !observed.contains(self) else { return self }
        let own = prefix.split(separator: "/")
        return observed.last { other in
            guard other.suffix == suffix else { return false }
            let parts = other.prefix.split(separator: "/")
            guard parts.count == own.count else { return false }
            let changed = zip(own, parts).filter { $0 != $1 }
            return changed.count == 1 && changed.allSatisfy { ($0.first?.isNumber ?? false) && ($1.first?.isNumber ?? false) }
        } ?? self
    }
}

nonisolated struct MapTileAddress: Hashable, Sendable {
    let z: Int
    let x: Int
    let y: Int

    /// Kafle pasa wokół drogi przed pojazdem, od najbliższych. Pas poszerza się z odległością,
    /// tak jak teren widoczny w pochylonym widoku.
    static func corridor(along path: [CLLocationCoordinate2D], margin near: Double, zoom: Int, limit: Int) -> [MapTileAddress] {
        let count = Double(1 << zoom)
        var seen = Set<MapTileAddress>(), result: [MapTileAddress] = []
        for (index, point) in path.enumerated() where CLLocationCoordinate2DIsValid(point) && abs(point.latitude) < 84 {
            let margin = near + min(340, Double(index) * 30)
            let latitude = margin / 111_320, longitude = latitude / max(0.1, cos(point.latitude * .pi / 180))
            func column(_ offset: Double) -> Int {
                let share = (point.longitude + offset + 180) / 360
                return Int((share * count).rounded(.down))
            }
            func row(_ offset: Double) -> Int {
                let angle: Double = (point.latitude + offset) * .pi / 360
                let mercator = log(tan(.pi / 4 + angle)) / .pi
                return Int(((1 - mercator) / 2 * count).rounded(.down))
            }
            // Przy dużym zbliżeniu kafel jest węższy niż pas, więc liczą się też kafle między jego brzegami.
            let middleColumn = column(0), middleRow = row(0)
            var around: [(column: Int, row: Int, distance: Int)] = []
            for y in row(latitude)...row(-latitude) {
                for x in column(-longitude)...column(longitude) {
                    let dx = x - middleColumn, dy = y - middleRow
                    around.append((x, y, dx * dx + dy * dy))
                }
            }
            around.sort { $0.distance < $1.distance }
            for (column, row, _) in around {
                let wrapped = ((column % (1 << zoom)) + (1 << zoom)) % (1 << zoom)
                guard (0..<(1 << zoom)).contains(row) else { continue }
                let tile = MapTileAddress(z: zoom, x: wrapped, y: row)
                if seen.insert(tile).inserted { result.append(tile) }
                if result.count >= limit { return result }
            }
        }
        return result
    }
}

/// Gotowe kafle czekające na mapę. Trzymamy je w pamięci krótko i w małej liczbie:
/// po odebraniu przez MapLibre trafiają do jego własnego magazynu.
nonisolated final class MapTileReserve: @unchecked Sendable {
    static let shared = MapTileReserve()
    static let capacity = 20 * 1_024 * 1_024
    static let lifetime: TimeInterval = 600

    struct Tile: Sendable {
        let data: Data
        let headers: [String: String]
        let stored: Date
    }
    private let lock = NSLock()
    private var tiles: [String: Tile] = [:]
    private var bytes = 0
    private var requested: [String: Date] = [:]
    private var templates: [MapTileTemplate] = []
    private var agent: String?
    private var servedCount = 0

    /// Prośby mapy uczą, z którego wydania korzysta i czego nie trzeba już pobierać.
    /// Zwraca `true` tylko dla kafla, który jest gotowy w całości.
    func serves(_ request: URLRequest, now: Date = Date()) -> Bool {
        guard let url = request.url, let template = MapTileTemplate(url: url) else { return false }
        let key = url.absoluteString
        // Ponowne sprawdzenie posiadanego kafla należy do MapLibre: odpowiada na nie serwer.
        let conditional = request.value(forHTTPHeaderField: "If-None-Match") != nil
            || request.value(forHTTPHeaderField: "If-Modified-Since") != nil
        return lock.withLock {
            if templates.last != template {
                templates.removeAll { $0 == template }
                templates.append(template)
                if templates.count > 8 { templates.removeFirst() }
            }
            if let agent = request.value(forHTTPHeaderField: "User-Agent") { self.agent = agent }
            requested[key] = now
            if requested.count > 800 {
                requested = requested.filter { now.timeIntervalSince($0.value) < Self.lifetime }
                if requested.count > 800 { requested = [key: now] }
            }
            guard !conditional, let tile = tiles[key] else { return false }
            return now.timeIntervalSince(tile.stored) < Self.lifetime
        }
    }

    func take(_ url: URL) -> Tile? {
        lock.withLock {
            guard let tile = tiles.removeValue(forKey: url.absoluteString) else { return nil }
            bytes -= tile.data.count
            servedCount += 1
            return tile
        }
    }

    func store(_ data: Data, headers: [String: String], for url: URL, now: Date = Date()) {
        lock.withLock {
            let key = url.absoluteString
            // Mapa zdążyła poprosić sama; drugi egzemplarz byłby zbędny.
            guard requested[key].map({ now.timeIntervalSince($0) >= Self.lifetime }) ?? true else { return }
            bytes += data.count - (tiles[key]?.data.count ?? 0)
            tiles[key] = Tile(data: data, headers: headers, stored: now)
            for old in tiles.sorted(by: { $0.value.stored < $1.value.stored }) {
                guard bytes > Self.capacity || now.timeIntervalSince(old.value.stored) >= Self.lifetime else { break }
                bytes -= old.value.data.count
                tiles[old.key] = nil
            }
        }
    }

    func needs(_ url: URL, now: Date = Date()) -> Bool {
        lock.withLock {
            let key = url.absoluteString
            if let tile = tiles[key], now.timeIntervalSince(tile.stored) < Self.lifetime { return false }
            return requested[key].map { now.timeIntervalSince($0) >= Self.lifetime } ?? true
        }
    }

    var observedTemplates: [MapTileTemplate] { lock.withLock { templates } }
    var userAgent: String? { lock.withLock { agent } }
    var served: Int { lock.withLock { servedCount } }
}

/// Oddaje mapie kafel pobrany wcześniej. Wszystkie inne prośby idą dotychczasową drogą MapLibre.
nonisolated final class PreparedTileURLProtocol: URLProtocol, @unchecked Sendable {
    private let stateLock = NSLock()
    private var fallback: URLSessionDataTask?
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { MapTileReserve.shared.serves(request) }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL)); return
        }
        if let tile = MapTileReserve.shared.take(url),
           let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: tile.headers) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: tile.data)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        // Zapas mógł zniknąć między pytaniem a odbiorem. Mapa dostaje wtedy zwykłą odpowiedź serwera.
        let task = MapTilePrefetcher.session.dataTask(with: request) { [weak self] data, response, error in
            guard let self, !self.stateLock.withLock({ self.stopped }) else { return }
            if let data, let http = response as? HTTPURLResponse,
               let plain = HTTPURLResponse(url: url, statusCode: http.statusCode, httpVersion: "HTTP/1.1",
                                           headerFields: MapTilePrefetcher.headers(of: http)) {
                self.client?.urlProtocol(self, didReceive: plain, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            } else {
                self.client?.urlProtocol(self, didFailWithError: error ?? URLError(.badServerResponse))
            }
        }
        stateLock.withLock { fallback = task }
        task.resume()
    }

    override func stopLoading() {
        stateLock.withLock { stopped = true; fallback?.cancel(); fallback = nil }
    }
}

/// Podczas jazdy pobiera kafle pasa drogi przed pojazdem, zanim wejdą w kadr.
/// MapLibre sam prosi o kafel dopiero wtedy, gdy ma go narysować.
@MainActor
final class MapTilePrefetcher {
    /// Pół szerokości pasa przy pojeździe; w oddali dochodzi do 600 m.
    static let margin = 260.0
    private static let concurrency = 4
    private static let tilesPerSource = 40

    /// Osobna sesja nie korzysta z `PreparedTileURLProtocol`, więc nie pyta samej siebie.
    /// Dysk sprawia, że codzienna trasa nie pobiera tych samych kafli od nowa.
    nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(memoryCapacity: 2 * 1_024 * 1_024, diskCapacity: 96 * 1_024 * 1_024,
            directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
                .appendingPathComponent("NaviAstra/MapTilesAhead"))
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 25
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    /// Dane są już rozpakowane, więc opis pakowania i długości przestał być prawdziwy.
    nonisolated static func headers(of response: HTTPURLResponse) -> [String: String] {
        var result: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            guard let name = name as? String, let value = value as? String,
                  !["content-encoding", "content-length", "transfer-encoding"].contains(name.lowercased()) else { continue }
            result[name] = value
        }
        return result
    }

    private struct TileSet { let template: MapTileTemplate; let zooms: ClosedRange<Int> }
    private struct Description: Decodable {
        let tiles: [String]
        let minzoom: Int?
        let maxzoom: Int?
        let scheme: String?
    }
    private struct Job { let url: URL; let host: String }
    private struct Loaded: Hashable { let source: String; let tile: MapTileAddress }

    private let reserve = MapTileReserve.shared
    private var sets: [URL: TileSet] = [:]
    private var descriptions: [URL: Task<Void, Never>] = [:]
    private var descriptionRetry: [URL: Date] = [:]
    private var queue: [Job] = []
    private var active: [URL: Task<Void, Never>] = [:]
    private var pausedUntil: [String: Date] = [:]
    private var loaded: Set<Loaded> = []
    private var planKey = ""
    private let logger = Logger(subsystem: "NaviAstra", category: "MapTilesAhead")

    /// Kafel już wczytany przez mapę, także z jej magazynu na dysku.
    func didLoad(source: String, z: Int, x: Int, y: Int) {
        if loaded.count > 1_500 { loaded.removeAll() }
        loaded.insert(Loaded(source: source, tile: MapTileAddress(z: z, x: x, y: y)))
    }

    /// `path` zaczyna się przy pojeździe. Pusta droga kończy pobieranie.
    func update(on map: MLNMapView, path: [CLLocationCoordinate2D], enabled: Bool) {
        guard enabled, let first = path.first, let last = path.last, map.zoomLevel >= 13, let style = map.style else {
            stop(); return
        }
        // Około 100 m drogi; pomiędzy takimi krokami zestaw kafli się nie zmienia.
        func cell(_ point: CLLocationCoordinate2D) -> String {
            "\(Int(point.latitude * 1_000)):\(Int(point.longitude * 700))"
        }
        let sources = style.sources.compactMap { source -> (String, URL)? in
            guard let source = source as? MLNVectorTileSource, let url = source.configurationURL, url.scheme == "https",
                  MapTilerEnvironmentStyle.suppliesDetails(source.identifier) else { return nil }
            return (source.identifier, url)
        }
        for (_, url) in sources { describe(url) }
        let zoom = Int(map.zoomLevel.rounded(.down))
        let key = "\(cell(first))|\(cell(last))|\(zoom)|\(sources.filter { sets[$0.1] != nil }.count)"
        guard key != planKey else { pump(); return }
        planKey = key

        let observed = reserve.observedTemplates
        var plan: [[Job]] = []
        for (identifier, url) in sources {
            guard let set = sets[url], zoom >= set.zooms.lowerBound else { continue }
            let template = set.template.matchingRelease(in: observed)
            let tiles = MapTileAddress.corridor(along: path, margin: Self.margin,
                                                zoom: min(zoom, set.zooms.upperBound), limit: Self.tilesPerSource)
            plan.append(tiles.compactMap { tile in
                guard !loaded.contains(Loaded(source: identifier, tile: tile)), let url = template.url(tile),
                      let host = url.host, active[url] == nil, reserve.needs(url) else { return nil }
                return Job(url: url, host: host)
            })
        }
        // Najpierw najbliższe kafle wszystkich źródeł, żeby budynki i drogi wjeżdżały razem.
        queue = (0..<(plan.map(\.count).max() ?? 0)).flatMap { index in
            plan.compactMap { index < $0.count ? $0[index] : nil }
        }
        if !queue.isEmpty {
            logger.debug("Tiles ahead: queued=\(self.queue.count, privacy: .public), served=\(self.reserve.served, privacy: .public)")
        }
        pump()
    }

    func stop() {
        guard !queue.isEmpty || !active.isEmpty || !planKey.isEmpty else { return }
        queue = []; planKey = ""
        active.values.forEach { $0.cancel() }
        active = [:]
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        // W trybie małej ilości danych mapa pobiera tylko to, co widać.
        request.allowsConstrainedNetworkAccess = false
        if let agent = reserve.userAgent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        return request
    }

    private func describe(_ url: URL) {
        guard sets[url] == nil, descriptions[url] == nil, (descriptionRetry[url] ?? .distantPast) <= .now else { return }
        descriptions[url] = Task { [weak self] in
            guard let request = self?.request(url) else { return }
            let result = try? await Self.session.data(for: request)
            guard let self else { return }
            self.descriptions[url] = nil
            guard let (data, response) = result, (response as? HTTPURLResponse)?.statusCode == 200,
                  let description = try? JSONDecoder().decode(Description.self, from: data),
                  description.scheme != "tms", let template = description.tiles.first.flatMap(MapTileTemplate.init(template:)) else {
                self.descriptionRetry[url] = Date().addingTimeInterval(120)
                return
            }
            let lowest = max(0, description.minzoom ?? 0)
            self.sets[url] = TileSet(template: template, zooms: lowest...max(lowest, min(22, description.maxzoom ?? 14)))
        }
    }

    private func pump() {
        while active.count < Self.concurrency, !queue.isEmpty {
            let job = queue.removeFirst()
            guard (pausedUntil[job.host] ?? .distantPast) <= .now, active[job.url] == nil, reserve.needs(job.url) else { continue }
            active[job.url] = Task { [weak self] in
                await self?.load(job)
                guard !Task.isCancelled, let self else { return }
                self.active[job.url] = nil
                self.pump()
            }
        }
    }

    private func load(_ job: Job) async {
        do {
            let (data, response) = try await Self.session.data(for: request(job.url))
            guard !Task.isCancelled, let http = response as? HTTPURLResponse else { return }
            switch http.statusCode {
            case 200 where !data.isEmpty && data.count <= 4 * 1_024 * 1_024:
                reserve.store(data, headers: Self.headers(of: http), for: job.url)
            case 429, 503:
                pausedUntil[job.host] = HTTPRetryDelay.date(from: http, minimum: 60)
            case 401, 402, 403:
                pausedUntil[job.host] = Date().addingTimeInterval(900)
            default: break
            }
        } catch {
            guard !Task.isCancelled else { return }
            // Bez zasięgu nie ponawiamy każdego kafla po kolei. Plan wróci przy następnym odcinku.
            pausedUntil[job.host] = Date().addingTimeInterval(10)
            planKey = ""
        }
    }
}
