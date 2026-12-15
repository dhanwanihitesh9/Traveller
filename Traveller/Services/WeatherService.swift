import Foundation

/// Weather data by Open-Meteo.com (CC BY 4.0).
struct CurrentWeather: Codable, Hashable {
    let temperature: Double
    let feelsLike: Double
    let humidity: Double
    let isDay: Bool
    let precipitation: Double
    let code: Int
    let wind: Double
    let utcOffsetSeconds: Int

    var condition: WeatherCondition { WeatherCondition(code: code, isDay: isDay) }
    var timeZone: TimeZone { TimeZone(secondsFromGMT: utcOffsetSeconds) ?? .current }

    /// Current local hour in the city (0–23).
    func localHour(at date: Date = .now) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.component(.hour, from: date)
    }
    var isAroundMidnight: Bool { let h = localHour(); return h >= 23 || h <= 1 }
}

struct DailyForecast: Identifiable, Hashable {
    let id: String
    let date: Date
    let code: Int
    let high: Double
    let low: Double
    let sunrise: String
    let sunset: String
    let uvIndex: Double
    var condition: WeatherCondition { WeatherCondition(code: code, isDay: true) }
}

struct HourlyForecast: Identifiable, Hashable {
    let id: String
    let date: Date
    let temperature: Double
    let code: Int
    let isDay: Bool
    var condition: WeatherCondition { WeatherCondition(code: code, isDay: isDay) }
}

struct CityForecast {
    let current: CurrentWeather
    let hourly: [HourlyForecast]
    let daily: [DailyForecast]
}

/// WMO weather codes mapped to words, symbols and an atmosphere for the immersive scene.
struct WeatherCondition: Hashable {
    enum Atmosphere { case clear, partlyCloudy, cloudy, fog, drizzle, rain, snow, storm }
    let code: Int
    let isDay: Bool

    var atmosphere: Atmosphere {
        switch code {
        case 0: .clear
        case 1, 2: .partlyCloudy
        case 3: .cloudy
        case 45, 48: .fog
        case 51...57: .drizzle
        case 61...67, 80...82: .rain
        case 71...77, 85, 86: .snow
        case 95...99: .storm
        default: .cloudy
        }
    }

    var isWet: Bool { [.drizzle, .rain, .snow, .storm].contains(atmosphere) }

    var label: String {
        switch code {
        case 0: isDay ? "Clear skies" : "Clear night"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Fog"
        case 51, 53, 55: "Drizzle"
        case 56, 57: "Freezing drizzle"
        case 61: "Light rain"
        case 63: "Rain"
        case 65: "Heavy rain"
        case 66, 67: "Freezing rain"
        case 71: "Light snow"
        case 73: "Snow"
        case 75: "Heavy snow"
        case 77: "Snow grains"
        case 80, 81, 82: "Rain showers"
        case 85, 86: "Snow showers"
        case 95: "Thunderstorm"
        case 96, 99: "Thunderstorm with hail"
        default: "—"
        }
    }

    var symbol: String {
        switch atmosphere {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }
}

actor WeatherService {
    static let shared = WeatherService()
    private let base = "https://api.open-meteo.com/v1/forecast"
    private let currentFields = "temperature_2m,apparent_temperature,relative_humidity_2m,is_day,precipitation,weather_code,wind_speed_10m"

    private struct CurrentDTO: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double?
        let relative_humidity_2m: Double?
        let is_day: Int
        let precipitation: Double?
        let weather_code: Int
        let wind_speed_10m: Double?
    }
    private struct ResponseDTO: Decodable {
        let utc_offset_seconds: Int
        let current: CurrentDTO
        let hourly: HourlyDTO?
        let daily: DailyDTO?
    }
    private struct HourlyDTO: Decodable {
        let time: [String]
        let temperature_2m: [Double]
        let weather_code: [Int]
        let is_day: [Int]
    }
    private struct DailyDTO: Decodable {
        let time: [String]
        let weather_code: [Int]
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
        let sunrise: [String]
        let sunset: [String]
        let uv_index_max: [Double?]
    }

    private func map(_ r: ResponseDTO) -> CurrentWeather {
        CurrentWeather(
            temperature: r.current.temperature_2m,
            feelsLike: r.current.apparent_temperature ?? r.current.temperature_2m,
            humidity: r.current.relative_humidity_2m ?? 0,
            isDay: r.current.is_day == 1,
            precipitation: r.current.precipitation ?? 0,
            code: r.current.weather_code,
            wind: r.current.wind_speed_10m ?? 0,
            utcOffsetSeconds: r.utc_offset_seconds)
    }

    /// One request for every city on the globe ("Checking the weather in every city…").
    func current(for cities: [City]) async throws -> [String: CurrentWeather] {
        var result: [String: CurrentWeather] = [:]
        for chunk in stride(from: 0, to: cities.count, by: 50).map({ Array(cities[$0..<min($0 + 50, cities.count)]) }) {
            let url = HTTP.url(base, [
                "latitude": chunk.map { String(format: "%.4f", $0.latitude) }.joined(separator: ","),
                "longitude": chunk.map { String(format: "%.4f", $0.longitude) }.joined(separator: ","),
                "current": currentFields,
                "timezone": "auto",
            ])
            let (data, _) = try await HTTP.session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
            let list: [ResponseDTO]
            if chunk.count == 1 {
                list = [try JSONDecoder().decode(ResponseDTO.self, from: data)]
            } else {
                list = try JSONDecoder().decode([ResponseDTO].self, from: data)
            }
            for (city, r) in zip(chunk, list) { result[city.id] = map(r) }
        }
        return result
    }

    func forecast(for city: City) async throws -> CityForecast {
        let url = HTTP.url(base, [
            "latitude": String(city.latitude),
            "longitude": String(city.longitude),
            "current": currentFields,
            "hourly": "temperature_2m,weather_code,is_day",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max",
            "forecast_days": "7",
            "forecast_hours": "24",
            "timezone": "auto",
        ])
        let (data, _) = try await HTTP.session.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        let r = try JSONDecoder().decode(ResponseDTO.self, from: data)
        let current = map(r)

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = current.timeZone
        fmt.dateFormat = "yyyy-MM-dd'T'HH:mm"
        let dayFmt = DateFormatter()
        dayFmt.locale = fmt.locale
        dayFmt.timeZone = current.timeZone
        dayFmt.dateFormat = "yyyy-MM-dd"

        let hourly: [HourlyForecast] = r.hourly.map { h in
            h.time.indices.compactMap { i in
                guard let d = fmt.date(from: h.time[i]) else { return nil }
                return HourlyForecast(id: h.time[i], date: d, temperature: h.temperature_2m[i], code: h.weather_code[i], isDay: h.is_day[i] == 1)
            }
        } ?? []
        let daily: [DailyForecast] = r.daily.map { d in
            d.time.indices.compactMap { i in
                guard let date = dayFmt.date(from: d.time[i]) else { return nil }
                return DailyForecast(id: d.time[i], date: date, code: d.weather_code[i],
                                     high: d.temperature_2m_max[i], low: d.temperature_2m_min[i],
                                     sunrise: String(d.sunrise[i].suffix(5)), sunset: String(d.sunset[i].suffix(5)),
                                     uvIndex: d.uv_index_max[i] ?? 0)
            }
        } ?? []
        return CityForecast(current: current, hourly: hourly, daily: daily)
    }
}
