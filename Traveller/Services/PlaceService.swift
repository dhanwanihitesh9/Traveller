import Foundation

/// A photo with a caption, used for sights, food and the arrival gallery.
struct PlacePhoto: Identifiable, Hashable {
    let id: String
    let url: URL
    let title: String
    let caption: String?
}

struct PlaceSummary: Hashable {
    let title: String
    let description: String?
    let extract: String
    let image: URL?
}

struct Species: Identifiable, Hashable {
    enum Kingdom { case flora, fauna }
    let id: Int
    let commonName: String
    let scientificName: String
    let photo: URL?
    let group: String
    let sightings: Int
    var kingdom: Kingdom { ["Plantae", "Fungi"].contains(group) ? .flora : .fauna }
    var symbol: String {
        switch group {
        case "Plantae": "leaf.fill"
        case "Fungi": "allergens"
        case "Aves": "bird.fill"
        case "Insecta", "Arachnida": "ladybug.fill"
        case "Mammalia": "pawprint.fill"
        case "Reptilia", "Amphibia": "lizard.fill"
        case "Actinopterygii", "Mollusca": "fish.fill"
        default: "sparkles"
        }
    }
}

/// Free, keyless sources: Wikipedia (sights, photos, cuisine), iNaturalist (flora & fauna),
/// open.er-api.com (exchange rates).
actor PlaceService {
    static let shared = PlaceService()

    private var summaries: [String: PlaceSummary] = [:]
    private var galleries: [String: [PlacePhoto]] = [:]
    private var rates: [String: (Date, [String: Double])] = [:]

    private func path(_ title: String) -> String {
        title.replacingOccurrences(of: " ", with: "_")
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?"))) ?? title
    }

    // MARK: Wikipedia

    func summary(_ title: String) async throws -> PlaceSummary {
        if let hit = summaries[title] { return hit }
        struct DTO: Decodable {
            struct Img: Decodable { let source: String }
            let title: String
            let description: String?
            let extract: String
            let originalimage: Img?
            let thumbnail: Img?
        }
        let dto = try await HTTP.get(DTO.self, URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(path(title))")!)
        let s = PlaceSummary(title: dto.title, description: dto.description, extract: dto.extract,
                             image: (dto.originalimage ?? dto.thumbnail).flatMap { URL(string: $0.source) })
        summaries[title] = s
        return s
    }

    /// Photos used in an article, skipping maps, flags, logos and diagrams.
    func gallery(_ title: String, limit: Int = 14) async throws -> [PlacePhoto] {
        if let hit = galleries[title] { return hit }
        struct DTO: Decodable {
            struct Item: Decodable {
                struct Src: Decodable { let src: String; let scale: String? }
                struct Caption: Decodable { let text: String? }
                let title: String
                let type: String
                let srcset: [Src]?
                let caption: Caption?
            }
            let items: [Item]
        }
        let dto = try await HTTP.get(DTO.self, URL(string: "https://en.wikipedia.org/api/rest_v1/page/media-list/\(path(title))")!)
        let skip = ["map", "flag", "logo", "coat_of_arms", "coat of arms", "seal", "locator", "diagram", "chart", "icon", "emblem", "location"]
        let photos: [PlacePhoto] = dto.items.compactMap { item in
            let lower = item.title.lowercased()
            guard item.type == "image",
                  lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg") || lower.hasSuffix(".png") || lower.hasSuffix(".webp"),
                  !skip.contains(where: lower.contains),
                  let src = item.srcset?.last?.src ?? item.srcset?.first?.src,
                  let url = URL(string: src.hasPrefix("//") ? "https:" + src : src)
            else { return nil }
            let name = item.title
                .replacingOccurrences(of: "File:", with: "")
                .replacingOccurrences(of: "_", with: " ")
                .components(separatedBy: ".").dropLast().joined(separator: ".")
            return PlacePhoto(id: item.title, url: url, title: name, caption: item.caption?.text?.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let result = Array(photos.prefix(limit))
        galleries[title] = result
        return result
    }

    /// Landmarks near the city centre with photos (Wikipedia geosearch).
    func sights(near city: City) async throws -> [PlacePhoto] {
        struct DTO: Decodable {
            struct Query: Decodable { let pages: [Page] }
            struct Page: Decodable {
                struct Thumb: Decodable { let source: String }
                let pageid: Int
                let title: String
                let description: String?
                let thumbnail: Thumb?
                let index: Int?
            }
            let query: Query?
        }
        let url = HTTP.url("https://en.wikipedia.org/w/api.php", [
            "action": "query", "format": "json", "formatversion": "2",
            "generator": "geosearch",
            "ggscoord": "\(city.latitude)|\(city.longitude)",
            "ggsradius": "10000", "ggslimit": "40",
            "prop": "pageimages|description",
            "piprop": "thumbnail", "pithumbsize": "900",
        ])
        let dto = try await HTTP.get(DTO.self, url)
        let boring = ["station", "school", "district", "constituency", "ward", "hospital", "street", "road", "company", "university", "college", "embassy"]
        return (dto.query?.pages ?? [])
            .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
            .filter { p in
                let text = (p.title + " " + (p.description ?? "")).lowercased()
                return p.thumbnail != nil && p.title != city.articleTitle && !boring.contains(where: text.contains)
            }
            .prefix(16)
            .compactMap { p in
                guard let thumb = p.thumbnail, let url = URL(string: thumb.source) else { return nil }
                return PlacePhoto(id: "\(p.pageid)", url: url, title: p.title, caption: p.description?.capitalizedFirst)
            }
    }

    // MARK: iNaturalist

    func species(near city: City) async throws -> [Species] {
        struct DTO: Decodable {
            struct Result: Decodable {
                struct Taxon: Decodable {
                    struct Photo: Decodable { let medium_url: String? }
                    let id: Int
                    let name: String
                    let preferred_common_name: String?
                    let iconic_taxon_name: String?
                    let default_photo: Photo?
                }
                let count: Int
                let taxon: Taxon
            }
            let results: [Result]
        }
        let url = HTTP.url("https://api.inaturalist.org/v1/observations/species_counts", [
            "lat": String(city.latitude), "lng": String(city.longitude), "radius": "30",
            "quality_grade": "research", "per_page": "40", "locale": "en",
        ])
        let dto = try await HTTP.get(DTO.self, url)
        return dto.results.map { r in
            Species(id: r.taxon.id,
                    commonName: (r.taxon.preferred_common_name ?? r.taxon.name).capitalizedFirst,
                    scientificName: r.taxon.name,
                    photo: r.taxon.default_photo?.medium_url.flatMap(URL.init(string:)),
                    group: r.taxon.iconic_taxon_name ?? "Other",
                    sightings: r.count)
        }
    }

    // MARK: Currency

    /// How much 1 unit of `home` is worth in `local`.
    func rate(from home: String, to local: String) async throws -> Double? {
        if home == local { return 1 }
        if let (when, table) = rates[home], Date().timeIntervalSince(when) < 3600 { return table[local] }
        struct DTO: Decodable { let rates: [String: Double] }
        let dto = try await HTTP.get(DTO.self, URL(string: "https://open.er-api.com/v6/latest/\(home)")!)
        rates[home] = (Date(), dto.rates)
        return dto.rates[local]
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
