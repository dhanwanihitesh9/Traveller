import AppIntents

// Siri and Shortcuts: "Hey Siri, fly to Tokyo with Traveller", hands-free in the car.
// App Intents need no Siri entitlement, and AudioPlaybackIntent lets the radio start
// without opening the app.

struct CityEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "City" }
    static var defaultQuery: CityQuery { CityQuery() }

    let id: String
    let name: String
    let country: String

    init(_ city: City) {
        id = city.id
        name = city.name
        country = city.country.name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(country)")
    }
}

struct CityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [CityEntity] {
        identifiers.compactMap(Cities.byID).map(CityEntity.init)
    }

    func entities(matching string: String) async throws -> [CityEntity] {
        let q = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return Cities.all
            .filter { $0.name.localizedCaseInsensitiveContains(q) || $0.country.name.localizedCaseInsensitiveContains(q) }
            .map(CityEntity.init)
    }

    func suggestedEntities() async throws -> [CityEntity] {
        Cities.all.map(CityEntity.init)
    }
}

enum TravellerIntentError: Error, CustomLocalizedStringResourceConvertible {
    case quiet(String)
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .quiet(let name): "\(name) is quiet right now. Try another city."
        }
    }
}

struct FlyToCityIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Fly to a city" }
    static var description: IntentDescription { IntentDescription("Tune in to live local radio from a city on the Traveller globe.") }

    @Parameter(title: "City") var city: CityEntity

    init() {}
    init(city: CityEntity) { self.city = city }

    static var parameterSummary: some ParameterSummary { Summary("Fly to \(\.$city)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let target = Cities.byID(city.id) else { throw TravellerIntentError.quiet(city.name) }
        guard await AppModel.shared.tuneIn(to: target) else { throw TravellerIntentError.quiet(target.name) }
        return .result()
    }
}

struct SurpriseFlightIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Surprise flight" }
    static var description: IntentDescription { IntentDescription("Land in a random city and tune in to its local radio.") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let target = AppModel.shared.surpriseMe()
        guard await AppModel.shared.tuneIn(to: target) else { throw TravellerIntentError.quiet(target.name) }
        return .result()
    }
}

struct FlyOnIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "Fly on" }
    static var description: IntentDescription { IntentDescription("Fly to the next city west, following the sun.") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = AppModel.shared
        let target = model.nextStopWest(from: model.currentCity)
        guard await model.tuneIn(to: target) else { throw TravellerIntentError.quiet(target.name) }
        return .result()
    }
}

struct TravellerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FlyToCityIntent(), phrases: [
            "Fly to \(\.$city) with \(.applicationName)",
            "Play \(\.$city) on \(.applicationName)",
            "Tune \(.applicationName) to \(\.$city)",
            "Take me to \(\.$city) with \(.applicationName)",
        ], shortTitle: "Fly to a city", systemImageName: "airplane")
        AppShortcut(intent: SurpriseFlightIntent(), phrases: [
            "Surprise me with \(.applicationName)",
            "Take a surprise flight with \(.applicationName)",
            "Play \(.applicationName)",
        ], shortTitle: "Surprise flight", systemImageName: "dice")
        AppShortcut(intent: FlyOnIntent(), phrases: [
            "Fly on with \(.applicationName)",
            "Next city on \(.applicationName)",
        ], shortTitle: "Fly on", systemImageName: "airplane.departure")
    }
}
