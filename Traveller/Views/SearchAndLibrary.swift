import SwiftUI

/// "Not on the globe? Search more than 50,000 stations by name, country or genre."
struct SearchView: View {
    let onCity: (City) -> Void
    @Environment(AudioPlayer.self) private var player
    @State private var query = ""
    @State private var results: [Station] = []
    @State private var searching = false

    private var cityMatches: [City] {
        guard query.count >= 2 else { return [] }
        return Cities.all.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.country.name.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !cityMatches.isEmpty {
                    Section("Cities on the globe") {
                        ForEach(cityMatches) { city in
                            Button { onCity(city) } label: {
                                LabeledContent { Image(systemName: "arrow.up.right") } label: {
                                    Text(city.name)
                                    Text(city.subtitle)
                                }
                            }
                        }
                    }
                }
                Section(results.isEmpty ? "" : "Stations") {
                    ForEach(results) { station in StationRow(station: station, queue: results) }
                }
                .listRowBackground(Color.clear)
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if searching { ProgressView() }
                else if query.isEmpty {
                    ContentUnavailableView("Search any station or country",
                                           systemImage: "dot.radiowaves.left.and.right",
                                           description: Text("More than 50,000 live stations by name, country or genre."))
                } else if results.isEmpty && cityMatches.isEmpty && query.count >= 2 {
                    ContentUnavailableView.search(text: query)
                }
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Station, country or genre")
            .task(id: query) {
                guard query.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(350))   // debounce
                guard !Task.isCancelled else { return }
                searching = true
                results = (try? await RadioBrowser.shared.search(text: query)) ?? []
                searching = false
            }
        }
    }
}

struct StationRow: View {
    let station: Station
    let queue: [Station]
    @Environment(AudioPlayer.self) private var player
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let active = player.station?.id == station.id
        HStack(spacing: 12) {
            RemoteImage(url: station.faviconURL, maxPixel: 120)
                .frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(station.displayName).font(.body.weight(.semibold)).lineLimit(1)
                Text([station.countryCode.map { City("", $0, 0, 0).flag } ?? "", station.detail].joined(separator: " "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if active { EqualizerBars(isPlaying: player.state == .playing) }
            Button { library.toggleSave(station) } label: {
                Image(systemName: library.isSaved(station) ? "star.fill" : "star")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.accent)
            .accessibilityLabel(library.isSaved(station) ? "Remove from my stations" : "Save to my stations")
        }
        .contentShape(.rect)
        .onTapGesture { player.play(station, queue: queue) }
        .accessibilityAddTraits(.isButton)
    }
}

/// "Near me · ★ My stations · 📍 My places"
struct LibraryView: View {
    let onCity: (City) -> Void
    @Environment(LibraryStore.self) private var library
    @State private var locating = false
    @State private var locationFailed = false

    var body: some View {
        @Bindable var library = library
        NavigationStack {
            List {
                Section {
                    Button {
                        locating = true
                        Task {
                            if let city = await LocationService.shared.nearestCity() { onCity(city) } else { locationFailed = true }
                            locating = false
                        }
                    } label: {
                        Label(locating ? "Finding you…" : "Near me", systemImage: "location.fill")
                    }
                    if locationFailed {
                        Text("Location isn't available. You can allow it in Settings.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("📍 My places") {
                    if library.pinnedCities.isEmpty {
                        Text("Pin places with ☆ to come back to them.").foregroundStyle(.secondary)
                    }
                    ForEach(library.pinnedCities) { city in
                        Button { onCity(city) } label: {
                            LabeledContent { Image(systemName: "arrow.up.right") } label: {
                                Text(city.name); Text(city.subtitle)
                            }
                        }
                    }
                }
                Section("★ My stations") {
                    if library.savedStations.isEmpty {
                        Text("Save stations with ☆ while they play.").foregroundStyle(.secondary)
                    }
                    ForEach(library.savedStations) { StationRow(station: $0, queue: library.savedStations) }
                }
                if !library.recentStations.isEmpty {
                    Section("Recently played") {
                        ForEach(library.recentStations) { StationRow(station: $0, queue: library.recentStations) }
                    }
                }
                Section {
                    Toggle(isOn: $library.announceArrivals) {
                        Label("Arrival announcements", systemImage: "airplane.arrival")
                    }
                } header: {
                    Text("In the car")
                } footer: {
                    Text("In CarPlay, a chime and a short welcome with the local time and weather play when you fly to a new city.")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("My Traveller")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
