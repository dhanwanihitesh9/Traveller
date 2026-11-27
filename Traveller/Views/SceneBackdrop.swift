import SwiftUI

/// The "you are here" scene: a slow Ken Burns slideshow of the city's photos,
/// washed with the colour of its sky right now.
struct SceneBackdrop: View {
    let photos: [PlacePhoto]
    let fallback: URL?
    let condition: WeatherCondition?
    var blur: CGFloat = 0
    @Binding var index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var urls: [URL] {
        let list = photos.map(\.url)
        if list.isEmpty, let fallback { return [fallback] }
        return list
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                MeshGradient(width: 3, height: 3, points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5], [0.5, 0.45], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1],
                ], colors: meshColors)
                .animation(.easeInOut(duration: 1.2), value: condition)

                if !urls.isEmpty {
                    let current = urls[index % urls.count]
                    KenBurnsImage(url: current, size: geo.size, seed: index, still: reduceMotion)
                        .id(current)
                        .transition(.opacity.animation(.easeInOut(duration: 1.2)))
                        .blendMode(.normal)
                }

                // Sky wash + legibility gradient
                LinearGradient(colors: Theme.sky(condition).map { $0.opacity(0.35) }, startPoint: .top, endPoint: .bottom)
                    .blendMode(.softLight)
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.45), location: 0),
                    .init(color: .clear, location: 0.25),
                    .init(color: .black.opacity(0.25), location: 0.55),
                    .init(color: Theme.ink.opacity(0.95), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .blur(radius: blur)
        }
        .ignoresSafeArea()
        .task(id: urls.count) {
            guard urls.count > 1, !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                withAnimation(.easeInOut(duration: 1.2)) { index += 1 }
            }
        }
    }

    private var meshColors: [Color] {
        let sky = Theme.sky(condition)
        return [sky[0], sky[0], sky[1], sky[1], sky[1], sky[2], sky[2], sky[2], Theme.ink]
    }
}

private struct KenBurnsImage: View {
    let url: URL
    let size: CGSize
    let seed: Int
    let still: Bool
    @State private var zoomed = false

    var body: some View {
        RemoteImage(url: url, maxPixel: 2000)
            .frame(width: size.width, height: size.height)
            .scaleEffect(zoomed ? 1.18 : 1.02, anchor: seed.isMultiple(of: 2) ? .topLeading : .bottomTrailing)
            .clipped()
            .onAppear {
                guard !still else { return }
                withAnimation(.linear(duration: 14)) { zoomed = true }
            }
    }
}

/// Live weather in the scene: rain streaks, snowfall, twinkling stars, drifting fog, lightning.
struct WeatherParticles: View {
    let condition: WeatherCondition?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let condition, !reduceMotion {
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    switch condition.atmosphere {
                    case .rain, .drizzle, .storm:
                        drawRain(ctx, size, t, heavy: condition.atmosphere != .drizzle)
                        if condition.atmosphere == .storm { drawLightning(ctx, size, t) }
                    case .snow:
                        drawSnow(ctx, size, t)
                    case .fog, .cloudy:
                        drawFog(ctx, size, t)
                    case .clear, .partlyCloudy:
                        if !condition.isDay { drawStars(ctx, size, t) } else { drawSunGlow(ctx, size, t) }
                    }
                }
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
    }

    // Deterministic pseudo-random so particles don't jump between frames.
    private func rnd(_ i: Int, _ salt: Double) -> Double {
        let x = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return x - floor(x)
    }

    private func drawRain(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, heavy: Bool) {
        let count = heavy ? 140 : 60
        var path = Path()
        for i in 0..<count {
            let speed = 700 + rnd(i, 1) * 500
            let x = rnd(i, 2) * (size.width + 80) - 40
            let y = (rnd(i, 3) * size.height + t * speed).truncatingRemainder(dividingBy: size.height + 40) - 20
            let len = heavy ? 18 + rnd(i, 4) * 14 : 10
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - len * 0.18, y: y + len))
        }
        ctx.stroke(path, with: .color(.white.opacity(heavy ? 0.35 : 0.22)), lineWidth: 1)
    }

    private func drawSnow(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<110 {
            let r = 1.5 + rnd(i, 1) * 3
            let fall = 30 + rnd(i, 2) * 50
            let y = (rnd(i, 3) * size.height + t * fall).truncatingRemainder(dividingBy: size.height + 10)
            let x = rnd(i, 4) * size.width + sin(t * (0.6 + rnd(i, 5)) + Double(i)) * 18
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(0.75)))
        }
    }

    private func drawStars(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<90 {
            let x = rnd(i, 1) * size.width
            let y = rnd(i, 2) * size.height * 0.45
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * (0.8 + rnd(i, 3) * 2) + Double(i)))
            let r = 0.8 + rnd(i, 4) * 1.6
            ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(twinkle * 0.9)))
        }
    }

    private func drawFog(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        var c = ctx
        c.addFilter(.blur(radius: 40))
        for i in 0..<5 {
            let w = size.width * (0.9 + rnd(i, 1))
            let x = (t * (8 + rnd(i, 2) * 10) + rnd(i, 3) * size.width).truncatingRemainder(dividingBy: size.width + w) - w
            let y = size.height * (0.15 + 0.15 * Double(i))
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: w, height: 120)), with: .color(.white.opacity(0.10)))
        }
    }

    private func drawSunGlow(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        let pulse = 0.85 + 0.15 * sin(t * 0.5)
        let center = CGPoint(x: size.width * 0.82, y: size.height * 0.08)
        let rect = CGRect(x: center.x - 220 * pulse, y: center.y - 220 * pulse, width: 440 * pulse, height: 440 * pulse)
        ctx.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [Theme.accent.opacity(0.45), .clear]), center: center, startRadius: 0, endRadius: 220 * pulse))
    }

    private func drawLightning(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        let cycle = t.truncatingRemainder(dividingBy: 7)
        guard cycle < 0.12 || (cycle > 0.2 && cycle < 0.26) else { return }
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.18)))
    }
}
