import AppKit
import Core

/// Invented trips, for trying the app without touching a photo library.
enum Demo {
    static func make() -> ([Sighting], [Cell: Place]) {
        let london = (51.5074, -0.1278, "GB", "London", "Europe/London", "England", "London")
        let york = (53.9600, -1.0873, "GB", "York", "Europe/London", "England", "York")
        let skye = (57.4125, -6.1964, "GB", "Portree", "Europe/London", "Scotland", "Highland")
        let lisbon = (38.7223, -9.1393, "PT", "Lisbon", "Europe/Lisbon", "Lisboa", "Lisbon")
        let denver = (39.7392, -104.9903, "US", "Denver", "America/Denver", "Colorado", "Denver County")
        let moab = (38.5733, -109.5498, "US", "Moab", "America/Denver", "Utah", "Grand County")
        let tokyo = (35.6762, 139.6503, "JP", "Tokyo", "Asia/Tokyo", "Tokyo", "Suginami")
        let rome = (41.9028, 12.4964, "IT", "Rome", "Europe/Rome", "Lazio", "Rome")
        let trips = [(2300, 2288, rome), (2280, 1900, denver), (1890, 1871, skye), (1865, 1400, denver),
                     (1390, 1379, moab), (1370, 800, denver), (790, 775, skye), (770, 366, denver),
                     (364, 340, denver), (338, 301, london), (299, 290, lisbon), (288, 240, denver),
                     (238, 226, york), (224, 215, skye), (213, 160, denver), (158, 146, tokyo), (144, 112, denver),
                     (110, 98, rome), (96, 90, denver), (88, 61, london), (59, 21, lisbon), (19, 1, denver)]
        var shots: [Sighting] = []
        var places: [Cell: Place] = [:]
        let noon = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now)!
        for (from, to, p) in trips {
            places[Cell(latitude: p.0, longitude: p.1)] = Place(country: p.2, state: p.5, county: p.6, city: p.3, timeZone: p.4)
            for ago in to...from where ago == to || ago == from || (ago * 7919) % 10 < 6 {
                for n in 0...(2 + (ago * 31) % 6) {
                    shots.append(Sighting(id: "demo-\(p.3)-\(ago)-\(n)",
                                          date: noon.addingTimeInterval(Double(-ago) * 86400 + Double(n) * 420),
                                          latitude: p.0, longitude: p.1))
                }
            }
        }
        // A photo someone else took, to show the impossible-travel flag.
        shots.append(Sighting(id: "demo-Tokyo-friend", date: noon.addingTimeInterval(-70 * 86400 + 1800),
                              latitude: tokyo.0, longitude: tokyo.1))
        return (shots, places)
    }

    /// A drawn stand-in, so the photo views can be tried with sample data. Each place has its own scenery.
    @MainActor static func picture(_ id: String) -> NSImage {
        var seed = id.unicodeScalars.reduce(UInt64(7)) { ($0 &* 31 &+ UInt64($1.value)) & 0xFFFF_FFFF }
        func random(_ low: Double, _ high: Double) -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let mixed = (seed ^ (seed >> 29)) &* 0xBF58_476D_1CE4_E5B9
            return low + (high - low) * Double(mixed >> 48) / 65535
        }
        func color(_ hex: Int, _ shade: Double = 0) -> NSColor {
            NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
                .blended(withFraction: shade, of: .black) ?? .gray
        }
        _ = (random(0, 1), random(0, 1))
        // Sky from top to horizon, then the haze that far-off things fade into.
        let skies = [(0x3F87C9, 0xCFE6F2), (0x5B9BD0, 0xF3E3C8), (0x4A5A94, 0xF6A56B), (0x2F6FB3, 0xA9D3EC), (0x6C6FA8, 0xF7C3A6)]
        let sky = skies[Int(random(0, 4.99))]
        let place = id.split(separator: "-").dropFirst().first.map(String.init) ?? ""
        let sun = NSPoint(x: random(200, 1000), y: random(560, 780)), sunSize = random(60, 110)
        /// Shapes along the horizon, from the back to the front.
        var layers: [(NSBezierPath, NSColor)] = []
        func hills(_ hex: Int, base: Double, height: Double, rough: Bool, shade: Double = 0) {
            let path = NSBezierPath()
            path.move(to: .zero)
            var x = -80.0, last = NSPoint(x: -80, y: base)
            path.line(to: last)
            while x < 1280 {
                x += random(110, 240)
                let next = NSPoint(x: x, y: base + random(0, height))
                if rough { path.line(to: next) } else {
                    let middle = (last.x + next.x) / 2
                    path.curve(to: next, controlPoint1: NSPoint(x: middle, y: last.y), controlPoint2: NSPoint(x: middle, y: next.y))
                }
                last = next
            }
            path.line(to: NSPoint(x: 1300, y: 0))
            path.close()
            layers.append((path, color(hex, shade)))
        }
        func buildings(_ hex: Int, base: Double, height: ClosedRange<Double>, width: ClosedRange<Double>, roofs: Bool, shade: Double = 0) {
            let path = NSBezierPath()
            var x = -20.0
            while x < 1220 {
                let w = random(width.lowerBound, width.upperBound), h = base + random(height.lowerBound, height.upperBound)
                path.appendRect(NSRect(x: x, y: 0, width: w + 1, height: h))
                if roofs {
                    path.move(to: NSPoint(x: x, y: h))
                    path.line(to: NSPoint(x: x + w / 2, y: h + w * 0.4))
                    path.line(to: NSPoint(x: x + w, y: h))
                    path.close()
                }
                x += w
            }
            layers.append((path, color(hex, shade)))
        }
        func ground(_ hex: Int, _ height: Double) {
            layers.append((NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1200, height: height)), color(hex)))
        }
        switch place {
        case "Denver":
            hills(0x8FA6C4, base: 330, height: 230, rough: true)
            hills(0x5F7BA0, base: 250, height: 170, rough: true)
            hills(0x3F6B4F, base: 150, height: 90, rough: false)
            hills(0x2C4F3A, base: 60, height: 70, rough: false)
        case "Moab":
            hills(0xD98B5F, base: 300, height: 60, rough: false)
            buildings(0xB9562F, base: 150, height: 40...260, width: 120...260, roofs: false)
            hills(0x8A3D22, base: 70, height: 60, rough: false)
        case "Portree":
            hills(0x7F9BA8, base: 340, height: 180, rough: false)
            hills(0x567A5B, base: 260, height: 120, rough: false)
            ground(0x4F86A0, 230)
            hills(0x35523B, base: 20, height: 90, rough: false)
        case "Lisbon":
            buildings(0xF0D9B0, base: 300, height: 60...190, width: 80...150, roofs: true)
            buildings(0xD9774F, base: 200, height: 30...130, width: 90...170, roofs: true)
            ground(0x3D8FB0, 180)
        case "Rome":
            buildings(0xD9A878, base: 260, height: 80...220, width: 110...200, roofs: false)
            buildings(0xB06B45, base: 160, height: 40...130, width: 90...160, roofs: true)
            hills(0x4B6B3C, base: 40, height: 100, rough: false)
        case "Tokyo":
            buildings(0x93A3C2, base: 240, height: 120...420, width: 50...110, roofs: false)
            buildings(0x5C6C94, base: 140, height: 80...320, width: 60...130, roofs: false)
            buildings(0x2F3A5C, base: 40, height: 40...170, width: 80...150, roofs: false)
        default:
            buildings(0xA8AFBF, base: 250, height: 70...280, width: 70...140, roofs: false)
            buildings(0x8C5A48, base: 180, height: 40...120, width: 80...130, roofs: true)
            ground(0x5E8296, 150)
        }
        let shapes = layers
        return NSImage(size: NSSize(width: 1200, height: 900), flipped: false) { box in
            NSGradient(starting: color(sky.0), ending: color(sky.1))?.draw(in: box, angle: -90)
            NSColor(white: 1, alpha: 0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: sun.x, y: sun.y, width: sunSize, height: sunSize)).fill()
            for (n, (path, tint)) in shapes.enumerated() {
                let haze = 0.35 * Double(shapes.count - 1 - n) / Double(max(shapes.count - 1, 1))
                (tint.blended(withFraction: haze, of: color(sky.1)) ?? tint).setFill()
                path.fill()
            }
            return true
        }
    }
}
