import SwiftUI
import MapKit

/// The spinnable satellite globe with all 92 cities as glowing points.
struct GlobeView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioPlayer.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var selection: String?
    @Binding var isSpinning: Bool
    /// Bumped to fly the camera to `flightTarget`.
    let flightTrigger: Int
    let flightTarget: City?

    @State private var position: MapCameraPosition = .camera(
        MapCamera(centerCoordinate: .init(latitude: 22, longitude: 55), distance: 28_000_000))
    @State private var lastCenter = CLLocationCoordinate2D(latitude: 22, longitude: 55)
    @State private var lastDistance: Double = 28_000_000

    var body: some View {
        Map(position: $position, selection: $selection) {
            ForEach(model.visibleCities) { city in
                Annotation(city.name, coordinate: city.coordinate, anchor: .center) {
                    CityDot(city: city,
                            weather: model.weather[city.id],
                            isSelected: selection == city.id,
                            isPlaying: player.city?.id == city.id && player.isActive,
                            isPinned: library.isPinned(city))
                }
                .tag(city.id)
                .annotationTitles(selection == city.id ? .visible : .hidden)
            }
        }
        .mapStyle(.imagery(elevation: .realistic))
        .onMapCameraChange(frequency: .onEnd) { ctx in
            lastCenter = ctx.camera.centerCoordinate
            lastDistance = ctx.camera.distance
        }
        .mapCameraKeyframeAnimator(trigger: flightTrigger) { initial in
            let target = flightTarget?.coordinate ?? initial.centerCoordinate
            KeyframeTrack(\MapCamera.centerCoordinate) {
                CubicKeyframe(target, duration: 2.2)
            }
            KeyframeTrack(\MapCamera.distance) {
                CubicKeyframe(max(initial.distance, 14_000_000), duration: 1.0)   // lift off…
                CubicKeyframe(2_200_000, duration: 1.2)                          // …and descend over the city
            }
            KeyframeTrack(\MapCamera.pitch) {
                CubicKeyframe(0, duration: 1.0)
                CubicKeyframe(35, duration: 1.2)
            }
        }
        .task(id: isSpinning && !reduceMotion && selection == nil) {
            guard isSpinning, !reduceMotion, selection == nil else { return }
            // Slow drift eastward, like the web globe.
            while !Task.isCancelled {
                let next = CLLocationCoordinate2D(latitude: lastCenter.latitude,
                                                  longitude: (lastCenter.longitude + 8).wrappedLongitude)
                withAnimation(.linear(duration: 4)) {
                    position = .camera(MapCamera(centerCoordinate: next, distance: max(lastDistance, 18_000_000)))
                }
                lastCenter = next
                try? await Task.sleep(for: .seconds(4))
            }
        }
        .ignoresSafeArea()
    }
}

private extension Double {
    var wrappedLongitude: Double { self > 180 ? self - 360 : (self < -180 ? self + 360 : self) }
}

/// A glowing city point. Colour tells the weather at a glance: brass for daylight,
/// indigo after dark, blue where it's raining or snowing.
struct CityDot: View {
    let city: City
    let weather: CurrentWeather?
    let isSelected: Bool
    let isPlaying: Bool
    let isPinned: Bool

    private var color: Color {
        guard let w = weather else { return Theme.paper.opacity(0.8) }
        if w.condition.isWet { return Theme.rain }
        return w.isDay ? Theme.accent : Theme.night
    }

    var body: some View {
        ZStack {
            if isPlaying {
                Circle()
                    .stroke(color, lineWidth: 2)
                    .frame(width: 30, height: 30)
                    .phaseAnimator([false, true]) { content, on in
                        content.scaleEffect(on ? 1.6 : 0.8).opacity(on ? 0 : 0.9)
                    } animation: { _ in .easeOut(duration: 1.4) }
            }
            Circle()
                .fill(color.gradient)
                .frame(width: isSelected ? 18 : 10, height: isSelected ? 18 : 10)
                .shadow(color: color.opacity(0.9), radius: isSelected ? 10 : 5)
                .overlay(Circle().stroke(.white.opacity(0.8), lineWidth: isSelected ? 2 : 0.5))
            if isPinned {
                Image(systemName: "star.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: 9, y: -9)
            }
        }
        .frame(width: 36, height: 36)
        .contentShape(Circle())
        .animation(.spring(duration: 0.35, bounce: 0.4), value: isSelected)
        .accessibilityElement()
        .accessibilityLabel("\(city.name), \(city.country.name)")
        .accessibilityValue(weather.map { "\(formatTemp($0.temperature)), \($0.condition.label)" } ?? "")
    }
}
