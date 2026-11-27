import CarPlay
import UIKit

/// CarPlay audio app. Template-only UI, kept shallow for low distraction:
/// Tab bar (3 of max 4 tabs) → list → stations → Now Playing (depth 4 of max 5).
/// Requires the com.apple.developer.carplay-audio entitlement from Apple.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private var interfaceController: CPInterfaceController?
    private let placesTab = CPListTemplate(title: "Places", sections: [])
    private let stationsTab = CPListTemplate(title: "My Stations", sections: [])
    private let genresTab = CPListTemplate(title: "Genres", sections: [])
    private var observers: [NSObjectProtocol] = []
    private var saveButton: CPNowPlayingImageButton?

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

        placesTab.tabTitle = "Places"
        placesTab.tabImage = UIImage(systemName: "globe.europe.africa.fill")
        stationsTab.tabTitle = "My Stations"
        stationsTab.tabImage = UIImage(systemName: "star.fill")
        stationsTab.emptyViewTitleVariants = ["No saved stations yet"]
        stationsTab.emptyViewSubtitleVariants = ["Star a station on your iPhone or on the Now Playing screen."]
        genresTab.tabTitle = "Genres"
        genresTab.tabImage = UIImage(systemName: "music.note.list")

        rebuildPlaces()
        rebuildStations()
        rebuildGenres()

        let tabs = CPTabBarTemplate(templates: [placesTab, stationsTab, genresTab])
        ic.setRootTemplate(tabs, animated: false, completion: nil)

        configureNowPlaying()

        observers = [
            NotificationCenter.default.addObserver(forName: .weatherUpdated, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rebuildPlaces() }
            },
            NotificationCenter.default.addObserver(forName: .libraryChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.rebuildStations(); self?.rebuildPlaces(); self?.refreshSaveButton() }
            },
        ]
        Task { await AppModel.shared.refreshWeather() }
    }

    private func disconnect() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        CPNowPlayingTemplate.shared.remove(self)
        interfaceController = nil
    }

    // MARK: Places

    private func rebuildPlaces() {
        let model = AppModel.shared

        let surprise = CPListItem(text: "Surprise me", detailText: "Drop into a random city and tune in",
                                  image: UIImage(systemName: "dice.fill"))
        surprise.handler = { [weak self] _, done in
            guard let self else { return done() }
            self.tuneIn(to: model.surpriseMe(), completion: done)
        }

        var quick: [CPListItem] = [surprise]
        let pinned = LibraryStore.shared.pinnedCities
        if !pinned.isEmpty {
            quick.append(groupItem("My places", detail: "\(pinned.count) pinned", symbol: "mappin.and.ellipse", cities: pinned))
        }

        let moments: [CPListItem] = [CityFilter.raining, .afterDark, .midnight, .beenHere].map { f in
            let cities = model.cities(matching: f)
            return groupItem(f.rawValue, detail: model.weather.isEmpty && f != .beenHere ? "Checking the weather…" : "\(cities.count) cities",
                             symbol: f.symbol, cities: cities)
        }

        let regions: [CPListItem] = Region.allCases.map { region in
            let cities = Cities.all.filter { Region.of($0) == region }
            return groupItem(region.rawValue, detail: cities.prefix(3).map(\.name).joined(separator: ", "),
                             symbol: region.symbol, cities: cities)
        }

        placesTab.updateSections([
            CPListSection(items: quick),
            CPListSection(items: moments, header: "Right now", sectionIndexTitle: nil),
            CPListSection(items: regions, header: "Around the world", sectionIndexTitle: nil),
        ])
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
            let item = CPListItem(text: city.name, detailText: detail, image: flagImage(city.flag),
                                  accessoryImage: accessory, accessoryType: .disclosureIndicator)
            item.isPlaying = AudioPlayer.shared.city?.id == city.id && AudioPlayer.shared.isActive
            item.handler = { [weak self] _, done in self?.pushStations(for: city, completion: done) }
            loadCityPhoto(city, into: item)
            return item
        }
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items)])
        template.emptyViewTitleVariants = ["Nowhere right now"]
        template.emptyViewSubtitleVariants = ["Try another moment or region."]
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private func pushStations(for city: City, completion: @escaping () -> Void) {
        Task {
            let stations = (try? await RadioBrowser.shared.stations(for: city, genre: AppModel.shared.genre)) ?? []
            let template = stationList(title: city.name, stations: stations)
            template.emptyViewTitleVariants = ["No live stations found"]
            interfaceController?.pushTemplate(template, animated: true, completion: nil)
            completion()
        }
    }

    /// Surprise me: go straight to Now Playing.
    private func tuneIn(to city: City, completion: @escaping () -> Void) {
        Task {
            let stations = (try? await RadioBrowser.shared.stations(for: city, genre: AppModel.shared.genre)) ?? []
            if let first = stations.first {
                AudioPlayer.shared.play(first, queue: stations)
                showNowPlaying()
            } else {
                let alert = CPAlertTemplate(titleVariants: ["\(city.name) is quiet right now"],
                                            actions: [CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
                                                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                                            }])
                interfaceController?.presentTemplate(alert, animated: true, completion: nil)
            }
            completion()
        }
    }

    // MARK: Stations

    private func stationList(title: String, stations: [Station]) -> CPListTemplate {
        CPListTemplate(title: title, sections: [CPListSection(items: stationItems(stations))])
    }

    private func stationItems(_ stations: [Station]) -> [CPListItem] {
        stations.prefix(Int(CPListTemplate.maximumItemCount)).map { station in
            let item = CPListItem(text: station.displayName,
                                  detailText: station.detail.isEmpty ? (station.city?.name ?? station.countryCode ?? "") : station.detail,
                                  image: UIImage(systemName: "dot.radiowaves.left.and.right"))
            item.isPlaying = AudioPlayer.shared.station?.id == station.id
            item.playingIndicatorLocation = .trailing
            item.handler = { [weak self] _, done in
                AudioPlayer.shared.play(station, queue: stations)
                self?.showNowPlaying()
                done()
            }
            if let url = station.faviconURL {
                Task { if let img = await ImageLoader.shared.image(url, maxPixel: 120) { item.setImage(img) } }
            }
            return item
        }
    }

    private func rebuildStations() {
        let saved = LibraryStore.shared.savedStations
        let recent = LibraryStore.shared.recentStations.filter { r in !saved.contains { $0.id == r.id } }
        var sections: [CPListSection] = []
        if !saved.isEmpty { sections.append(CPListSection(items: stationItems(saved), header: "Saved", sectionIndexTitle: nil)) }
        if !recent.isEmpty { sections.append(CPListSection(items: stationItems(Array(recent.prefix(10))), header: "Recently played", sectionIndexTitle: nil)) }
        stationsTab.updateSections(sections)
    }

    // MARK: Genres

    private func rebuildGenres() {
        let items: [CPListItem] = Cities.genres.map { genre in
            let item = CPListItem(text: genre, detailText: nil)
            item.accessoryType = .disclosureIndicator
            item.handler = { [weak self] _, done in
                Task {
                    let stations = (try? await RadioBrowser.shared.stations(genre: genre)) ?? []
                    if let self { self.interfaceController?.pushTemplate(self.stationList(title: genre, stations: stations), animated: true, completion: nil) }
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
        np.isAlbumArtistButtonEnabled = false
        let save = CPNowPlayingImageButton(image: UIImage(systemName: "star")!) { _ in
            if let station = AudioPlayer.shared.station { LibraryStore.shared.toggleSave(station) }
        }
        saveButton = save
        np.updateNowPlayingButtons([save])
        refreshSaveButton()
    }

    private func refreshSaveButton() {
        guard let saveButton else { return }
        let saved = AudioPlayer.shared.station.map(LibraryStore.shared.isSaved) ?? false
        saveButton.isSelected = saved
        CPNowPlayingTemplate.shared.updateNowPlayingButtons([saveButton])
    }

    private func showNowPlaying() {
        guard let ic = interfaceController else { return }
        refreshSaveButton()
        if ic.topTemplate !== CPNowPlayingTemplate.shared {
            ic.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
        }
    }

    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        MainActor.assumeIsolated {
            let player = AudioPlayer.shared
            let title = player.city?.name ?? "Stations"
            interfaceController?.pushTemplate(stationList(title: title, stations: player.queue), animated: true, completion: nil)
        }
    }

    nonisolated func nowPlayingTemplateAlbumArtistButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {}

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

    private func loadCityPhoto(_ city: City, into item: CPListItem) {
        Task {
            guard let summary = try? await PlaceService.shared.summary(city.articleTitle), let url = summary.image,
                  let image = await ImageLoader.shared.image(url, maxPixel: 200) else { return }
            item.setImage(image)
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
