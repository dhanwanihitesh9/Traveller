import SwiftUI
import WidgetKit

/// The globe widget, for the iPhone Home Screen and the CarPlay dashboard (iOS 26):
/// the globe turned to the city you're listening to, with its name and local time.
@main
struct TravellerWidgets: WidgetBundle {
    var body: some Widget { GlobeWidget() }
}

struct GlobeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TravellerGlobe", provider: GlobeProvider()) { entry in
            GlobeWidgetView(entry: entry)
        }
        .configurationDisplayName("Traveller Globe")
        .description("Where in the world you're listening.")
        .supportedFamilies([.systemSmall])
    }
}

struct GlobeEntry: TimelineEntry {
    let date: Date
    let city: City?
    let station: String?
    let utcOffset: Int?
}

struct GlobeProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlobeEntry {
        GlobeEntry(date: .now, city: Cities.all.first { $0.name == "Lisbon" } ?? Cities.all.first, station: nil, utcOffset: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (GlobeEntry) -> Void) {
        completion(current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlobeEntry>) -> Void) {
        // The app reloads the widget whenever it lands somewhere new. Refresh every 15
        // minutes as well, so the local time stays close.
        let now = current()
        let entries = (0..<4).map { i in
            GlobeEntry(date: now.date.addingTimeInterval(Double(i) * 900), city: now.city, station: now.station, utcOffset: now.utcOffset)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func current() -> GlobeEntry {
        GlobeEntry(date: .now, city: SharedState.city, station: SharedState.station, utcOffset: SharedState.utcOffset)
    }
}

struct GlobeWidgetView: View {
    let entry: GlobeEntry
    private let ink = Color(red: 0.055, green: 0.055, blue: 0.051)
    private let brass = Color(red: 0.961, green: 0.749, blue: 0.420)

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack(alignment: .bottomLeading) {
                Image(uiImage: globe(side: side * 1.15))
                    .resizable()
                    .scaledToFit()
                    .frame(width: side * 1.15, height: side * 1.15)
                    .position(x: geo.size.width * 0.62, y: geo.size.height * 0.38)

                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.city == nil ? "TRAVELLER" : "LISTENING IN")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(brass)
                    Text(entry.city?.name ?? "Spin the globe")
                        .font(.system(size: 19, weight: .semibold, design: .serif))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if entry.city != nil, let clock = localClock() {
                        Text(clock)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
        }
        .containerBackground(ink, for: .widget)
    }

    private func globe(side: CGFloat) -> UIImage {
        if let city = entry.city {
            return GlobeRenderer.cityGlobe(city, size: CGSize(width: side, height: side), scale: 2)
        }
        return GlobeRenderer.regionGlobe(.middleEast, size: CGSize(width: side, height: side), scale: 2)
    }

    /// The city's local time, from the UTC offset the app last saw for it.
    private func localClock() -> String? {
        guard let offset = entry.utcOffset, let zone = TimeZone(secondsFromGMT: offset) else { return nil }
        let f = DateFormatter()
        f.timeZone = zone
        f.dateFormat = "h:mm a"
        return f.string(from: entry.date)
    }
}
