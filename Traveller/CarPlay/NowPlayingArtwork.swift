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
            draw("NOW ARRIVING", at: CGPoint(x: 36, y: 30), font: mono, color: brass, kern: 2)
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
}
