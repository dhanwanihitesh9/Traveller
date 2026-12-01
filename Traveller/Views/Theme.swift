import SwiftUI

enum Theme {
    static let ink = Color(red: 0.055, green: 0.055, blue: 0.051)        // #0e0e0d, the web concept's theme colour
    static let paper = Color(red: 0.96, green: 0.94, blue: 0.90)
    static let accent = Color(red: 0.961, green: 0.749, blue: 0.420)      // warm brass, "tuning dial"
    static let night = Color(red: 0.36, green: 0.48, blue: 0.98)
    static let rain = Color(red: 0.42, green: 0.78, blue: 0.95)

    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    static func mono(_ size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .monospaced) }

    /// Sky colours for the arrival scene, by weather and time of day.
    static func sky(_ condition: WeatherCondition?) -> [Color] {
        guard let c = condition else { return [ink, Color(white: 0.12), ink] }
        switch (c.atmosphere, c.isDay) {
        case (.clear, true), (.partlyCloudy, true):
            return [Color(red: 0.98, green: 0.62, blue: 0.32), Color(red: 0.36, green: 0.55, blue: 0.86), Color(red: 0.10, green: 0.18, blue: 0.38)]
        case (.clear, false), (.partlyCloudy, false):
            return [Color(red: 0.05, green: 0.06, blue: 0.18), Color(red: 0.16, green: 0.12, blue: 0.36), ink]
        case (.rain, _), (.drizzle, _), (.storm, _):
            return [Color(red: 0.18, green: 0.24, blue: 0.30), Color(red: 0.10, green: 0.16, blue: 0.22), ink]
        case (.snow, _):
            return [Color(red: 0.78, green: 0.84, blue: 0.92), Color(red: 0.42, green: 0.50, blue: 0.62), ink]
        case (.fog, _), (.cloudy, _):
            return [Color(white: 0.45), Color(white: 0.22), ink]
        }
    }
}

extension View {
    /// Liquid Glass for the navigation layer only (bars, floating controls), per Apple's guidance.
    func floatingGlass(cornerRadius: CGFloat? = nil, interactive: Bool = false) -> some View {
        Group {
            if let cornerRadius {
                self.glassEffect(interactive ? .regular.interactive() : .regular, in: .rect(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(interactive ? .regular.interactive() : .regular, in: .capsule)
            }
        }
    }
}

/// Remote image with downsampling and a soft fade-in.
struct RemoteImage: View {
    let url: URL?
    var maxPixel: CGFloat = 1400
    @State private var image: UIImage?

    var body: some View {
        // Take exactly the size offered, and crop the photo to it, so a wide or tall
        // image can never spill outside its card.
        Rectangle().fill(Color.white.opacity(0.06))
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
                }
            }
            .clipped()
            .task(id: url) {
            image = nil
            guard let url else { return }
            let loaded = await ImageLoader.shared.image(url, maxPixel: maxPixel)
            withAnimation(.easeOut(duration: 0.4)) { image = loaded }
        }
    }
}

func formatTemp(_ c: Double) -> String { "\(Int(c.rounded()))°" }

func localTime(_ offset: Int, at date: Date = .now) -> String {
    let f = DateFormatter()
    f.timeZone = TimeZone(secondsFromGMT: offset)
    f.dateFormat = "h:mm a"
    return f.string(from: date)
}
