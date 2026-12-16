import CoreGraphics
import CoreLocation
import Foundation

nonisolated struct AtlasTileAddress: Hashable, Sendable {
    let zoom: Int
    let x: Int
    let y: Int

    var columns: Int { 1 << zoom }
    var wrappedX: Int { (x % columns + columns) % columns }
}

/// Normalized Web Mercator coordinates, shared by the XYZ tiles and the photo markers.
nonisolated struct AtlasViewport: Sendable {
    let size: CGSize
    let tiles: [AtlasTileAddress]
    private let origin: CGPoint
    private let scale: CGFloat
    private let wrapStart: CGFloat

    init?(coordinates: [CLLocationCoordinate2D], size: CGSize) {
        let points = coordinates.filter(CLLocationCoordinate2DIsValid).map(Self.project)
        guard let first = points.first, size.width > 1, size.height > 1,
              size.width.isFinite, size.height.isFinite else { return nil }

        // Use the shortest arc containing the locations, including across the date line.
        let xs = points.map(\.x).sorted()
        var largestGap = xs[0] + 1 - xs[xs.count - 1]
        var start = xs[0]
        for index in xs.indices.dropFirst() {
            let gap = xs[index] - xs[index - 1]
            if gap > largestGap {
                start = xs[index]
                largestGap = gap
            }
        }

        let unwrapped = xs.map { $0 < start ? $0 + 1 : $0 }
        let minX = unwrapped.min() ?? first.x
        let maxX = unwrapped.max() ?? first.x
        let minY = points.map(\.y).min() ?? first.y
        let maxY = points.map(\.y).max() ?? first.y
        let horizontal = max(size.width - 104, size.width * 0.62)
        let vertical = max(size.height - 92, size.height * 0.54)
        let fittedScale: CGFloat = min(
            horizontal / max(maxX - minX, 0.000001),
            vertical / max(maxY - minY, 0.000001),
            256 * pow(2, 13.45)
        )

        let mapWidth = size.width / fittedScale
        let mapHeight = size.height / fittedScale
        let y = (minY + maxY - mapHeight) / 2
        let origin = CGPoint(x: (minX + maxX - mapWidth) / 2, y: max(0, min(1 - mapHeight, y)))
        let zoom = max(0, min(14, Int(ceil(log2(fittedScale / 256)))))
        let columns = 1 << zoom
        let count = CGFloat(columns)
        let left = Int(floor(origin.x * count))
        let right = Int(ceil((origin.x + mapWidth) * count)) - 1
        let top = max(0, Int(floor(origin.y * count)))
        let bottom = min(columns - 1, Int(ceil((origin.y + mapHeight) * count)) - 1)

        self.size = size
        self.origin = origin
        scale = fittedScale
        wrapStart = start
        tiles = top <= bottom && left <= right
            ? (top...bottom).flatMap { y in (left...right).map { AtlasTileAddress(zoom: zoom, x: $0, y: y) } }
            : []
    }

    func point(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let projected = Self.project(coordinate)
        let x = projected.x < wrapStart ? projected.x + 1 : projected.x
        return CGPoint(x: (x - origin.x) * scale, y: (projected.y - origin.y) * scale)
    }

    func rect(for tile: AtlasTileAddress) -> CGRect {
        let count = CGFloat(tile.columns)
        let tileSpan = scale / count
        let x = CGFloat(tile.x) * tileSpan - origin.x * scale
        let y = CGFloat(tile.y) * tileSpan - origin.y * scale
        return CGRect(x: x, y: y, width: tileSpan, height: tileSpan)
    }

    static func project(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
        let latitude = min(85.05112878, max(-85.05112878, coordinate.latitude)) * .pi / 180
        return CGPoint(
            x: (coordinate.longitude + 180) / 360,
            y: min(1, max(0, (1 - asinh(tan(latitude)) / .pi) / 2))
        )
    }
}

nonisolated enum AtlasInk: Int, CaseIterable, Sendable {
    case terrain, greenSpace, water, creek, minorRoad, street, mainRoad, river
}

nonisolated struct AtlasTile: Sendable {
    let geometry: [AtlasInk: [[CGPoint]]]

    init(data: Data) throws {
        var reader = AtlasProtoReader(data)
        var geometry: [AtlasInk: [[CGPoint]]] = [:]
        while let field = try reader.nextField() {
            if field.number == 3, field.wire == 2 {
                try Self.readLayer(reader.readMessage(), into: &geometry)
            } else {
                try reader.skip(field.wire)
            }
        }
        self.geometry = geometry
    }

    private static func readLayer(
        _ message: AtlasProtoReader, into geometry: inout [AtlasInk: [[CGPoint]]]
    ) throws {
        var reader = message
        var name = ""
        var features: [AtlasProtoReader] = []
        var keys: [String] = []
        var values: [String] = []
        var extent = 4096

        while let field = try reader.nextField() {
            switch (field.number, field.wire) {
            case (1, 2):
                name = try reader.readString()
                guard ["landuse", "landcover", "park", "water", "waterway", "transportation"].contains(name)
                else { return }
            case (2, 2):
                features.append(try reader.readMessage())
            case (3, 2):
                keys.append(try reader.readString())
            case (4, 2):
                var value = try reader.readMessage()
                let field = try value.nextField()
                values.append(field?.number == 1 && field?.wire == 2 ? try value.readString() : "")
            case (5, 0):
                extent = try reader.readInt()
            default:
                try reader.skip(field.wire)
            }
        }
        guard extent > 0, extent <= 65_536 else { throw CocoaError(.fileReadCorruptFile) }

        let classKey = keys.firstIndex(of: "class")
        for feature in features {
            try readFeature(feature, layer: name, extent: extent, classKey: classKey, values: values, into: &geometry)
        }
    }

    private static func readFeature(
        _ message: AtlasProtoReader, layer: String, extent: Int, classKey: Int?,
        values: [String], into geometry: inout [AtlasInk: [[CGPoint]]]
    ) throws {
        var reader = message
        var featureClass = ""
        var type = 0
        var commands: AtlasProtoReader?
        while let field = try reader.nextField() {
            switch (field.number, field.wire) {
            case (2, 2):
                var tags = try reader.readMessage()
                if let classKey {
                    while !tags.isAtEnd {
                        let key = try tags.readInt()
                        let value = try tags.readInt()
                        if key == classKey, values.indices.contains(value) { featureClass = values[value] }
                    }
                }
            case (3, 0):
                type = try reader.readInt()
            case (4, 2):
                commands = try reader.readMessage()
            default:
                try reader.skip(field.wire)
            }
        }
        // Point features and transport polygons do not contribute to the base map.
        guard let commands, let ink = ink(for: layer, featureClass: featureClass, type: type) else { return }
        geometry[ink, default: []].append(contentsOf: try lines(in: commands, extent: extent))
    }

    private static func ink(for layer: String, featureClass: String, type: Int) -> AtlasInk? {
        switch (layer, type) {
        case ("landuse", 3): .terrain
        case ("landcover", 3), ("park", 3): .greenSpace
        case ("water", 3): .water
        case ("waterway", 2): featureClass == "river" || featureClass == "canal" ? .river : .creek
        case ("transportation", 2):
            switch featureClass {
            case "motorway", "trunk", "primary": .mainRoad
            case "secondary", "tertiary", "minor", "service": .street
            case "path", "track": .minorRoad
            default: nil
            }
        default: nil
        }
    }

    private static func lines(in message: AtlasProtoReader, extent: Int) throws -> [[CGPoint]] {
        var reader = message
        var result: [[CGPoint]] = []
        var path: [CGPoint] = []
        var x: Int64 = 0
        var y: Int64 = 0
        while !reader.isAtEnd {
            let command = try reader.readInt()
            let count = command >> 3
            switch command & 7 {
            case 1, 2:
                guard count > 0, count <= reader.remaining / 2 else { throw CocoaError(.fileReadCorruptFile) }
                for _ in 0..<count {
                    x += try reader.readDelta()
                    y += try reader.readDelta()
                    let point = CGPoint(x: Double(x) / Double(extent), y: Double(y) / Double(extent))
                    if command & 7 == 1, !path.isEmpty {
                        result.append(path)
                        path = []
                    }
                    path.append(point)
                }
            case 7:
                guard count == 1, let first = path.first else { throw CocoaError(.fileReadCorruptFile) }
                path.append(first)
            default:
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        if !path.isEmpty { result.append(path) }
        return result
    }
}

/// Small reader for the varint and packed-message fields used by Mapbox Vector Tile 2.x.
private nonisolated struct AtlasProtoReader {
    let bytes: [UInt8]
    var position: Int
    let end: Int

    init(_ data: Data) {
        bytes = Array(data)
        position = 0
        end = bytes.count
    }

    private init(bytes: [UInt8], position: Int, end: Int) {
        self.bytes = bytes
        self.position = position
        self.end = end
    }

    var isAtEnd: Bool { position == end }
    var remaining: Int { end - position }

    mutating func nextField() throws -> (number: Int, wire: Int)? {
        guard !isAtEnd else { return nil }
        let tag = try readInt()
        guard tag >= 8 else { throw CocoaError(.fileReadCorruptFile) }
        return (tag >> 3, tag & 7)
    }

    mutating func readInt() throws -> Int {
        guard let number = Int(exactly: try readVarint()) else { throw CocoaError(.fileReadCorruptFile) }
        return number
    }

    mutating func readDelta() throws -> Int64 {
        guard let value = UInt32(exactly: try readVarint()) else { throw CocoaError(.fileReadCorruptFile) }
        return Int64(value >> 1) ^ -Int64(value & 1)
    }

    mutating func readString() throws -> String {
        let message = try readMessage()
        return String(decoding: bytes[message.position..<message.end], as: UTF8.self)
    }

    mutating func readMessage() throws -> AtlasProtoReader {
        let count = try readInt()
        guard count <= remaining else { throw CocoaError(.fileReadCorruptFile) }
        let message = AtlasProtoReader(bytes: bytes, position: position, end: position + count)
        position += count
        return message
    }

    mutating func skip(_ wire: Int) throws {
        switch wire {
        case 0: _ = try readVarint()
        case 1: try advance(8)
        case 2: _ = try readMessage()
        case 5: try advance(4)
        default: throw CocoaError(.fileReadCorruptFile)
        }
    }

    private mutating func advance(_ count: Int) throws {
        guard count <= remaining else { throw CocoaError(.fileReadCorruptFile) }
        position += count
    }

    private mutating func readVarint() throws -> UInt64 {
        var result: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 7) {
            guard position < end else { throw CocoaError(.fileReadCorruptFile) }
            let byte = bytes[position]
            position += 1
            guard shift < 63 || byte <= 1 else { throw CocoaError(.fileReadCorruptFile) }
            result |= UInt64(byte & 0x7f) << shift
            if byte < 0x80 { return result }
        }
        throw CocoaError(.fileReadCorruptFile)
    }
}

actor JourneyAtlasTiles {
    static let shared = JourneyAtlasTiles()

    private nonisolated struct TileJSON: Decodable {
        let tiles: [String]
    }

    private let metadata = URL(string: "https://tiles.openfreemap.org/planet")!
    private let session: URLSession
    private var manifest: (template: String, expires: Date)?
    private let cache = NSCache<NSURL, CachedTile>()

    private final class CachedTile: NSObject {
        let tile: AtlasTile
        init(_ tile: AtlasTile) { self.tile = tile }
    }

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 7
        config.timeoutIntervalForResource = 12
        config.httpAdditionalHeaders = ["User-Agent": "Journey/1.0 (OpenStreetMap atlas preview)"]
        session = URLSession(configuration: config)
        cache.countLimit = 48
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func load(_ addresses: [AtlasTileAddress]) async throws -> [AtlasTileAddress: AtlasTile] {
        let template = try await tileTemplate()
        return try await withThrowingTaskGroup(of: (AtlasTileAddress, AtlasTile).self) { group in
            for address in addresses {
                group.addTask { (address, try await self.tile(address, template: template)) }
            }
            var maps: [AtlasTileAddress: AtlasTile] = [:]
            for try await (address, tile) in group {
                maps[address] = tile
            }
            return maps
        }
    }

    private func tileTemplate() async throws -> String {
        if let manifest, manifest.expires > .now { return manifest.template }
        let (body, response) = try await session.data(from: metadata)
        guard (response as? HTTPURLResponse)?.statusCode == 200, body.count <= 128_000,
              let template = try JSONDecoder().decode(TileJSON.self, from: body).tiles.first,
              ["{z}", "{x}", "{y}"].allSatisfy({ template.contains($0) })
        else { throw URLError(.badServerResponse) }
        manifest = (template, Date.now.addingTimeInterval(30 * 60))
        return template
    }

    private func tile(_ address: AtlasTileAddress, template: String) async throws -> AtlasTile {
        let route = template.replacingOccurrences(of: "{z}", with: String(address.zoom))
            .replacingOccurrences(of: "{x}", with: String(address.wrappedX))
            .replacingOccurrences(of: "{y}", with: String(address.y))
        guard let url = URL(string: route), url.scheme == "https", url.host == metadata.host
        else { throw URLError(.unsupportedURL) }

        if let previous = cache.object(forKey: url as NSURL) { return previous.tile }
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { manifest = nil }
        // OpenFreeMap returns 204 for tiles that have no features.
        guard status == 204 || (status == 200 && !data.isEmpty && data.count <= 8_000_000)
        else { throw URLError(.badServerResponse) }

        let tile = try AtlasTile(data: data)
        let vertices = tile.geometry.values.reduce(0) { total, shapes in
            total + shapes.reduce(0) { $0 + $1.count }
        }
        cache.setObject(CachedTile(tile), forKey: url as NSURL, cost: vertices * MemoryLayout<CGPoint>.stride)
        return tile
    }
}
