import CoreLocation
import UIKit

/// Draws the Traveller globe as still images: for CarPlay, where an audio app can't show
/// a live map or custom view but can show any picture, and for the home-screen widget.
/// Everything is drawn on the device from built-in data, so it needs no network.
/// Shared by the app and the widget extension.
enum GlobeRenderer {
    // The app's palette (see Theme), as UIKit colours.
    static let ink = UIColor(red: 0.055, green: 0.055, blue: 0.051, alpha: 1)
    static let paper = UIColor(red: 0.96, green: 0.94, blue: 0.90, alpha: 1)
    static let brass = UIColor(red: 0.961, green: 0.749, blue: 0.420, alpha: 1)
    private static let seaTop = UIColor(red: 0.11, green: 0.16, blue: 0.27, alpha: 1)
    private static let seaBottom = UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1)
    private static let haze = UIColor(red: 0.36, green: 0.48, blue: 0.98, alpha: 1)

    private static let cache = NSCache<NSString, UIImage>()

    // MARK: Public images

    /// A round globe turned to a region, its cities lit. Transparent corners, for image rows.
    static func regionGlobe(_ region: Region, size: CGSize, scale: CGFloat) -> UIImage {
        let key = "region-\(region.rawValue)-\(Int(size.width))x\(Int(size.height))@\(scale)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let cities = Cities.all.filter { Region.of($0) == region }
        let centre = centroid(of: cities.map(\.coordinate))
        let image = render(size: size, scale: scale, opaque: false) { ctx, rect in
            let r = min(rect.width, rect.height) / 2 * 0.9
            drawGlobe(ctx, centre: CGPoint(x: rect.midX, y: rect.midY), radius: r, view: Camera(lat: centre.lat, lon: centre.lon),
                      lit: Set(cities.map(\.id)), marker: nil, from: nil)
        }
        cache.setObject(image, forKey: key)
        return image
    }

    /// A round globe turned to one city with its marker. Placeholder while photos load.
    static func cityGlobe(_ city: City, size: CGSize, scale: CGFloat) -> UIImage {
        let key = "city-\(city.id)-\(Int(size.width))x\(Int(size.height))@\(scale)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image = render(size: size, scale: scale, opaque: false) { ctx, rect in
            let r = min(rect.width, rect.height) / 2 * 0.9
            drawGlobe(ctx, centre: CGPoint(x: rect.midX, y: rect.midY), radius: r, view: Camera(lat: city.latitude, lon: city.longitude),
                      lit: [], marker: city, from: nil)
        }
        cache.setObject(image, forKey: key)
        return image
    }

    // MARK: Drawing

    struct Camera {
        let east: SphereVector, north: SphereVector, toward: SphereVector
        init(lat: Double, lon: Double) {
            let φ = lat * .pi / 180, λ = lon * .pi / 180
            toward = Sphere.unit(lat, lon)
            east = SphereVector(x: -sin(λ), y: cos(λ), z: 0)
            north = SphereVector(x: -sin(φ) * cos(λ), y: -sin(φ) * sin(λ), z: cos(φ))
        }
        /// x right, y up, z towards the viewer; |v| = 1 on the surface.
        func project(_ v: SphereVector) -> SphereVector { SphereVector(x: v.dot(east), y: v.dot(north), z: v.dot(toward)) }
    }

    static func drawGlobe(_ ctx: UIGraphicsImageRendererContext, centre c: CGPoint, radius r: CGFloat, view: Camera,
                                  lit: Set<String>, marker: City?, from origin: City?) {
        let cg = ctx.cgContext
        let space = CGColorSpaceCreateDeviceRGB()
        func screen(_ p: SphereVector) -> CGPoint { CGPoint(x: c.x + CGFloat(p.x) * r, y: c.y - CGFloat(p.y) * r) }

        // Atmosphere: a soft blue halo just outside the limb.
        if let halo = CGGradient(colorsSpace: space, colors: [haze.withAlphaComponent(0.35).cgColor, haze.withAlphaComponent(0).cgColor] as CFArray,
                                 locations: [0, 1]) {
            cg.drawRadialGradient(halo, startCenter: c, startRadius: r * 0.98, endCenter: c, endRadius: r * 1.1, options: [])
        }

        // Sea: lit from the upper left.
        cg.saveGState()
        cg.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        cg.clip()
        if let sea = CGGradient(colorsSpace: space, colors: [seaTop.cgColor, seaBottom.cgColor] as CFArray, locations: [0, 1]) {
            cg.drawRadialGradient(sea, startCenter: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0,
                                  endCenter: c, endRadius: r * 1.05, options: [.drawsAfterEndLocation])
        }

        // Land: dots that fade and shrink towards the limb, so the sphere reads as round.
        let dotBase = r * 0.0135
        for pt in LandDots.points {
            let p = view.project(Sphere.unit(pt.lat, pt.lon))
            guard p.z > 0 else { continue }
            let s = screen(p), d = dotBase * (0.55 + 0.45 * CGFloat(p.z))
            paper.withAlphaComponent(0.18 + 0.52 * CGFloat(p.z)).setFill()
            cg.fillEllipse(in: CGRect(x: s.x - d, y: s.y - d, width: 2 * d, height: 2 * d))
        }

        // Every Traveller city as a faint brass point; the lit ones glow.
        for city in Cities.all where city.id != marker?.id {
            let p = view.project(Sphere.unit(city.latitude, city.longitude))
            guard p.z > 0 else { continue }
            let s = screen(p), on = lit.contains(city.id)
            let d = r * (on ? 0.032 : 0.017)
            if on {
                brass.withAlphaComponent(0.28).setFill()
                cg.fillEllipse(in: CGRect(x: s.x - d * 2, y: s.y - d * 2, width: 4 * d, height: 4 * d))
            }
            brass.withAlphaComponent(on ? 1 : 0.45).setFill()
            cg.fillEllipse(in: CGRect(x: s.x - d, y: s.y - d, width: 2 * d, height: 2 * d))
        }
        cg.restoreGState()

        // The route, lifted off the surface like a flight path. Drawn outside the clip so
        // the arc can rise past the limb.
        if let origin, let marker {
            let a = Sphere.unit(origin.latitude, origin.longitude), b = Sphere.unit(marker.latitude, marker.longitude)
            let ω = acos(max(-1, min(1, a.dot(b))))
            let lift = 0.22 * min(1, ω / 1.2)
            // Bow the route upwards on screen too, so it reads as a flight path even when
            // it crosses the middle of the globe, where height alone doesn't show.
            let pa = view.project(a), pb = view.project(b)
            let chord = max(1e-6, hypot(pb.x - pa.x, pb.y - pa.y))
            var nx = -(pb.y - pa.y) / chord, ny = (pb.x - pa.x) / chord
            if ny < 0 { nx = -nx; ny = -ny }
            let path = UIBezierPath()
            var drawing = false
            let steps = 96
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                var p = view.project(Sphere.slerp(a, b, t).scaled(1 + lift * sin(.pi * t)))
                let visible = p.z > 0 || p.x * p.x + p.y * p.y > 1
                let bow = 0.22 * chord * sin(.pi * t)
                p.x += nx * bow
                p.y += ny * bow
                if visible {
                    drawing ? path.addLine(to: screen(p)) : path.move(to: screen(p))
                    drawing = true
                } else {
                    drawing = false
                }
            }
            path.lineWidth = max(1.5, r * 0.014)
            path.lineCapStyle = .round
            brass.withAlphaComponent(0.25).setStroke()
            path.lineWidth *= 3
            path.stroke()
            path.lineWidth /= 3
            brass.setStroke()
            path.stroke()

            let o = view.project(a)
            if o.z > 0 {
                let s = screen(o), d = r * 0.024
                brass.setStroke()
                let ring = UIBezierPath(ovalIn: CGRect(x: s.x - d, y: s.y - d, width: 2 * d, height: 2 * d))
                ring.lineWidth = max(1, r * 0.01)
                ring.stroke()
            }
        }

        // Destination marker: a brass point with a halo.
        if let marker {
            let p = view.project(Sphere.unit(marker.latitude, marker.longitude))
            if p.z > 0 {
                let s = screen(p)
                for (scale, alpha) in [(4.2, 0.12), (2.6, 0.25), (1.0, 1.0)] as [(CGFloat, CGFloat)] {
                    let d = r * 0.035 * scale
                    brass.withAlphaComponent(alpha).setFill()
                    cg.fillEllipse(in: CGRect(x: s.x - d, y: s.y - d, width: 2 * d, height: 2 * d))
                }
                paper.setFill()
                let d = r * 0.014
                cg.fillEllipse(in: CGRect(x: s.x - d, y: s.y - d, width: 2 * d, height: 2 * d))
            }
        }
    }

    // MARK: Helpers

    static func render(size: CGSize, scale: CGFloat, opaque: Bool,
                               _ body: (UIGraphicsImageRendererContext, CGRect) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            body(ctx, CGRect(origin: .zero, size: size))
        }
    }

    static func draw(_ text: String, at point: CGPoint, font: UIFont, color: UIColor, kern: CGFloat = 0, alignRight: Bool = false) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: kern]
        let s = text as NSString
        let w = s.size(withAttributes: attrs).width
        s.draw(at: CGPoint(x: alignRight ? point.x - w : point.x, y: point.y), withAttributes: attrs)
    }

    private static func centroid(of coords: [CLLocationCoordinate2D]) -> (lat: Double, lon: Double) {
        guard !coords.isEmpty else { return (20, 0) }
        let sum = coords.reduce(SphereVector(x: 0, y: 0, z: 0)) { $0 + Sphere.unit($1.latitude, $1.longitude) }
        return Sphere.latLon(sum)
    }
}

// MARK: - Vector maths on the unit sphere

struct SphereVector {
    var x: Double, y: Double, z: Double
    func dot(_ o: SphereVector) -> Double { x * o.x + y * o.y + z * o.z }
    func scaled(_ k: Double) -> SphereVector { SphereVector(x: x * k, y: y * k, z: z * k) }
    static func + (a: SphereVector, b: SphereVector) -> SphereVector { SphereVector(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
}

enum Sphere {
    /// Earth-centred unit vector for a latitude and longitude in degrees.
    static func unit(_ lat: Double, _ lon: Double) -> SphereVector {
        let φ = lat * .pi / 180, λ = lon * .pi / 180
        return SphereVector(x: cos(φ) * cos(λ), y: cos(φ) * sin(λ), z: sin(φ))
    }

    static func latLon(_ v: SphereVector) -> (lat: Double, lon: Double) {
        let n = sqrt(v.dot(v))
        guard n > 0 else { return (0, 0) }
        return (asin(max(-1, min(1, v.z / n))) * 180 / .pi, atan2(v.y, v.x) * 180 / .pi)
    }

    /// Great-circle interpolation between two unit vectors.
    static func slerp(_ a: SphereVector, _ b: SphereVector, _ t: Double) -> SphereVector {
        let ω = acos(max(-1, min(1, a.dot(b))))
        guard ω > 1e-6 else { return a }
        let s = sin(ω)
        return a.scaled(sin((1 - t) * ω) / s) + b.scaled(sin(t * ω) / s)
    }
}

extension UIFont {
    func withDesign(_ design: UIFontDescriptor.SystemDesign) -> UIFont {
        guard let d = fontDescriptor.withDesign(design) else { return self }
        return UIFont(descriptor: d, size: pointSize)
    }
}
