import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AudioPlayer.self) private var player
    @Environment(\.scenePhase) private var scenePhase

    @State private var selection: String?
    @State private var isSpinning = true
    @State private var flightTrigger = 0
    @State private var flightTarget: City?
    @State private var showSearch = false
    @State private var showLibrary = false
    @Namespace private var arrivalNS

    private var selectedCity: City? { selection.flatMap(Cities.byID) }

    var body: some View {
        @Bindable var model = model
        ZStack(alignment: .bottom) {
            GlobeView(selection: $selection, isSpinning: $isSpinning,
                      flightTrigger: flightTrigger, flightTarget: flightTarget)

            // Vignette keeps the floating controls legible over bright imagery.
            LinearGradient(colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                header
                Spacer()
                if let city = selectedCity {
                    CityPreviewCard(city: city, weather: model.weather[city.id]) {
                        arrive(city)
                    } onClose: {
                        withAnimation(.snappy) { selection = nil }
                    }
                    .matchedTransitionSource(id: city.id, in: arrivalNS)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                controls
            }
        }
        .background(Theme.ink)
        .onChange(of: selection) { _, id in
            guard let city = id.flatMap(Cities.byID) else { return }
            fly(to: city)
        }
        .fullScreenCover(item: $model.arrival) { city in
            ArrivalView(startCity: city)
                .navigationTransition(.zoom(sourceID: city.id, in: arrivalNS))
        }
        .sheet(isPresented: $showSearch) {
            SearchView { city in showSearch = false; select(city) }
                .presentationDetents([.medium, .large])
                .presentationBackground(.thinMaterial)
        }
        .sheet(isPresented: $showLibrary) {
            LibraryView { city in showLibrary = false; select(city) }
                .presentationDetents([.medium, .large])
                .presentationBackground(.thinMaterial)
        }
        .task { await model.refreshWeather() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refreshWeather() } }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Traveller")
                    .font(Theme.mono(12)).tracking(3).textCase(.uppercase)
                    .foregroundStyle(Theme.accent)
                Text("Go anywhere.")
                    .font(Theme.display(34))
                    .foregroundStyle(Theme.paper)
                Group {
                    if model.isLoadingWeather && model.weather.isEmpty {
                        Text("Checking the weather in \(Cities.all.count) cities…")
                    } else {
                        Text(model.filter == .all ? "Tap a light to arrive. \(Cities.all.count) cities, live." :
                                "\(model.visibleCities.count) cities \(model.filter.rawValue.lowercased())")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))
                .contentTransition(.opacity)
            }
            Spacer()
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { showSearch = true } label: { Image(systemName: "magnifyingglass").frame(width: 44, height: 44) }
                        .floatingGlass(interactive: true)
                        .accessibilityLabel("Search stations")
                    Button { showLibrary = true } label: { Image(systemName: "star").frame(width: 44, height: 44) }
                        .floatingGlass(interactive: true)
                        .accessibilityLabel("My places and stations")
                }
            }
            .foregroundStyle(Theme.paper)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var controls: some View {
        @Bindable var model = model
        return VStack(spacing: 10) {
            if player.station != nil {
                MiniPlayer { city in model.arrive(at: city) }
                    .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(CityFilter.allCases) { f in
                            Button {
                                withAnimation(.snappy) { model.filter = f; selection = nil }
                            } label: {
                                Label(f.rawValue, systemImage: f.symbol)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                            }
                            .foregroundStyle(model.filter == f ? Theme.ink : Theme.paper)
                            .glassEffect(model.filter == f ? .regular.tint(Theme.accent).interactive() : .regular.interactive(), in: .capsule)
                        }
                        Button { select(model.surpriseMe()) } label: {
                            Label("Surprise me", systemImage: "dice.fill")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                        .foregroundStyle(Theme.paper)
                        .floatingGlass(interactive: true)

                        Menu {
                            Button("Any genre") { model.genre = nil }
                            Divider()
                            ForEach(Cities.genres, id: \.self) { g in Button(g) { model.genre = g } }
                        } label: {
                            Label(model.genre ?? "Any genre", systemImage: "music.note")
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                        .foregroundStyle(Theme.paper)
                        .floatingGlass(interactive: true)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .scrollClipDisabled()
        }
        .padding(.bottom, 8)
    }

    // MARK: Actions

    private func select(_ city: City) {
        withAnimation(.snappy) { selection = city.id }
    }

    private func fly(to city: City) {
        isSpinning = false
        flightTarget = city
        flightTrigger += 1
    }

    private func arrive(_ city: City) {
        model.arrive(at: city)
    }
}

/// Appears when a city is tapped on the globe: a postcard with the weather and local time.
struct CityPreviewCard: View {
    let city: City
    let weather: CurrentWeather?
    let onArrive: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(city.subtitle).font(.caption).foregroundStyle(.white.opacity(0.75))
                Text(city.name).font(Theme.display(28)).foregroundStyle(Theme.paper)
                if let w = weather {
                    HStack(spacing: 6) {
                        Image(systemName: w.condition.symbol).symbolRenderingMode(.multicolor)
                        Text("\(formatTemp(w.temperature)) · \(w.condition.label)")
                        Text("·")
                        TimelineView(.everyMinute) { ctx in Text(localTime(w.utcOffsetSeconds, at: ctx.date)) }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                }
                if let trip = city.trip {
                    Label(trip, systemImage: "airplane")
                        .font(.caption2).foregroundStyle(Theme.accent).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button(action: onArrive) {
                VStack(spacing: 2) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.title2)
                    Text("Arrive").font(.caption.weight(.semibold))
                }
                .frame(width: 72, height: 72)
                .foregroundStyle(Theme.ink)
                .background(Theme.accent.gradient, in: .circle)
            }
            .accessibilityLabel("Arrive in \(city.name) and tune in")
        }
        .padding(16)
        .floatingGlass(cornerRadius: 28)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) { Image(systemName: "xmark").font(.caption.bold()).padding(8) }
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityLabel("Close")
        }
    }
}
