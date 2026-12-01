import SwiftUI

/// Everything Traveller knows about a place, loaded on arrival.
struct PlaceContent {
    var summary: PlaceSummary?
    var gallery: [PlacePhoto] = []
    var forecast: CityForecast?
    var stations: [Station] = []
    var sights: [PlacePhoto] = []
    var food: PlaceSummary?
    var foodPhotos: [PlacePhoto] = []
    var species: [Species] = []
    var loading = true
}

/// The immersive "you've arrived" scene.
struct ArrivalView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioPlayer.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var city: City
    @State private var content = PlaceContent()
    @State private var photoIndex = 0
    @State private var scrollY: CGFloat = 0
    @State private var genre: String?
    @State private var viewer: ViewerRequest?
    @State private var direction: Edge = .trailing

    struct ViewerRequest: Identifiable { let id = UUID(); let photos: [PlacePhoto]; let index: Int }

    init(startCity: City) { _city = State(initialValue: startCity) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                SceneBackdrop(photos: content.gallery, fallback: content.summary?.image,
                              condition: content.forecast?.current.condition ?? model.weather[city.id]?.condition,
                              blur: min(max(scrollY - 40, 0) / 30, 18),
                              index: $photoIndex)
                WeatherParticles(condition: content.forecast?.current.condition ?? model.weather[city.id]?.condition)
                    .opacity(Double(max(0, 1 - scrollY / 400)))

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Color.clear.frame(height: geo.size.height * 0.38)
                        titleBlock
                            .id(city.id)
                            .transition(.asymmetric(insertion: .move(edge: direction).combined(with: .opacity),
                                                    removal: .opacity))
                        RadioDeck(city: city, stations: content.stations, isLoading: content.loading, genre: $genre)
                        WeatherCard(forecast: content.forecast)
                        PhotoCarousel(title: "Sights", symbol: "building.columns", photos: content.sights, isLoading: content.loading) { i in
                            viewer = .init(photos: content.sights, index: i)
                        }
                        PhotoCarousel(title: "Local food", symbol: "fork.knife",
                                      intro: content.food?.extract, photos: content.foodPhotos, isLoading: content.loading) { i in
                            viewer = .init(photos: content.foodPhotos, index: i)
                        }
                        NatureSection(species: content.species, isLoading: content.loading)
                        MoneyCard(city: city)
                        if let summary = content.summary {
                            InfoCard(title: "About \(city.name)", symbol: "book.closed") {
                                Text(summary.extract).font(.body).opacity(0.9)
                            }
                        }
                        credits
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                    scrollY = y
                }

                topBar
            }
        }
        .background(Theme.ink)
        .foregroundStyle(Theme.paper)
        .task(id: city.id) { await load() }
        .onChange(of: genre) { _, _ in Task<Void, Never> { await loadStations(autoplay: true) } }
        .fullScreenCover(item: $viewer) { req in PhotoViewer(photos: req.photos, index: req.index) }
        .gesture(
            DragGesture(minimumDistance: 40).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) * 2, scrollY < 80 else { return }
                move(v.translation.width < 0 ? 1 : -1)
            }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: city.id)
        .statusBarHidden(scrollY < 20)
    }

    // MARK: Pieces

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(city.subtitle).font(.subheadline.weight(.medium)).opacity(0.85)
            Text(city.name)
                .font(Theme.display(56, weight: .bold))
                .minimumScaleFactor(0.5).lineLimit(1)
                .shadow(color: .black.opacity(0.5), radius: 12)
            if let w = content.forecast?.current ?? model.weather[city.id] {
                HStack(spacing: 8) {
                    Image(systemName: w.condition.symbol).symbolRenderingMode(.multicolor)
                    Text("\(formatTemp(w.temperature)) \(w.condition.label)")
                    Text("·").opacity(0.6)
                    TimelineView(.everyMinute) { ctx in
                        Text("\(localTime(w.utcOffsetSeconds, at: ctx.date)) local")
                    }
                }
                .font(.headline)
            }
            if let trip = city.trip, trip != "Home" {
                Label(trip, systemImage: "airplane.departure")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.accent.opacity(0.2), in: .capsule)
                    .foregroundStyle(Theme.accent)
            }
            if let description = content.summary?.description {
                Text(description.capitalizedFirst).font(.callout).opacity(0.75)
            }
            if content.gallery.count > 1 {
                HStack(spacing: 5) {
                    ForEach(0..<min(content.gallery.count, 10), id: \.self) { i in
                        Capsule().fill(.white.opacity(i == photoIndex % content.gallery.count ? 0.9 : 0.3))
                            .frame(width: i == photoIndex % content.gallery.count ? 18 : 6, height: 4)
                    }
                }
                .animation(.snappy, value: photoIndex)
                .onTapGesture { viewer = .init(photos: content.gallery, index: photoIndex % content.gallery.count) }
            }
        }
    }

    private var topBar: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .floatingGlass(interactive: true)
                    .accessibilityLabel("Back to the globe")
                Spacer()
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .floatingGlass(interactive: true)
                    .accessibilityLabel("Previous city")
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .floatingGlass(interactive: true)
                    .accessibilityLabel("Next city")
                Button { library.togglePin(city) } label: {
                    Image(systemName: library.isPinned(city) ? "star.fill" : "star")
                        .frame(width: 44, height: 44)
                        .symbolEffect(.bounce, value: library.isPinned(city))
                }
                .glassEffect(library.isPinned(city) ? .regular.tint(Theme.accent).interactive() : .regular.interactive(), in: .capsule)
                .accessibilityLabel(library.isPinned(city) ? "Unpin \(city.name)" : "Pin \(city.name)")
            }
        }
        .font(.headline)
        .foregroundStyle(Theme.paper)
        .padding(.horizontal, 16)
    }

    private var credits: some View {
        Text("Live streams from the Radio Browser directory; what plays is up to each broadcaster. Weather data by Open-Meteo.com (CC BY 4.0). Photos and text from Wikipedia and Wikimedia Commons. Sightings from iNaturalist. Rates from open.er-api.com.")
            .font(.caption2).opacity(0.45)
            .padding(.top, 8)
    }

    // MARK: Loading

    private func move(_ step: Int) {
        let next = model.neighbour(of: city, step: step)
        direction = step > 0 ? .trailing : .leading
        withAnimation(.smooth(duration: 0.5)) {
            city = next
            content = PlaceContent()
            photoIndex = 0
        }
    }

    private func load() async {
        let city = self.city
        async let summary: PlaceSummary? = try? await PlaceService.shared.summary(city.articleTitle)
        async let gallery: [PlacePhoto]? = try? await PlaceService.shared.gallery(city.articleTitle)
        async let forecast: CityForecast? = try? await WeatherService.shared.forecast(for: city)
        async let sights: [PlacePhoto]? = try? await PlaceService.shared.sights(near: city)
        async let food: PlaceSummary? = try? await PlaceService.shared.summary(city.country.cuisineArticle)
        async let foodPhotos: [PlacePhoto]? = try? await PlaceService.shared.gallery(city.country.cuisineArticle, limit: 12)
        async let species: [Species]? = try? await PlaceService.shared.species(near: city)

        await loadStations(autoplay: player.station?.cityID != city.id)

        // Fill the scene first, then the cards, so arrival feels immediate.
        let s = await summary, g = await gallery, f = await forecast
        guard city == self.city else { return }
        withAnimation(.easeOut(duration: 0.6)) {
            content.summary = s
            content.gallery = g ?? []
            content.forecast = f
        }
        let si = await sights, fo = await food, fp = await foodPhotos, sp = await species
        guard city == self.city else { return }
        withAnimation(.easeOut(duration: 0.4)) {
            content.sights = si ?? []
            content.food = fo
            content.foodPhotos = fp ?? []
            content.species = sp ?? []
            content.loading = false
        }
    }

    private func loadStations(autoplay: Bool) async {
        let city = self.city
        let list = (try? await RadioBrowser.shared.stations(for: city, genre: genre ?? model.genre)) ?? []
        guard city == self.city else { return }
        withAnimation(.snappy) { content.stations = list }
        if autoplay, let first = list.first { player.play(first, queue: list) }
    }
}
