# Traveller for iPhone and CarPlay

Traveller is a native iOS 26 app based on [hiteshdhanwani.com/traveller](https://hiteshdhanwani.com/traveller). You spin a satellite globe and tap one of 92 cities to arrive there. The app then plays that city's live local radio. It also shows the city's photos, its weather right now drawn into the scene, its landmarks, its food, plants and animals spotted nearby, and what your money is worth there. In the car, the same radio runs on CarPlay.

## Run it

1. Install XcodeGen with `brew install xcodegen`. You need Xcode 26 or later.
2. In this folder, run `xcodegen generate`, then open `Traveller.xcodeproj`.
3. `project.yml` already sets the team (2S5CTC3KPB) and the bundle ID `com.hiteshdhanwani.travellerapp`. The old ID `com.hiteshdhanwani.traveller` is tied to a free Personal Team and cannot be used.
4. Run it on an iPhone simulator.
5. To try CarPlay, go to **I/O ▸ External Displays ▸ CarPlay** in the Simulator. In Xcode you can also use **Xcode ▸ Open Developer Tool ▸ CarPlay Simulator**.

### CarPlay entitlement (you must request this)

CarPlay audio apps need the `com.apple.developer.carplay-audio` entitlement. It is commented out in `project.yml` for the v1 App Store release, because signing a device or distribution build fails until Apple grants it. Uncomment it to try CarPlay in the Simulator.

- Request it at <https://developer.apple.com/contact/carplay/> and choose the **Audio** category. Describe the app as a live radio app.
- When Apple approves it, enable the CarPlay Audio capability on your App ID and regenerate your provisioning profile.
- Then uncomment the `entitlements` block in `project.yml` and run `xcodegen generate` again. The phone app works without it.

## What's inside

| Web concept | In the app |
|---|---|
| Spin a globe, cities as points | MapKit satellite globe (`.imagery(elevation: .realistic)`) that drifts slowly. Each dot is coloured by its weather right now: brass for daylight, indigo after dark, blue for rain or snow. |
| Pick a place and arrive | Tap a dot and the camera lifts off and flies there (`mapCameraKeyframeAnimator`). A postcard then shows the temperature and the live local time. **Arrive** zooms into the full-screen scene. |
| Live local radio starts | Radio Browser stations from the city's country, ranked by distance to the city and then by popularity. Playback starts when you arrive. Now Playing shows the song title from the stream's ICY metadata when the station sends it. |
| Weather right now | Open-Meteo current conditions, the next 24 hours, 7 days, sunrise, sunset and UV. The scene animates the weather: rain streaks, snowfall, stars at night, drifting fog, lightning flashes and sun glow. |
| Sights in photos | Wikipedia geosearch finds landmarks within 10 km. They appear in a parallax carousel and open in a full-screen viewer you can swipe and pinch. |
| Local food | Wikipedia's article on the country's cuisine, with photos of its dishes. |
| Flora and fauna spotted nearby | iNaturalist research-grade sightings within 30 km, split into flora and fauna. |
| What your money is worth | open.er-api.com rates, with a slider that converts from your home currency. |
| Pin places, My stations, Near me | ☆ pins and starred stations, plus recently played stations. Near me picks the city on the globe closest to you. |
| Raining now, Around midnight, After dark, Surprise me | Filter chips. "Been here" marks the cities from your own trips. |
| Genres and search | 26 genres, plus search across more than 50,000 stations by name, country or tag. |
| ← → | Swipe the scene sideways, or use the arrows, to travel to the next city. |

### CarPlay (template UI that limits driver distraction)

- **Places** tab: Surprise me, My places, Right now (Raining, After dark, Around midnight, Been here) and 8 regions. Choose a city, then a station, and the Now Playing screen opens.
- **My Stations** tab: saved and recently played stations.
- **Genres** tab: stations from around the world for each genre.
- **Now Playing**: a star button saves the station. **Stations** shows the queue for the current city.
- Each city row shows its flag or photo, the temperature, the conditions, the local time and the weather symbol.
- The app uses 3 tabs (an audio app may have at most 4) and goes 4 templates deep (at most 5). It plays audio with an `AVAudioSession` in `.playback` mode. `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` handle play, pause and next or previous station.

### Design

- The colours start from the site's `#0e0e0d` near-black, with a warm brass accent. Display type is New York (serif).
- Liquid Glass (`.glassEffect`) appears only on floating controls, the top bar, filter chips and the mini player. Content cards use plain fills, as the Liquid Glass guidelines advise.
- The arrival scene layers a slow Ken Burns slideshow of the city's Wikimedia photos over a MeshGradient sky tinted by the weather. The scene blurs as you scroll into the cards.
- When Reduce Motion is on, the globe stops drifting and the Ken Burns zoom, particles and level bars stop moving. Controls have VoiceOver labels.

## Project layout

```
project.yml                  XcodeGen spec (Info.plist, entitlements, scenes)
Traveller/App                App entry, scene routing, AppModel (globe state)
Traveller/Models             City, Country, the 92 cities, genres
Traveller/Services           RadioBrowser, WeatherService, PlaceService (Wikipedia, iNaturalist, rates),
                             AudioPlayer (shared by phone and car), LibraryStore, ImageLoader, LocationService
Traveller/Views              Globe, Root, Arrival scene, SceneBackdrop + WeatherParticles, RadioDeck,
                             InfoSections, Search & Library
Traveller/CarPlay            CarPlaySceneDelegate (tab bar, lists, Now Playing)
.claude/skills               Claude Code skills used for this build (Apple SwiftUI/Design/MapKit/iOS, CarPlay). MIT licensed.
```

## Data sources

All of these are free and need no API key:

- [Radio Browser](https://www.radio-browser.info/). Station streams belong to their broadcasters.
- [Open-Meteo](https://open-meteo.com/) (CC BY 4.0).
- [Wikipedia and Wikimedia Commons](https://www.wikipedia.org/) REST and Action APIs.
- [iNaturalist](https://www.inaturalist.org/) API.
- [ExchangeRate-API open access](https://www.exchangerate-api.com/docs/free).

Many stations stream over plain `http`, so `NSAllowsArbitraryLoadsForMedia` is on. It covers AVPlayer streams only. Everything else uses https, and station logos listed as http are fetched over https.

## App Store

- `Traveller/Resources/PrivacyInfo.xcprivacy` declares no tracking, no collected data, and `UserDefaults` use (reason `CA92.1`).
- `ITSAppUsesNonExemptEncryption` is `NO` (standard HTTPS only).
- `.github/workflows/build.yml` compiles an unsigned Release build on a GitHub macOS runner for every pull request, so build errors show up without a Mac.
- v1 is iPhone only (`TARGETED_DEVICE_FAMILY: "1"`), without the CarPlay entitlement.
- Full-size Wikimedia and iNaturalist photos show their author and licence.

## Status

This build was written without access to a Mac, so it has not been compiled yet. Expect a few small fixes the first time you build it in Xcode.
