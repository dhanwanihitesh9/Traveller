import Foundation
import Observation

enum CityFilter: String, CaseIterable, Identifiable {
    case all = "All cities"
    case raining = "Raining now"
    case midnight = "Around midnight"
    case afterDark = "After dark"
    case beenHere = "Been here"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .all: "globe.europe.africa.fill"
        case .raining: "cloud.rain.fill"
        case .midnight: "moon.zzz.fill"
        case .afterDark: "moon.stars.fill"
        case .beenHere: "airplane"
        }
    }
}

/// Globe-level state shared by the iPhone UI and CarPlay.
@Observable
@MainActor
final class AppModel {
    static let shared = AppModel()

    private(set) var weather: [String: CurrentWeather] = [:]
    private(set) var isLoadingWeather = false
    private(set) var weatherUpdated: Date?
    var filter: CityFilter = .all
    var genre: String? = nil
    /// The place the traveller has "arrived" in.
    var arrival: City?

    private init() {}

    var visibleCities: [City] { cities(matching: filter) }

    func cities(matching filter: CityFilter) -> [City] {
        switch filter {
        case .all: Cities.all
        case .raining: Cities.all.filter { weather[$0.id]?.condition.isWet == true }
        case .midnight: Cities.all.filter { weather[$0.id]?.isAroundMidnight == true }
        case .afterDark: Cities.all.filter { weather[$0.id].map { !$0.isDay } == true }
        case .beenHere: Cities.all.filter { $0.trip != nil }
        }
    }

    func refreshWeather(force: Bool = false) async {
        if !force, let weatherUpdated, Date().timeIntervalSince(weatherUpdated) < 600 { return }
        guard !isLoadingWeather else { return }
        isLoadingWeather = true
        defer { isLoadingWeather = false }
        if let result = try? await WeatherService.shared.current(for: Cities.all) {
            weather = result
            weatherUpdated = .now
            NotificationCenter.default.post(name: .weatherUpdated, object: nil)
        }
    }

    func surpriseMe() -> City {
        let pool = visibleCities.isEmpty ? Cities.all : visibleCities
        return pool.filter { $0.id != arrival?.id }.randomElement() ?? Cities.all[0]
    }

    func neighbour(of city: City, step: Int) -> City {
        let list = visibleCities.contains(city) ? visibleCities : Cities.all
        let i = list.firstIndex(of: city) ?? 0
        return list[(i + step + list.count) % list.count]
    }

    /// Arrive somewhere: opens the scene. The scene starts the local radio on arrival,
    /// unless something from this city is already playing.
    func arrive(at city: City) {
        arrival = city
    }

    // MARK: Flights (shared by CarPlay and Siri)

    /// Where the traveller is now: what's playing, else where the phone last arrived, else home.
    var currentCity: City {
        AudioPlayer.shared.city ?? arrival ?? Cities.all[0]
    }

    /// The next city west, so a long drive follows the sun around the world.
    func nextStopWest(from city: City) -> City {
        func westward(_ other: City) -> Double {
            var d = city.longitude - other.longitude
            while d <= 0 { d += 360 }
            return d
        }
        let score: (City) -> Double = { westward($0) + 0.35 * abs($0.latitude - city.latitude) }
        return Cities.all
            .filter { $0.id != city.id && westward($0) >= 2 }
            .min { score($0) < score($1) } ?? Cities.all[0]
    }

    /// Plays a city's first live station. Returns false when it has none.
    @discardableResult
    func tuneIn(to city: City) async -> Bool {
        let stations = (try? await RadioBrowser.shared.stations(for: city, genre: genre)) ?? []
        guard let first = stations.first else { return false }
        AudioPlayer.shared.play(first, queue: stations)
        return true
    }
}
