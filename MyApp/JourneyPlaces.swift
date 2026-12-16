import Foundation

/// A coarse, offline locality lookup. The app never needs a street address for a title.
nonisolated enum JourneyPlaces {
    private struct Place: Sendable {
        let lat: Double
        let lon: Double
        let radius: Double
        let name: String
    }

    private static func key(_ latitude: Int, _ longitude: Int) -> Int {
        latitude * 360 + (longitude + 540) % 360
    }

    private static let cells: [Int: [Place]] = {
        guard let url = Bundle.main.url(forResource: "JourneyPlaces", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var result = [Int: [Place]]()
        for row in text.split(separator: "\n") {
            let parts = row.split(separator: "\t")
            guard parts.count == 4, let y = Int(parts[0]), let x = Int(parts[1]),
                  let radius = Double(parts[2]) else { continue }
            let lat = Double(y) / 10_000, lon = Double(x) / 10_000
            result[key(Int(floor(lat)), Int(floor(lon))), default: []].append(
                Place(lat: lat, lon: lon, radius: radius, name: String(parts[3]))
            )
        }
        return result
    }()

    @concurrent static func prepare() async { _ = cells }

    static func nearby(latitude: Double, longitude: Double) -> (name: String, city: String?)? {
        guard abs(latitude) <= 90, abs(longitude) <= 180, latitude != 0 || longitude != 0 else { return nil }
        let scale = cos(latitude * .pi / 180)
        let lat = Int(floor(latitude)), lon = Int(floor(longitude))
        let span = min(180, Int(ceil(0.18 / max(0.001, scale))))
        var city: (name: String, distance: Double)?
        var local: (name: String, distance: Double)?
        var runnerUp = Double.infinity
        for y in (lat - 1)...(lat + 1) {
            for x in (lon - span)...(lon + span) {
                guard let nearby = cells[key(y, x)] else { continue }
                for place in nearby {
                    let dy = abs(place.lat - latitude) * 111.2
                    guard dy <= place.radius else { continue }
                    let delta = abs(place.lon - longitude)
                    let distance = hypot(dy, min(delta, 360 - delta) * scale * 111.2)
                    guard distance <= place.radius else { continue }
                    if place.radius >= 6 {
                        if distance < (city?.distance ?? .infinity) { city = (place.name, distance) }
                    } else if distance < (local?.distance ?? .infinity) {
                        runnerUp = local?.distance ?? .infinity
                        local = (place.name, distance)
                    } else {
                        runnerUp = min(runnerUp, distance)
                    }
                }
            }
        }
        // Prefer the city at district borders, where a nearest point is ambiguous.
        if let local, local.distance + 0.45 < runnerUp,
           local.distance + 0.65 < (city?.distance ?? .infinity) { return (local.name, city?.name) }
        return city.map { ($0.name, $0.name) }
    }

    /// Count independent ten-minute visits, not frames in a burst. Only look up one
    /// actual photo per time slice so that two distant stops never average into a third.
    static func representative(in photos: [JourneyPhoto]) -> String? {
        var counts: [String: Int] = [:]
        var cities: [String: Int] = [:]
        var previous: Double?
        var votes = 0
        for photo in photos {
            guard photo.hasValidCoordinate, let lat = photo.lat, let lon = photo.lon,
                  lat != 0 || lon != 0 else { continue }
            if let slice = photo.captureInterval {
                if slice == previous { continue }
                previous = slice
            }
            votes += 1
            guard let place = nearby(latitude: lat, longitude: lon) else { continue }
            counts[place.name, default: 0] += 1
            if let city = place.city { cities[city, default: 0] += 1 }
        }

        // A day spread over several districts belongs to the city. Don't break
        // ties between unrelated destinations by relying on dictionary order.
        guard let best = counts.max(by: { $0.value < $1.value }) else { return nil }
        if best.value * 2 > votes { return best.key }
        if let city = cities.first(where: { $0.value * 2 > votes }) { return city.key }
        guard best.value >= 2, best.value * 3 >= votes,
              !counts.contains(where: { $0.key != best.key && $0.value == best.value }) else { return nil }
        return best.key
    }
}

extension JourneyPhoto {
    nonisolated var captureInterval: Double? {
        guard let time = capturedTimestamp, time.isFinite else { return nil }
        return floor(time / 600)
    }
}
