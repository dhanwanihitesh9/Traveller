import Foundation
import Observation

/// "★ My stations" and "📍 My places", plus recents and the home currency. Stored in UserDefaults.
@Observable
@MainActor
final class LibraryStore {
    static let shared = LibraryStore()

    private(set) var pinnedCityIDs: [String] = []
    private(set) var savedStations: [Station] = []
    private(set) var recentStations: [Station] = []
    var homeCurrency: String { didSet { defaults.set(homeCurrency, forKey: Keys.currency) } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    private enum Keys {
        static let cities = "pinnedCities", stations = "savedStations", recents = "recentStations", currency = "homeCurrency"
    }

    private init() {
        pinnedCityIDs = defaults.stringArray(forKey: Keys.cities) ?? []
        savedStations = Self.decode(defaults.data(forKey: Keys.stations))
        recentStations = Self.decode(defaults.data(forKey: Keys.recents))
        homeCurrency = defaults.string(forKey: Keys.currency) ?? Locale.current.currency?.identifier ?? "USD"
    }

    var pinnedCities: [City] { pinnedCityIDs.compactMap(Cities.byID) }
    func isPinned(_ city: City) -> Bool { pinnedCityIDs.contains(city.id) }
    func isSaved(_ station: Station) -> Bool { savedStations.contains { $0.id == station.id } }

    func togglePin(_ city: City) {
        if let i = pinnedCityIDs.firstIndex(of: city.id) { pinnedCityIDs.remove(at: i) } else { pinnedCityIDs.insert(city.id, at: 0) }
        defaults.set(pinnedCityIDs, forKey: Keys.cities)
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    func toggleSave(_ station: Station) {
        if let i = savedStations.firstIndex(where: { $0.id == station.id }) { savedStations.remove(at: i) } else { savedStations.insert(station, at: 0) }
        defaults.set(Self.encode(savedStations), forKey: Keys.stations)
        NotificationCenter.default.post(name: .libraryChanged, object: nil)
    }

    func noteRecent(_ station: Station) {
        recentStations.removeAll { $0.id == station.id }
        recentStations.insert(station, at: 0)
        recentStations = Array(recentStations.prefix(20))
        defaults.set(Self.encode(recentStations), forKey: Keys.recents)
    }

    private static func decode(_ data: Data?) -> [Station] {
        data.flatMap { try? JSONDecoder().decode([Station].self, from: $0) } ?? []
    }
    private static func encode(_ list: [Station]) -> Data? { try? JSONEncoder().encode(list) }
}

extension Notification.Name {
    static let libraryChanged = Notification.Name("TravellerLibraryChanged")
    static let weatherUpdated = Notification.Name("TravellerWeatherUpdated")
}
