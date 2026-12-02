import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// What the app shares with the globe widget, through the app group.
enum SharedState {
    static let appGroup = "group.com.hiteshdhanwani.travellerapp"
    private static let cityKey = "listeningCityID", stationKey = "listeningStation", dateKey = "listeningSince", offsetKey = "listeningUTCOffset"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// Called by the app when playback moves to a new city.
    static func listening(in city: City, station: String, utcOffset: Int?) {
        guard let d = defaults else { return }
        d.set(city.id, forKey: cityKey)
        d.set(station, forKey: stationKey)
        d.set(Date(), forKey: dateKey)
        if let utcOffset { d.set(utcOffset, forKey: offsetKey) } else { d.removeObject(forKey: offsetKey) }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static var city: City? { defaults?.string(forKey: cityKey).flatMap(Cities.byID) }
    static var station: String? { defaults?.string(forKey: stationKey) }
    static var utcOffset: Int? { defaults?.object(forKey: offsetKey) as? Int }
    static var since: Date? { defaults?.object(forKey: dateKey) as? Date }
}
