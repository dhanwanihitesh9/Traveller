import CarPlay
import UIKit

/// CarPlay audio app. Apple's templates only, so the globe and photos arrive as images.
///
///   Tabs (4, the audio-app maximum): Fly · Favourites · Genres · Passport
///   Fly → region → city page → Now Playing is 4 templates deep (limit 5).
///
/// Every tune-in to a new city is a "flight": Now Playing shows a drawn globe with the route
/// from the last city, and a chime plus short spoken welcome play over the lowered radio.
/// Requires the com.apple.developer.carplay-audio entitlement.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private var interfaceController: CPInterfaceController?
    private let flyTab = CPListTemplate(title: "Fly", sections: [])
    private let favouritesTab = CPListTemplate(title: "Favourites", sections: [])
    private let genresTab = CPListTemplate(title: "Genres", sections: [])
    private let passportTab = CPListTemplate(title: "Passport", sections: [])
    private var observers: [NSObjectProtocol] = []

    /// The Now Playing artwork for the city we last landed in.
    private var boardingPass: (cityID: String, origin: City?, image: UIImage)?

    private var scale: CGFloat {
        let s = interfaceController?.carTraitCollection.displayScale ?? 0
        return s > 0 ? s : 2
    }

    // MARK: Scene lifecycle

    nonisolated func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                              didConnect interfaceController: CPInterfaceController) {
        MainActor.assumeIsolated { connect(interfaceController) }
    }

    nonisolated func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                              didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        MainActor.assumeIsolated { disconnect() }
    }

    private func connect(_ ic: CPInterfaceController) {
        interfaceController = ic

        flyTab.tabTitle = "Fly"
        flyTab.tabImage = UIImage(systemName: "airplane")
        favouritesTab.tabTitle = "Favourites"
        favouritesTab.tabImage = UIImage(systemName: "heart.fill")
        favouritesTab.emptyViewTitleVariants = ["No favourites yet"]
        favouritesTab.emptyViewSubtitleVariants = ["Tap the heart or star while something plays."]
        genresTab.tabTitle = "Genres"
        genresTab.tabImage = UIImage(systemName: "music.note.list")
        passportTab.tabTitle = "Passport"
        passportTab.tabImage = UIImage(systemName: "globe.europe.africa.fill")
        passportTab.emptyViewTitleVariants = ["No stamps yet"]
        passportTab.emptyViewSubtitleVariants = ["Every city you tune in to gets a stamp."]

        rebuildFly()
        rebuildFavourites()
        rebuildGenres()
        rebuildPassport()

        let tabs = CPTabBarTemplate(templates: [flyTab, favouritesTab, genresTab, passportTab])
        ic.setRootTemplate(tabs, animated: false, completion: nil)

        configureNowPlaying()

        let player = AudioPlayer.shared
        player.onCityChange = { [weak self] from, to in self?.landed(in: to, from: from) }
        player.nowPlayingArtwork = { [weak self] station in
            guard let pass = self?.boardingPass, pass.cityID == station.cityID else { return nil }
            return pass.image
        }
        if let city = player.city { landed(in: city, from: nil, announce: false) }

        observers = [
            NotificationCenter.default.addObserver(forName: .weatherUpdated, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.weatherChanged() }
            },
            NotificationCenter.default.addObserver(forName: .libraryChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.rebuildFavourites()
                    self?.rebuildPassport()
                    self?.refreshNowPlayingButtons()
                }
            },
        ]
        Task { await AppModel.shared.refreshWeather() }
    }

    private func disconnect() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        CPNowPlayingTemplate.shared.remove(self)
        let player = AudioPlayer.shared
        player.onCityChange = nil
        player.nowPlayingArtwork = nil
        player.refreshNowPlaying()
        boardingPass = nil
        interfaceController = nil
    }

    private func weatherChanged() {
        rebuildFly()
        // Redraw the boarding pass now that the local time and temperature are known.
        if let pass = boardingPass, let city = Cities.byID(pass.cityID) {
            boardingPass = (city.id, pass.origin,
                            GlobeRenderer.boardingPass(to: city, from: pass.origin, weather: AppModel.shared.weather[city.id]))
        }
        AudioPlayer.shared.refreshNowPlaying()
    }

    // MARK: Flights

    /// Called whenever playback moves to a new city, from CarPlay or from the phone.
    private func landed(in city: City, from origin: City?, announce: Bool = true) {
        boardingPass = (city.id, origin,
                        GlobeRenderer.boardingPass(to: city, from: origin, weather: AppModel.shared.weather[city.id]))
        if announce { TravelAnnouncer.shared.announceArrival(in: city) }
        rebuildFly()
        refreshNowPlayingButtons()
    }

    /// Tune in to a city's first live station, then Now Playing.
    private func fly(to city: City, completion: @escaping () -> Void = {}) {
        Task {
            let stations = (try? await RadioBrowser.shared.stations(for: city, genre: AppModel.shared.genre)) ?? []
            if let pick = stations.first {
                AudioPlayer.shared.play(pick, queue: stations)
                showNowPlaying()
            } else {
                alert("\(city.name) is quiet right now")
            }
            completion()
        }
    }

    /// Where the traveller is now: what's playing, else where the phone last arrived, else home.
    private var currentCity: City {
        AudioPlayer.shared.city ?? AppModel.shared.arrival ?? Cities.all[0]
    }

    /// The next city west, so a long drive follows the sun around the world.
    private func nextStopWest(from city: City) -> City {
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

    // MARK: Fly tab

    private func rebuildFly() {
        let model = AppModel.shared
        let tile = CPListImageRowItem.maximumImageSize
        let regions = Array(Region.allCases.prefix(CPMaximumNumberOfGridImages))

        let globes = CPListImageRowItem(text: "Spin the globe",
                                        images: regions.map { GlobeRenderer.regionGlobe($0, size: tile, scale: scale) },
                                        imageTitles: regions.map(\.shortName))
        globes.listImageRowHandler = { [weak self] _, index, done in
            if regions.indices.contains(index) { self?.pushRegion(regions[index]) }
            done()
        }
        globes.handler = { [weak self] _, done in
            self?.pushAllRegions()
            done()
        }

        let surprise = CPListItem(text: "Surprise flight", detailText: "Land in a random city and tune in",
                                  image: UIImage(systemName: "dice.fill"))
        surprise.handler = { [weak self] _, done in self?.fly(to: model.surpriseMe(), completion: done) }

        let here = currentCity
        let next = nextStopWest(from: here)
        let flyOn = CPListItem(text: "Fly on to \(next.name)", detailText: "Next stop west of \(here.name), following the sun",
                               image: UIImage(systemName: "airplane.departure"))
        flyOn.handler = { [weak self] _, done in self?.fly(to: next, completion: done) }

        let moments: [CPListItem] = [CityFilter.raining, .afterDark, .midnight, .beenHere].map { f in
            let cities = model.cities(matching: f)
            return groupItem(f.rawValue,
                             detail: model.weather.isEmpty && f != .beenHere ? "Checking the weather…" : "\(cities.count) cities",
                             symbol: f.symbol, cities: cities)
        }

        flyTab.updateSections([
            CPListSection(items: [globes]),
            CPListSection(items: [surprise, flyOn]),
            CPListSection(items: moments, header: "Right now", sectionIndexTitle: nil),
        ])
    }

    private func pushRegion(_ region: Region) {
        pushCities(title: region.rawValue, cities: Cities.all.filter { Region.of($0) == region })
    }

    private func pushAllRegions() {
        let items: [CPListItem] = Region.allCases.map { region in
            let cities = Cities.all.filter { Region.of($0) == region }
            return groupItem(region.rawValue, detail: cities.prefix(3).map(\.name).joined(separator: ", "),
                             symbol: region.symbol, cities: cities)
        }
        push(CPListTemplate(title: "Around the world", sections: [CPListSection(items: items)]))
    }

    private func groupItem(_ title: String, detail: String, symbol: String, cities: [City]) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: symbol))
        item.accessoryType = .disclosureIndicator
        item.handler = { [weak self] _, done in
            self?.pushCities(title: title, cities: cities)
            done()
        }
        return item
    }

    private func pushCities(title: String, cities: [City]) {
        let items: [CPListItem] = cities.prefix(Int(CPListTemplate.maximumItemCount)).map { city in
            let w = AppModel.shared.weather[city.id]
            let detail = w.map { "\(formatTemp($0.temperature)) \($0.condition.label) · \(localTime($0.utcOffsetSeconds))" } ?? city.country.name
            let accessory = w.flatMap { UIImage(systemName: $0.condition.symbol)?.applyingSymbolConfiguration(.preferringMulticolor()) }
            let name = LibraryStore.shared.isPinned(city) ? "\(city.name) ♥︎" : city.name
            let item = CPListItem(text: name, detailText: detail, image: flagImage(city.flag),
                                  accessoryImage: accessory, accessoryType: .disclosureIndicator)
            item.isPlaying = AudioPlayer.shared.city?.id == city.id && AudioPlayer.shared.isActive
            item.handler = { [weak self] _, done in
                self?.openCity(city)
                done()
            }
            loadCityPhoto(city) { item.setImage($0) }
            return item
        }
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        template.emptyViewTitleVariants = ["Nowhere right now"]
        template.emptyViewSubtitleVariants = ["Try another moment or region."]
        push(template)
    }

    // MARK: City page

    /// Photos, a few facts, a favourite switch and the live stations, for one city.
    private func openCity(_ city: City) {
        let library = LibraryStore.shared
        let template = CPListTemplate(title: city.name, sections: [])
        template.emptyViewTitleVariants = ["Tuning in…"]

        // Photo carousel: the city's globe until Wikipedia's photos arrive.
        let tile = CPListImageRowItem.maximumImageSize
        let photoCount = max(1, min(CPMaximumNumberOfGridImages, 5))
        let photos = CPListImageRowItem(text: "\(city.flag)  \(city.name), \(city.country.name)",
                                        images: [GlobeRenderer.cityGlobe(city, size: tile, scale: scale)])
        photos.listImageRowHandler = { [weak self] _, _, done in self?.fly(to: city, completion: done) }
        photos.handler = { [weak self] _, done in self?.fly(to: city, completion: done) }

        let flyNow = CPListItem(text: "Fly to \(city.name)", detailText: "Tune in to local radio",
                                image: UIImage(systemName: "airplane.arrival"))
        flyNow.handler = { [weak self] _, done in self?.fly(to: city, completion: done) }

        // Facts.
        let weather = AppModel.shared.weather[city.id]
        let clock = CPListItem(text: weather.map { "\(localTime($0.utcOffsetSeconds)) · \(formatTemp($0.temperature)) \($0.condition.label)" }
                                   ?? "Checking the weather…",
                               detailText: "Local time and weather",
                               image: weather.flatMap { UIImage(systemName: $0.condition.symbol)?.applyingSymbolConfiguration(.preferringMulticolor()) }
                                   ?? UIImage(systemName: "clock"))
        let money = CPListItem(text: "Currency: \(city.country.currency)", detailText: "Checking the rate…",
                               image: UIImage(systemName: "banknote"))
        let knownFor = CPListItem(text: city.country.name, detailText: "Looking it up…", image: UIImage(systemName: "text.book.closed"))
        var facts = [clock, money, knownFor]
        if let trip = city.trip {
            facts.append(CPListItem(text: trip, detailText: nil, image: UIImage(systemName: "figure.walk")))
        }

        let favourite = CPListItem(text: "", detailText: nil)
        func paintFavourite() {
            let on = library.isPinned(city)
            favourite.setText(on ? "In your favourites" : "Add to favourites")
            favourite.setDetailText(on ? "Tap to remove" : "Find it again in the Favourites tab")
            favourite.setImage(UIImage(systemName: on ? "heart.fill" : "heart"))
        }
        paintFavourite()
        favourite.handler = { _, done in
            library.togglePin(city)
            paintFavourite()
            done()
        }

        func layout(_ stations: [CPListItem]) {
            template.updateSections([
                CPListSection(items: [photos, flyNow]),
                CPListSection(items: facts, header: "Right now", sectionIndexTitle: nil),
                CPListSection(items: [favourite]),
                CPListSection(items: stations, header: "Live stations", sectionIndexTitle: nil),
            ])
        }
        layout([CPListItem(text: "Tuning the dial…", detailText: nil, image: UIImage(systemName: "dot.radiowaves.left.and.right"))])
        push(template)

        Task {
            // Photos.
            if let gallery = try? await PlaceService.shared.gallery(city.articleTitle, limit: photoCount * 2) {
                var images: [UIImage] = []
                for photo in gallery.prefix(photoCount) {
                    if let img = await ImageLoader.shared.image(photo.url, maxPixel: 400) { images.append(tileImage(img, size: tile)) }
                }
                if !images.isEmpty { photos.update(images) }
            }
        }
        Task {
            if let summary = try? await PlaceService.shared.summary(city.articleTitle) {
                let line = summary.description.map { $0.prefix(1).uppercased() + $0.dropFirst() }
                    ?? String(summary.extract.prefix(80))
                knownFor.setText(line)
                knownFor.setDetailText("Known for")
            } else {
                knownFor.setDetailText(nil)
            }
        }
        Task {
            let home = library.homeCurrency, local = city.country.currency
            if home == local {
                money.setDetailText("Same as your home currency")
            } else if let rate = try? await PlaceService.shared.rate(from: home, to: local) {
                money.setDetailText("1 \(home) = \(rate.formatted(.number.precision(.fractionLength(rate < 10 ? 2 : 0)))) \(local)")
            } else {
                money.setDetailText(nil)
            }
        }
        Task {
            let list = (try? await RadioBrowser.shared.stations(for: city, genre: AppModel.shared.genre)) ?? []
            layout(list.isEmpty
                ? [CPListItem(text: "No live stations found", detailText: "Try another city", image: UIImage(systemName: "antenna.radiowaves.left.and.right.slash"))]
                : stationItems(Array(list.prefix(Int(CPListTemplate.maximumItemCount) - 8)), queue: list))
        }
    }

    // MARK: Stations

    private func stationList(title: String, stations: [Station]) -> CPListTemplate {
        CPListTemplate(title: title, sections: [CPListSection(items: stationItems(stations, queue: stations))])
    }

    private func stationItems(_ stations: [Station], queue: [Station]) -> [CPListItem] {
        stations.prefix(Int(CPListTemplate.maximumItemCount)).map { station in
            let item = CPListItem(text: station.displayName,
                                  detailText: station.detail.isEmpty ? (station.city?.name ?? station.countryCode ?? "") : station.detail,
                                  image: UIImage(systemName: "dot.radiowaves.left.and.right"))
            item.isPlaying = AudioPlayer.shared.station?.id == station.id
            item.playingIndicatorLocation = .trailing
            item.handler = { [weak self] _, done in
                AudioPlayer.shared.play(station, queue: queue)
                self?.showNowPlaying()
                done()
            }
            if let url = station.faviconURL {
                Task { if let img = await ImageLoader.shared.image(url, maxPixel: 120) { item.setImage(img) } }
            }
            return item
        }
    }

    // MARK: Favourites tab

    private func rebuildFavourites() {
        let library = LibraryStore.shared
        var sections: [CPListSection] = []

        let cities = library.pinnedCities
        if !cities.isEmpty {
            let tile = CPListImageRowItem.maximumImageSize
            let shown = Array(cities.prefix(CPMaximumNumberOfGridImages))
            let row = CPListImageRowItem(text: "Favourite cities",
                                         images: shown.map { GlobeRenderer.cityGlobe($0, size: tile, scale: scale) },
                                         imageTitles: shown.map(\.name))
            row.listImageRowHandler = { [weak self] _, index, done in
                if shown.indices.contains(index) { self?.openCity(shown[index]) }
                done()
            }
            row.handler = { [weak self] _, done in
                self?.pushCities(title: "Favourite cities", cities: cities)
                done()
            }
            Task {
                var images = row.gridImages
                for (i, city) in shown.enumerated() where images.indices.contains(i) {
                    if let summary = try? await PlaceService.shared.summary(city.articleTitle), let url = summary.image,
                       let photo = await ImageLoader.shared.image(url, maxPixel: 300) {
                        images[i] = tileImage(photo, size: tile)
                    }
                }
                row.update(images)
            }
            sections.append(CPListSection(items: [row]))
        }

        let saved = library.savedStations
        if !saved.isEmpty {
            sections.append(CPListSection(items: stationItems(saved, queue: saved), header: "Saved stations", sectionIndexTitle: nil))
        }
        let recent = library.recentStations.filter { r in !saved.contains { $0.id == r.id } }
        if !recent.isEmpty {
            let list = Array(recent.prefix(10))
            sections.append(CPListSection(items: stationItems(list, queue: list), header: "Recently played", sectionIndexTitle: nil))
        }
        favouritesTab.updateSections(sections)
    }

    // MARK: Passport tab

    private func rebuildPassport() {
        let stamps = LibraryStore.shared.stampedCities
        guard !stamps.isEmpty else { passportTab.updateSections([]); return }

        let countries = Set(stamps.map { $0.city.countryCode }).count
        let summary = CPListItem(text: "\(stamps.count) \(stamps.count == 1 ? "stamp" : "stamps") from \(countries) \(countries == 1 ? "country" : "countries")",
                                 detailText: "\(Cities.all.count - stamps.count) cities to go. Tap to fly somewhere new.",
                                 image: UIImage(systemName: "airplane.circle.fill"))
        summary.handler = { [weak self] _, done in
            guard let self else { return done() }
            let unvisited = Cities.all.filter { LibraryStore.shared.stamps[$0.id] == nil }
            self.fly(to: unvisited.randomElement() ?? AppModel.shared.surpriseMe(), completion: done)
        }

        let items: [CPListItem] = stamps.prefix(Int(CPListTemplate.maximumItemCount) - 1).map { stamp in
            let item = CPListItem(text: stamp.city.name,
                                  detailText: "First landed \(stamp.date.formatted(date: .abbreviated, time: .omitted))",
                                  image: flagImage(stamp.city.flag))
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, done in
                self?.openCity(stamp.city)
                done()
            }
            return item
        }
        passportTab.updateSections([
            CPListSection(items: [summary]),
            CPListSection(items: items, header: "Stamps", sectionIndexTitle: nil),
        ])
    }

    // MARK: Genres

    private func rebuildGenres() {
        let items: [CPListItem] = Cities.genres.map { genre in
            let item = CPListItem(text: genre, detailText: nil)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, done in
                Task {
                    let stations = (try? await RadioBrowser.shared.stations(genre: genre)) ?? []
                    if let self { self.push(self.stationList(title: genre, stations: stations)) }
                    done()
                }
            }
            return item
        }
        genresTab.updateSections([CPListSection(items: items)])
    }

    // MARK: Now Playing

    private func configureNowPlaying() {
        let np = CPNowPlayingTemplate.shared
        np.add(self)
        np.isUpNextButtonEnabled = true
        np.upNextTitle = "Stations"
        np.isAlbumArtistButtonEnabled = true
        refreshNowPlayingButtons()
    }

    /// Star the station, heart the city, fly on west.
    private func refreshNowPlayingButtons() {
        let player = AudioPlayer.shared, library = LibraryStore.shared
        let saved = player.station.map(library.isSaved) ?? false
        let pinned = player.city.map(library.isPinned) ?? false

        let star = CPNowPlayingImageButton(image: UIImage(systemName: saved ? "star.fill" : "star")!) { _ in
            if let station = AudioPlayer.shared.station { LibraryStore.shared.toggleSave(station) }
        }
        star.isSelected = saved
        let heart = CPNowPlayingImageButton(image: UIImage(systemName: pinned ? "heart.fill" : "heart")!) { _ in
            if let city = AudioPlayer.shared.city { LibraryStore.shared.togglePin(city) }
        }
        heart.isSelected = pinned
        let flyOn = CPNowPlayingImageButton(image: UIImage(systemName: "airplane")!) { [weak self] _ in
            guard let self else { return }
            self.fly(to: self.nextStopWest(from: self.currentCity))
        }
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([star, heart, flyOn])
    }

    private func showNowPlaying() {
        guard let ic = interfaceController else { return }
        refreshNowPlayingButtons()
        let np = CPNowPlayingTemplate.shared
        if ic.topTemplate === np { return }
        if ic.templates.contains(where: { $0 === np }) {
            ic.pop(to: np, animated: true, completion: nil)
        } else {
            push(np)
        }
    }

    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        MainActor.assumeIsolated {
            let player = AudioPlayer.shared
            push(stationList(title: player.city?.name ?? "Stations", stations: player.queue))
        }
    }

    /// The "Lisbon, Portugal · 18° · 9:42 PM" line opens that city's page.
    nonisolated func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        MainActor.assumeIsolated {
            if let city = AudioPlayer.shared.city { openCity(city) }
        }
    }

    // MARK: Navigation helpers

    /// Pushes, staying inside CarPlay's limit of 5 templates by starting again from the tabs if needed.
    private func push(_ template: CPTemplate) {
        guard let ic = interfaceController else { return }
        if ic.templates.count >= 5 { ic.popToRootTemplate(animated: false, completion: nil) }
        ic.pushTemplate(template, animated: true, completion: nil)
    }

    private func alert(_ title: String) {
        let alert = CPAlertTemplate(titleVariants: [title],
                                    actions: [CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
                                        self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                                    }])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: Images

    private func flagImage(_ flag: String) -> UIImage {
        let size = CPListItem.maximumImageSize
        return UIGraphicsImageRenderer(size: size).image { _ in
            let font = UIFont.systemFont(ofSize: size.height * 0.7)
            let text = flag as NSString
            let bounds = text.size(withAttributes: [.font: font])
            text.draw(at: CGPoint(x: (size.width - bounds.width) / 2, y: (size.height - bounds.height) / 2), withAttributes: [.font: font])
        }
    }

    /// Crops a photo to a rounded square tile for image rows.
    private func tileImage(_ image: UIImage, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let rect = CGRect(origin: .zero, size: size)
            UIBezierPath(roundedRect: rect, cornerRadius: min(size.width, size.height) * 0.14).addClip()
            let k = max(size.width / image.size.width, size.height / image.size.height)
            let w = image.size.width * k, h = image.size.height * k
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }

    private func loadCityPhoto(_ city: City, _ done: @escaping (UIImage) -> Void) {
        Task {
            guard let summary = try? await PlaceService.shared.summary(city.articleTitle), let url = summary.image,
                  let image = await ImageLoader.shared.image(url, maxPixel: 200) else { return }
            done(image)
        }
    }
}

/// Coarse regions for browsing the globe on a car screen.
enum Region: String, CaseIterable {
    case middleEast = "Middle East & Caucasus"
    case europe = "Europe"
    case africa = "Africa"
    case southAsia = "South Asia"
    case eastAsia = "East & Southeast Asia"
    case oceania = "Oceania & Pacific"
    case northAmerica = "North America"
    case latinAmerica = "Latin America & Caribbean"

    /// Fits under a globe in an image row.
    var shortName: String {
        switch self {
        case .middleEast: "Middle East"
        case .europe: "Europe"
        case .africa: "Africa"
        case .southAsia: "South Asia"
        case .eastAsia: "East Asia"
        case .oceania: "Oceania"
        case .northAmerica: "N. America"
        case .latinAmerica: "Latin America"
        }
    }

    var symbol: String {
        switch self {
        case .europe, .africa, .middleEast: "globe.europe.africa.fill"
        case .southAsia, .eastAsia, .oceania: "globe.asia.australia.fill"
        case .northAmerica, .latinAmerica: "globe.americas.fill"
        }
    }

    static func of(_ city: City) -> Region {
        if city.name == "Honolulu" { return .oceania }
        switch city.countryCode {
        case "AE", "AM", "GE", "AZ", "TR", "LB", "JO", "OM", "QA": return .middleEast
        case "EG", "MA", "NG", "GH", "KE", "ET", "ZA": return .africa
        case "IN", "PK", "NP", "LK", "BD": return .southAsia
        case "ID", "TH", "VN", "MY", "SG", "PH", "HK", "TW", "KR", "JP": return .eastAsia
        case "AU", "NZ": return .oceania
        case "US", "CA": return .northAmerica
        case "MX", "CU", "JM", "CO", "PE", "CL", "AR", "BR": return .latinAmerica
        default: return .europe
        }
    }
}
