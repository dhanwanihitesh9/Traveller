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
}
