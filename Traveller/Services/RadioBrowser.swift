import Foundation
import CoreLocation

/// A live station from the Radio Browser directory (https://www.radio-browser.info).
struct Station: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let streamURL: String
    let favicon: String?
    let tags: String?
    let countryCode: String?
    let state: String?
    let language: String?
    let codec: String?
    let bitrate: Int?
    let votes: Int?
    let clickCount: Int?
    let geoLat: Double?
    let geoLong: Double?
    let homepage: String?
    /// The Traveller city this station was tuned from, if any.
    var cityID: String? = nil

    enum CodingKeys: String, CodingKey {
        case id = "stationuuid", name, streamURL = "url_resolved", favicon, tags
        case countryCode = "countrycode", state, language, codec, bitrate, votes
        case clickCount = "clickcount", geoLat = "geo_lat", geoLong = "geo_long", homepage
        case cityID = "traveller_city"
    }

    var displayName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var tagList: [String] {
        (tags ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).capitalized }.filter { !$0.isEmpty }
    }
    /// Station logos are often listed as plain http; App Transport Security only allows https for images.
    var faviconURL: URL? {
        guard let favicon, !favicon.isEmpty else { return nil }
        return URL(string: favicon.hasPrefix("http://") ? "https://" + favicon.dropFirst(7) : favicon)
    }
    var city: City? { cityID.flatMap(Cities.byID) }
    var detail: String {
        [tagList.prefix(2).joined(separator: " · "), bitrate.map { $0 > 0 ? "\($0) kbps" : "" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

actor RadioBrowser {
    static let shared = RadioBrowser()

    private var server: String?
    private let fallbacks = ["https://de1.api.radio-browser.info", "https://nl1.api.radio-browser.info", "https://at1.api.radio-browser.info"]
    private var cache: [String: [Station]] = [:]

    /// Resolves a mirror once, as the Radio Browser docs ask clients to.
    private func base() async -> String {
        if let server { return server }
        struct Server: Decodable { let name: String }
        if let list = try? await HTTP.get([Server].self, URL(string: "https://all.api.radio-browser.info/json/servers")!),
           let pick = list.randomElement() {
            server = "https://\(pick.name)"
        } else {
            server = fallbacks.randomElement()!
        }
        return server!
    }

    private func search(_ query: [String: String]) async throws -> [Station] {
        var q = query
        q["hidebroken"] = "true"
        q["order"] = q["order"] ?? "clickcount"
        q["reverse"] = "true"
        q["limit"] = q["limit"] ?? "60"
        let key = q.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        if let hit = cache[key] { return hit }
        do {
            let result = try await HTTP.get([Station].self, HTTP.url(await base() + "/json/stations/search", q))
            let clean = result.filter { !$0.streamURL.isEmpty }
            cache[key] = clean
            return clean
        } catch {
            server = nil // try a different mirror next time
            throw error
        }
    }

    /// Stations for a city: same country, ranked by distance to the city when the station has coordinates, then popularity.
    func stations(for city: City, genre: String? = nil) async throws -> [Station] {
        var q = ["countrycode": city.countryCode, "limit": "200"]
        if let genre { q["tag"] = genre.lowercased() }
        var list = try await search(q)
        if list.isEmpty, genre != nil { list = try await search(["countrycode": city.countryCode, "limit": "200"]) }
        let here = city.location
        func score(_ s: Station) -> Double {
            let popularity = log(Double(max(s.clickCount ?? 0, 1)) + 1)
            guard let lat = s.geoLat, let lon = s.geoLong, lat != 0 || lon != 0 else { return popularity }
            let km = here.distance(from: CLLocation(latitude: lat, longitude: lon)) / 1000
            let localBoost = km < 60 ? 6.0 : km < 250 ? 2.0 : 0
            return popularity + localBoost
        }
        return list.sorted { score($0) > score($1) }
            .prefix(40)
            .map { var s = $0; s.cityID = city.id; return s }
    }

    func stations(genre: String) async throws -> [Station] {
        try await search(["tag": genre.lowercased(), "limit": "50"])
    }

    func search(text: String) async throws -> [Station] {
        async let byName = search(["name": text, "limit": "40"])
        async let byCountry = search(["country": text, "limit": "20"])
        async let byTag = search(["tag": text.lowercased(), "limit": "20"])
        let names = (try? await byName) ?? []
        let countries = (try? await byCountry) ?? []
        let tags = (try? await byTag) ?? []
        var seen = Set<String>()
        return (names + countries + tags).filter { seen.insert($0.id).inserted }
    }

    /// Counts a click, which the directory uses for popularity. Fire and forget.
    func registerClick(_ station: Station) async {
        _ = try? await HTTP.session.data(from: URL(string: await base() + "/json/url/\(station.id)")!)
    }
}
