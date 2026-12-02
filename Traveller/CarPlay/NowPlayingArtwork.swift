import UIKit

/// Now Playing artwork for CarPlay and the Lock Screen: the boarding pass on arrival,
/// then a slow slideshow of city postcards. App target only (uses weather and formatting).
extension GlobeRenderer {
    /// The "boarding pass" for Now Playing: the globe turned to the destination, the route
    /// arcing in from the previous city, and the destination's name.
    static func boardingPass(to city: City, from origin: City?, weather: CurrentWeather?) -> UIImage {
        let side: CGFloat = 600
        return render(size: CGSize(width: side, height: side), scale: 2, opaque: true) { ctx, rect in
            ink.setFill()
            ctx.fill(rect)

            // Turn the globe so both ends of the route show, leaning towards the destination.
            let dest = Sphere.unit(city.latitude, city.longitude)
            var look = dest
            if let origin, origin.id != city.id {
                let mid = Sphere.slerp(Sphere.unit(origin.latitude, origin.longitude), dest, 0.7)
                look = mid
            }
            let (lat, lon) = Sphere.latLon(look)
            let radius = side * 0.3
            drawGlobe(ctx, centre: CGPoint(x: side / 2, y: side * 0.41), radius: radius, view: Camera(lat: lat, lon: lon),
                      lit: [], marker: city, from: origin?.id == city.id ? nil : origin)

            // Top line: a quiet label and the local time.
            let mono = UIFont.monospacedSystemFont(ofSize: 17, weight: .semibold)
            if let weather {
                let time = localTime(weather.utcOffsetSeconds).uppercased()
                draw(time, at: CGPoint(x: side - 36, y: 30), font: mono, color: brass, kern: 2, alignRight: true)
            }

            // Destination name, large, in the app's serif.
            var serif = UIFont.systemFont(ofSize: 58, weight: .semibold).withDesign(.serif)
            while serif.pointSize > 30, (city.name as NSString).size(withAttributes: [.font: serif]).width > side - 72 {
                serif = serif.withSize(serif.pointSize - 2)
            }
            draw(city.name, at: CGPoint(x: 36, y: side - 70 - serif.lineHeight), font: serif, color: paper)
            draw("NOW ARRIVING", at: CGPoint(x: 36, y: side - 70 - serif.lineHeight - 18), font: mono.withSize(14), color: brass, kern: 2)

            var facts = [city.country.name.uppercased()]
            if let weather { facts.append("\(formatTemp(weather.temperature)) \(weather.condition.label.uppercased())") }
            if let origin, origin.id != city.id { facts.append("FROM \(origin.name.uppercased())") }
            let line = facts.joined(separator: "  ·  ")
            var small = UIFont.monospacedSystemFont(ofSize: 15, weight: .medium)
            while small.pointSize > 10, (line as NSString).size(withAttributes: [.font: small, .kern: 1.2]).width > side - 72 {
                small = small.withSize(small.pointSize - 1)
            }
            draw(line, at: CGPoint(x: 36, y: side - 58), font: small, color: paper.withAlphaComponent(0.7), kern: 1.2)
        }
    }

    /// A city photo as a postcard: the photo filling the square, a soft fade at the foot,
    /// the city's name and local time, and a small globe with the city marked.
    static func postcard(_ photo: UIImage, city: City, weather: CurrentWeather?) -> UIImage {
        let side: CGFloat = 600
        return render(size: CGSize(width: side, height: side), scale: 2, opaque: true) { ctx, rect in
            ink.setFill()
            ctx.fill(rect)

            // Photo, cropped to fill.
            let k = max(side / photo.size.width, side / photo.size.height)
            let w = photo.size.width * k, h = photo.size.height * k
            photo.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))

            // Fade to ink at the bottom so the words read on any photo.
            let cg = ctx.cgContext
            if let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                     colors: [ink.withAlphaComponent(0).cgColor, ink.withAlphaComponent(0.85).cgColor] as CFArray,
                                     locations: [0, 1]) {
                cg.drawLinearGradient(fade, start: CGPoint(x: 0, y: side * 0.5), end: CGPoint(x: 0, y: side), options: [])
            }

            // A small globe, top right, with the city marked.
            let g: CGFloat = 112
            let globe = cityGlobe(city, size: CGSize(width: g, height: g), scale: 2)
            globe.draw(in: CGRect(x: side - g - 24, y: 24, width: g, height: g))

            var serif = UIFont.systemFont(ofSize: 54, weight: .semibold).withDesign(.serif)
            while serif.pointSize > 30, (city.name as NSString).size(withAttributes: [.font: serif]).width > side - 72 {
                serif = serif.withSize(serif.pointSize - 2)
            }
            draw(city.name, at: CGPoint(x: 36, y: side - 66 - serif.lineHeight), font: serif, color: paper)

            var facts = [city.country.name.uppercased()]
            if let weather {
                facts.append(localTime(weather.utcOffsetSeconds).uppercased())
                facts.append("\(formatTemp(weather.temperature)) \(weather.condition.label.uppercased())")
            }
            draw(facts.joined(separator: "  ·  "), at: CGPoint(x: 36, y: side - 56),
                 font: UIFont.monospacedSystemFont(ofSize: 15, weight: .medium), color: paper.withAlphaComponent(0.85), kern: 1.2)
        }
    }

    /// Puts the station's logo on the artwork as a clear badge, top left, so you always see
    /// which station is on while the city photos change behind it. Without a logo, the
    /// station's name goes in a pill instead.
    static func withStationBadge(_ base: UIImage, logo: UIImage?, name: String) -> UIImage {
        let side = base.size.width
        return render(size: base.size, scale: base.scale, opaque: true) { ctx, _ in
            base.draw(at: .zero)
            let cg = ctx.cgContext
            let inset: CGFloat = 28
            if let logo {
                let tile = CGRect(x: inset, y: inset, width: side * 0.2, height: side * 0.2)
                cg.saveGState()
                cg.setShadow(offset: CGSize(width: 0, height: 4), blur: 14, color: UIColor.black.withAlphaComponent(0.45).cgColor)
                UIColor.white.setFill()
                UIBezierPath(roundedRect: tile, cornerRadius: tile.width * 0.22).fill()
                cg.restoreGState()
                let box = tile.insetBy(dx: tile.width * 0.1, dy: tile.height * 0.1)
                let k = min(box.width / logo.size.width, box.height / logo.size.height)
                let w = logo.size.width * k, h = logo.size.height * k
                cg.saveGState()
                UIBezierPath(roundedRect: tile, cornerRadius: tile.width * 0.22).addClip()
                logo.draw(in: CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
                cg.restoreGState()
            } else {
                var text = name.uppercased()
                if text.count > 26 { text = String(text.prefix(25)) + "…" }
                let font = UIFont.monospacedSystemFont(ofSize: 15, weight: .semibold)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .kern: 1.2]
                let size = (text as NSString).size(withAttributes: attrs)
                let pill = CGRect(x: inset, y: inset, width: size.width + 28, height: size.height + 14)
                ink.withAlphaComponent(0.75).setFill()
                UIBezierPath(roundedRect: pill, cornerRadius: pill.height / 2).fill()
                draw(text, at: CGPoint(x: pill.minX + 14, y: pill.minY + 7), font: font, color: brass, kern: 1.2)
            }
        }
    }
}
