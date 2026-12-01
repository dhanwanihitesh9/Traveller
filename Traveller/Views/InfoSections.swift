import SwiftUI

/// Content-layer card (plain fill, not glass: glass is reserved for floating controls).
struct InfoCard<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol)
                .font(Theme.mono(11)).tracking(2).textCase(.uppercase)
                .foregroundStyle(Theme.accent)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.black.opacity(0.35), in: .rect(cornerRadius: 26))
        .clipShape(.rect(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.12)))
        .foregroundStyle(Theme.paper)
    }
}

// MARK: Weather

struct WeatherCard: View {
    let forecast: CityForecast?

    var body: some View {
        InfoCard(title: "Weather right now", symbol: "thermometer.sun") {
            if let f = forecast {
                let c = f.current
                HStack(alignment: .center, spacing: 16) {
                    Image(systemName: c.condition.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 46))
                        .symbolEffect(.breathe, options: .repeating)
                    VStack(alignment: .leading) {
                        Text(formatTemp(c.temperature)).font(Theme.display(44))
                            .contentTransition(.numericText())
                        Text(c.condition.label).font(.subheadline).opacity(0.8)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        stat("Feels", formatTemp(c.feelsLike))
                        stat("Humidity", "\(Int(c.humidity))%")
                        stat("Wind", "\(Int(c.wind.rounded())) km/h")
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(f.hourly) { h in
                            VStack(spacing: 6) {
                                Text(hourLabel(h.date, offset: c.utcOffsetSeconds)).font(.caption2).opacity(0.7)
                                Image(systemName: h.condition.symbol).symbolRenderingMode(.multicolor)
                                Text(formatTemp(h.temperature)).font(.caption.weight(.semibold))
                            }
                        }
                    }
                }
                Divider().overlay(.white.opacity(0.15))
                VStack(spacing: 8) {
                    ForEach(f.daily) { d in
                        HStack {
                            Text(dayLabel(d.date)).frame(width: 46, alignment: .leading)
                            Image(systemName: d.condition.symbol).symbolRenderingMode(.multicolor).frame(width: 28)
                            Text(formatTemp(d.low)).opacity(0.6).frame(width: 36)
                            TempBar(low: d.low, high: d.high, range: dailyRange(f.daily))
                            Text(formatTemp(d.high)).frame(width: 36)
                        }
                        .font(.subheadline)
                    }
                }
                if let today = f.daily.first {
                    HStack {
                        Label("Sunrise \(today.sunrise)", systemImage: "sunrise.fill")
                        Spacer()
                        Label("Sunset \(today.sunset)", systemImage: "sunset.fill")
                        Spacer()
                        Label("UV \(Int(today.uvIndex.rounded()))", systemImage: "sun.max.trianglebadge.exclamationmark")
                    }
                    .font(.caption).symbolRenderingMode(.multicolor).opacity(0.85)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
    }

    private func stat(_ k: String, _ v: String) -> some View {
        HStack(spacing: 6) { Text(k).opacity(0.6); Text(v).fontWeight(.semibold) }.font(.caption)
    }
    private func hourLabel(_ d: Date, offset: Int) -> String {
        let f = DateFormatter(); f.timeZone = TimeZone(secondsFromGMT: offset); f.dateFormat = "ha"; return f.string(from: d)
    }
    private func dayLabel(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "EEE"; return f.string(from: d)
    }
    private func dailyRange(_ days: [DailyForecast]) -> ClosedRange<Double> {
        let lo = days.map(\.low).min() ?? 0, hi = days.map(\.high).max() ?? 1
        return lo...max(hi, lo + 1)
    }
}

private struct TempBar: View {
    let low: Double, high: Double
    let range: ClosedRange<Double>
    var body: some View {
        GeometryReader { geo in
            let span = range.upperBound - range.lowerBound
            let x0 = (low - range.lowerBound) / span * geo.size.width
            let x1 = (high - range.lowerBound) / span * geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.1))
                Capsule().fill(LinearGradient(colors: [Theme.rain, Theme.accent], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, x1 - x0)).offset(x: x0)
            }
        }
        .frame(height: 5)
    }
}

// MARK: Photos (sights, food)

struct PhotoCarousel: View {
    let title: String
    let symbol: String
    var intro: String? = nil
    let photos: [PlacePhoto]
    var isLoading = false
    let onOpen: (Int) -> Void

    var body: some View {
        InfoCard(title: title, symbol: symbol) {
            if let intro, !intro.isEmpty {
                Text(intro).font(.subheadline).opacity(0.85).lineLimit(5)
            }
            if photos.isEmpty {
                if isLoading { ProgressView().frame(maxWidth: .infinity) }
                else { Text("Nothing to show here yet.").font(.subheadline).opacity(0.6) }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                            Button { onOpen(i) } label: {
                                ZStack(alignment: .bottomLeading) {
                                    RemoteImage(url: photo.url, maxPixel: 900)
                                        .frame(width: 240, height: 300)
                                        .scrollTransition(axis: .horizontal) { content, phase in
                                            content.offset(x: phase.value * -30)   // parallax drift
                                        }
                                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(photo.title).font(.headline).lineLimit(2)
                                        if let caption = photo.caption { Text(caption).font(.caption).opacity(0.8).lineLimit(2) }
                                    }
                                    .padding(12)
                                    .scrollTransition { content, phase in content.opacity(phase.isIdentity ? 1 : 0) }
                                }
                                .frame(width: 240, height: 300)
                                .clipShape(.rect(cornerRadius: 20))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .scrollTransition(axis: .horizontal) { content, phase in
                                content.scaleEffect(phase.isIdentity ? 1 : 0.9).rotation3DEffect(.degrees(phase.value * -8), axis: (0, 1, 0))
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                // Scroll edge to edge inside the card, but never past its edges.
                .contentMargins(.horizontal, 18, for: .scrollContent)
                .padding(.horizontal, -18)
            }
        }
    }
}

/// Full-screen swipeable viewer for any photo set.
struct PhotoViewer: View {
    let photos: [PlacePhoto]
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { i, photo in
                    VStack(spacing: 16) {
                        Spacer()
                        RemoteImage(url: photo.url, maxPixel: 2400)
                            .aspectRatio(contentMode: .fit)
                            .scaleEffect(zoom)
                            .gesture(MagnifyGesture().onChanged { zoom = max(1, $0.magnification) }.onEnded { _ in withAnimation(.spring) { zoom = 1 } })
                        VStack(spacing: 4) {
                            Text(photo.title).font(Theme.display(22))
                            if let caption = photo.caption { Text(caption).font(.subheadline).opacity(0.75) }
                            PhotoCreditLine(file: photo.file)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .automatic))
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                .floatingGlass(interactive: true)
                .padding()
                .accessibilityLabel("Close")
        }
    }
}

/// "Photo: author · licence", linking to the file's page. Wikimedia photos are CC BY / CC BY-SA,
/// which require the author and licence to be shown with the photo.
struct PhotoCreditLine: View {
    let file: String?
    @State private var credit: PhotoCredit?

    var body: some View {
        Group {
            if let credit, !credit.line.isEmpty {
                if let page = credit.page {
                    Link("Photo: \(credit.line)", destination: page)
                } else {
                    Text("Photo: \(credit.line)")
                }
            } else {
                Text("Photo: Wikimedia Commons")
            }
        }
        .font(.caption2)
        .lineLimit(2)
        .opacity(0.6)
        .task(id: file) {
            guard let file else { return }
            credit = await PlaceService.shared.credit(file: file)
        }
    }
}

// MARK: Flora & fauna

struct NatureSection: View {
    let species: [Species]
    var isLoading = false
    @State private var kingdom: Species.Kingdom = .fauna
    @State private var focused: Species?

    private var shown: [Species] { species.filter { $0.kingdom == kingdom }.prefix(12).map { $0 } }

    var body: some View {
        InfoCard(title: "Flora & fauna spotted nearby", symbol: "leaf") {
            Picker("Kingdom", selection: $kingdom) {
                Text("Fauna").tag(Species.Kingdom.fauna)
                Text("Flora").tag(Species.Kingdom.flora)
            }
            .pickerStyle(.segmented)

            if shown.isEmpty {
                if isLoading { ProgressView().frame(maxWidth: .infinity) }
                else { Text("No recent sightings recorded here.").font(.subheadline).opacity(0.6) }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(shown) { s in
                            Button { focused = s } label: {
                                ZStack(alignment: .bottomLeading) {
                                    RemoteImage(url: s.photo, maxPixel: 600)
                                        .frame(width: 160, height: 200)
                                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Image(systemName: s.symbol).font(.caption)
                                        Text(s.commonName).font(.subheadline.weight(.semibold)).lineLimit(2)
                                        Text(s.scientificName).font(.caption2.italic()).opacity(0.75).lineLimit(1)
                                    }
                                    .padding(10)
                                }
                                .frame(width: 160, height: 200)
                                .clipShape(.rect(cornerRadius: 18))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                            .scrollTransition(axis: .horizontal) { content, phase in
                                content.scaleEffect(phase.isIdentity ? 1 : 0.92).opacity(phase.isIdentity ? 1 : 0.7)
                            }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .contentMargins(.horizontal, 18, for: .scrollContent)
                .padding(.horizontal, -18)
                .id(kingdom)
                .animation(.snappy, value: kingdom)
            }
            Text("Research-grade sightings within 30 km, from iNaturalist.").font(.caption2).opacity(0.5)
        }
        .sheet(item: $focused) { s in
            VStack(spacing: 14) {
                RemoteImage(url: s.photo, maxPixel: 1200)
                    .frame(height: 280).clipShape(.rect(cornerRadius: 24))
                Text(s.commonName).font(Theme.display(26))
                Text(s.scientificName).font(.subheadline.italic()).opacity(0.7)
                Label("\(s.sightings) sightings nearby", systemImage: "binoculars.fill").font(.subheadline)
                if let credit = s.photoCredit {
                    Text("Photo: \(credit) · iNaturalist").font(.caption2).opacity(0.6).multilineTextAlignment(.center)
                }
                Spacer()
            }
            .padding(24)
            .presentationDetents([.medium])
            .presentationBackground(.thinMaterial)
        }
    }
}

// MARK: Money

struct MoneyCard: View {
    let city: City
    @Environment(LibraryStore.self) private var library
    @State private var rate: Double?
    @State private var amount: Double = 100

    private let homeChoices = ["USD", "EUR", "GBP", "AED", "INR", "JPY", "AUD", "CAD", "SGD", "CHF"]

    var body: some View {
        @Bindable var library = library
        let local = city.country.currency
        InfoCard(title: "What your money is worth", symbol: "banknote") {
            if let rate {
                HStack(alignment: .firstTextBaseline) {
                    Text(amount, format: .currency(code: library.homeCurrency).precision(.fractionLength(0)))
                        .font(Theme.display(26))
                    Image(systemName: "arrow.right").opacity(0.6)
                    Text(amount * rate, format: .currency(code: local).precision(.fractionLength(0)))
                        .font(Theme.display(26)).foregroundStyle(Theme.accent)
                        .contentTransition(.numericText(value: amount * rate))
                }
                .minimumScaleFactor(0.6).lineLimit(1)
                Slider(value: $amount.animation(.snappy), in: 1...1000, step: 1)
                HStack {
                    Text("1 \(library.homeCurrency) = \(rate, format: .number.precision(.fractionLength(rate < 10 ? 3 : 1))) \(local)")
                        .font(.caption).opacity(0.7)
                    Spacer()
                    Picker("Home currency", selection: $library.homeCurrency) {
                        ForEach(Array(Set(homeChoices + [library.homeCurrency])).sorted(), id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            } else {
                Text("Local currency: \(local)").font(.subheadline).opacity(0.8)
            }
        }
        .task(id: "\(library.homeCurrency)-\(local)") {
            rate = try? await PlaceService.shared.rate(from: library.homeCurrency, to: local)
        }
    }
}
