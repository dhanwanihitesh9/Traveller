import SwiftUI

/// Animated level bars that dance while a station plays.
struct EqualizerBars: View {
    let isPlaying: Bool
    var color: Color = Theme.accent
    var bars = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: !isPlaying || reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<bars, id: \.self) { i in
                    let level = isPlaying ? 0.25 + 0.75 * abs(sin(t * (2.2 + Double(i) * 0.9) + Double(i))) : 0.2
                    Capsule().fill(color).frame(width: 3, height: max(3, 16 * level))
                }
            }
            .frame(height: 16, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// The radio for the city you're in: what's on, the dial of local stations, and genre.
struct RadioDeck: View {
    let city: City
    let stations: [Station]
    let isLoading: Bool
    @Binding var genre: String?
    @Environment(AudioPlayer.self) private var player
    @Environment(LibraryStore.self) private var library

    private var isThisCity: Bool { player.station?.cityID == city.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Live local radio", systemImage: "dot.radiowaves.left.and.right")
                    .font(Theme.mono(11)).tracking(2).textCase(.uppercase)
                    .foregroundStyle(Theme.accent)
                Spacer()
                Menu {
                    Button("Any genre") { genre = nil }
                    Divider()
                    ForEach(Cities.genres, id: \.self) { g in Button(g) { genre = g } }
                } label: {
                    Label(genre ?? "Any genre", systemImage: "line.3.horizontal.decrease")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.1), in: .capsule)
                }
                .foregroundStyle(Theme.paper)
            }

            nowPlaying
            transport

            if isLoading && stations.isEmpty {
                HStack(spacing: 10) { ProgressView(); Text("Finding stations in \(city.name)…") }
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            } else if stations.isEmpty {
                Text("No live stations found here yet. Try another genre, or search more than 50,000 stations.")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            } else {
                dial
            }
        }
        .padding(18)
        .background(.black.opacity(0.35), in: .rect(cornerRadius: 26))
        .clipShape(.rect(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.12)))
    }

    private var nowPlaying: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08))
                if let url = (isThisCity ? player.station : stations.first)?.faviconURL {
                    RemoteImage(url: url, maxPixel: 200).clipShape(.rect(cornerRadius: 14))
                } else {
                    Image(systemName: "radio").font(.title2).foregroundStyle(Theme.accent)
                }
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 4) {
                if isThisCity, let station = player.station {
                    Text(station.displayName).font(.headline).lineLimit(1)
                    Group {
                        switch player.state {
                        case .tuning: Text("Tuning in…")
                        case .failed(let message): Text(message)
                        default: Text(player.streamTitle ?? station.detail)
                        }
                    }
                    .font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                    .contentTransition(.opacity)
                } else {
                    Text("Not tuned in").font(.headline)
                    Text("Tap play to hear \(city.name) live").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                }
            }
            .foregroundStyle(Theme.paper)
            Spacer(minLength: 0)
            if isThisCity { EqualizerBars(isPlaying: player.state == .playing) }
        }
    }

    private var transport: some View {
        HStack(spacing: 22) {
            Button { player.skip(-1) } label: { Image(systemName: "backward.fill") }
                .disabled(!isThisCity)
                .accessibilityLabel("Previous station")
            Button {
                if isThisCity { player.togglePlayPause() }
                else if let first = stations.first { player.play(first, queue: stations) }
            } label: {
                Image(systemName: isThisCity && player.isActive ? "pause.fill" : "play.fill")
                    .font(.title2)
                    .frame(width: 60, height: 60)
                    .foregroundStyle(Theme.ink)
                    .background(Theme.accent.gradient, in: .circle)
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(isThisCity && player.isActive ? "Pause" : "Play")
            Button { player.skip(1) } label: { Image(systemName: "forward.fill") }
                .disabled(!isThisCity)
                .accessibilityLabel("Next station")
            Spacer()
            if let station = isThisCity ? player.station : nil {
                Button { library.toggleSave(station) } label: {
                    Image(systemName: library.isSaved(station) ? "star.fill" : "star")
                        .symbolEffect(.bounce, value: library.isSaved(station))
                }
                .accessibilityLabel(library.isSaved(station) ? "Remove from my stations" : "Save to my stations")
            }
        }
        .font(.title3)
        .foregroundStyle(Theme.paper)
        .sensoryFeedback(.impact(weight: .light), trigger: player.station?.id)
    }

    private var dial: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(stations) { station in
                    let active = player.station?.id == station.id
                    Button { player.play(station, queue: stations) } label: {
                        HStack(spacing: 8) {
                            if active { EqualizerBars(isPlaying: player.state == .playing, color: Theme.ink, bars: 3) }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(station.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                                if !station.detail.isEmpty { Text(station.detail).font(.caption2).opacity(0.7).lineLimit(1) }
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .frame(maxWidth: 220, alignment: .leading)
                        .foregroundStyle(active ? Theme.ink : Theme.paper)
                        .background(active ? AnyShapeStyle(Theme.accent.gradient) : AnyShapeStyle(.white.opacity(0.08)), in: .capsule)
                    }
                    .scrollTransition(axis: .horizontal) { content, phase in
                        content.opacity(phase.isIdentity ? 1 : 0.5).scaleEffect(phase.isIdentity ? 1 : 0.92)
                    }
                }
            }
        }
        // Scroll edge to edge inside the card, but never past its edges.
        .contentMargins(.horizontal, 18, for: .scrollContent)
        .padding(.horizontal, -18)
    }
}

/// Floating now-playing bar on the globe.
struct MiniPlayer: View {
    let onOpenCity: (City) -> Void
    @Environment(AudioPlayer.self) private var player

    var body: some View {
        if let station = player.station {
            HStack(spacing: 12) {
                RemoteImage(url: station.faviconURL, maxPixel: 120)
                    .frame(width: 40, height: 40)
                    .clipShape(.rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(station.displayName).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(player.state == .tuning ? "Tuning in…" : (player.streamTitle ?? station.city.map { "Live from \($0.name)" } ?? "Live radio"))
                        .font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
                EqualizerBars(isPlaying: player.state == .playing)
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isActive ? "pause.fill" : "play.fill")
                        .font(.title3).frame(width: 40, height: 40)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(player.isActive ? "Pause" : "Play")
            }
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .floatingGlass(cornerRadius: 22, interactive: true)
            .contentShape(.rect)
            .onTapGesture { if let city = station.city { onOpenCity(city) } }
        }
    }
}
