import CoreLocation
import Foundation
import MapKit

enum RouteExportFormat: String, CaseIterable, Identifiable {
    case gpx = "GPX"
    case kml = "KML"
    case geojson = "GeoJSON"
    case csv = "CSV"

    var id: String { rawValue }

    var fileExtension: String { rawValue.lowercased() }
}

enum CoordinateParser {
    /// Parses inputs like "37.33182, -122.03118" or "37.33182 -122.03118".
    static func parse(_ input: String) -> CLLocationCoordinate2D? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let separators = CharacterSet(charactersIn: ",; ")
        let parts = trimmed
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard parts.count == 2,
              let lat = Double(parts[0]),
              let lon = Double(parts[1]),
              (-90.0...90.0).contains(lat),
              (-180.0...180.0).contains(lon) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

enum RouteBuilder {
    static func roadRoute(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        mode: TravelMode
    ) async throws -> [CLLocationCoordinate2D] {
        if mode == .flight {
            return sample(coordinates: [start, end], every: 500)
        }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = mode.mkTransportType
        request.requestsAlternateRoutes = false

        let directions = MKDirections(request: request)
        let response = try await directions.calculate()
        guard let route = response.routes.first else {
            throw NSError(domain: "Locus", code: 1, userInfo: [NSLocalizedDescriptionKey: "No route found"])
        }
        return sample(polyline: route.polyline, every: 12)
    }

    /// Builds a continuous road (or flight) path across 2+ ordered waypoints.
    static func multiWaypointRoute(
        waypoints: [CLLocationCoordinate2D],
        mode: TravelMode
    ) async throws -> [CLLocationCoordinate2D] {
        guard waypoints.count >= 2 else { return waypoints }
        var fullPath: [CLLocationCoordinate2D] = []
        for index in 0..<(waypoints.count - 1) {
            let segment: [CLLocationCoordinate2D]
            if mode == .flight {
                segment = sample(coordinates: [waypoints[index], waypoints[index + 1]], every: 500)
            } else {
                do {
                    segment = try await roadRoute(from: waypoints[index], to: waypoints[index + 1], mode: mode)
                } catch {
                    // Fall back to direct interpolation when MapKit cannot route a segment.
                    segment = sample(coordinates: [waypoints[index], waypoints[index + 1]], every: 15)
                }
            }
            if fullPath.isEmpty {
                fullPath.append(contentsOf: segment)
            } else {
                fullPath.append(contentsOf: segment.dropFirst())
            }
        }
        return fullPath
    }

    static func totalDistance(of coordinates: [CLLocationCoordinate2D]) -> CLLocationDistance {
        guard coordinates.count > 1 else { return 0 }
        var total: CLLocationDistance = 0
        for (a, b) in zip(coordinates, coordinates.dropFirst()) {
            total += CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
        }
        return total
    }

    static func estimatedMinutes(for coordinates: [CLLocationCoordinate2D], speedMetersPerSecond: CLLocationSpeed) -> Int {
        let distance = totalDistance(of: coordinates)
        guard distance > 0, speedMetersPerSecond > 0 else { return 0 }
        return max(1, Int(ceil((distance / speedMetersPerSecond) / 60.0)))
    }

    static func sample(polyline: MKPolyline, every meters: CLLocationDistance) -> [CLLocationCoordinate2D] {
        var coords = [CLLocationCoordinate2D](repeating: .init(), count: polyline.pointCount)
        polyline.getCoordinates(&coords, range: NSRange(location: 0, length: polyline.pointCount))
        return sample(coordinates: coords, every: meters)
    }

    static func sample(coordinates: [CLLocationCoordinate2D], every meters: CLLocationDistance) -> [CLLocationCoordinate2D] {
        guard coordinates.count > 1 else { return coordinates }
        var sampled = [coordinates[0]]
        for (a, b) in zip(coordinates, coordinates.dropFirst()) {
            let dist = CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
            let steps = max(1, Int(ceil(dist / max(1, meters))))
            for i in 1...steps {
                let t = Double(i) / Double(steps)
                sampled.append(CLLocationCoordinate2D(
                    latitude: a.latitude + (b.latitude - a.latitude) * t,
                    longitude: a.longitude + (b.longitude - a.longitude) * t
                ))
            }
        }
        return sampled
    }
}

enum GPXCodec {
    static func parse(_ url: URL) throws -> [CLLocationCoordinate2D] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()

        switch ext {
        case "kml":
            return try parseKML(data)
        case "geojson", "json":
            return try parseGeoJSON(data)
        case "csv":
            return try parseCSV(data)
        default:
            return try parseGPX(data)
        }
    }

    static func export(_ coordinates: [CLLocationCoordinate2D], name: String = "Locus Route") -> String {
        export(coordinates, format: .gpx, name: name)
    }

    static func export(_ coordinates: [CLLocationCoordinate2D], format: RouteExportFormat, name: String = "Locus Route") -> String {
        switch format {
        case .gpx:
            var body = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="Locus" xmlns="http://www.topografix.com/GPX/1/1">
              <trk>
                <name>\(name)</name>
                <trkseg>

            """
            for c in coordinates {
                body += String(format: "      <trkpt lat=\"%.6f\" lon=\"%.6f\"></trkpt>\n", c.latitude, c.longitude)
            }
            body += """
                </trkseg>
              </trk>
            </gpx>
            """
            return body

        case .kml:
            let coordLines = coordinates
                .map { String(format: "%.6f,%.6f,0", $0.longitude, $0.latitude) }
                .joined(separator: "\n          ")
            return """
            <?xml version="1.0" encoding="UTF-8"?>
            <kml xmlns="http://www.opengis.net/kml/2.2">
              <Document>
                <name>\(name)</name>
                <Placemark>
                  <name>\(name)</name>
                  <LineString>
                    <coordinates>
                      \(coordLines)
                    </coordinates>
                  </LineString>
                </Placemark>
              </Document>
            </kml>
            """

        case .geojson:
            let pairs = coordinates.map { [$0.longitude, $0.latitude] }
            let obj: [String: Any] = [
                "type": "FeatureCollection",
                "features": [
                    [
                        "type": "Feature",
                        "properties": ["name": name],
                        "geometry": [
                            "type": "LineString",
                            "coordinates": pairs
                        ]
                    ]
                ]
            ]
            if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]) {
                return String(decoding: data, as: UTF8.self)
            }
            return "{}"

        case .csv:
            var lines = ["latitude,longitude"]
            for c in coordinates {
                lines.append(String(format: "%.6f,%.6f", c.latitude, c.longitude))
            }
            return lines.joined(separator: "\n")
        }
    }

    private static func parseGPX(_ data: Data) throws -> [CLLocationCoordinate2D] {
        let text = String(decoding: data, as: UTF8.self)
        var coords: [CLLocationCoordinate2D] = []
        let pattern = #"lat="([^"]+)"[^>]*lon="([^"]+)""#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        regex.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match,
                  let latR = Range(match.range(at: 1), in: text),
                  let lonR = Range(match.range(at: 2), in: text),
                  let lat = Double(text[latR]),
                  let lon = Double(text[lonR]) else { return }
            coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
        if coords.isEmpty {
            let alt = #"lon="([^"]+)"[^>]*lat="([^"]+)""#
            let altRegex = try NSRegularExpression(pattern: alt)
            altRegex.enumerateMatches(in: text, range: range) { match, _, _ in
                guard let match,
                      let lonR = Range(match.range(at: 1), in: text),
                      let latR = Range(match.range(at: 2), in: text),
                      let lon = Double(text[lonR]),
                      let lat = Double(text[latR]) else { return }
                coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
            }
        }
        guard !coords.isEmpty else {
            throw NSError(domain: "Locus", code: 2, userInfo: [NSLocalizedDescriptionKey: "No track points found in GPX"])
        }
        return coords
    }

    private static func parseKML(_ data: Data) throws -> [CLLocationCoordinate2D] {
        let text = String(decoding: data, as: UTF8.self)
        var coords: [CLLocationCoordinate2D] = []
        let pattern = #"<coordinates[^>]*>([\s\S]*?)</coordinates>"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        regex.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match, let bodyRange = Range(match.range(at: 1), in: text) else { return }
            let body = text[bodyRange]
            let tuples = body.split { $0.isWhitespace }
            for tuple in tuples {
                let parts = tuple.split(separator: ",")
                if parts.count >= 2,
                   let lon = Double(parts[0]),
                   let lat = Double(parts[1]) {
                    coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
                }
            }
        }
        guard !coords.isEmpty else {
            throw NSError(domain: "Locus", code: 3, userInfo: [NSLocalizedDescriptionKey: "No coordinates found in KML"])
        }
        return coords
    }

    private static func parseGeoJSON(_ data: Data) throws -> [CLLocationCoordinate2D] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Locus", code: 4, userInfo: [NSLocalizedDescriptionKey: "Invalid GeoJSON format"])
        }
        var coords: [CLLocationCoordinate2D] = []
        extractGeoJSONCoords(from: root, into: &coords)
        guard !coords.isEmpty else {
            throw NSError(domain: "Locus", code: 5, userInfo: [NSLocalizedDescriptionKey: "No coordinates found in GeoJSON"])
        }
        return coords
    }

    private static func extractGeoJSONCoords(from dict: [String: Any], into out: inout [CLLocationCoordinate2D]) {
        if let features = dict["features"] as? [[String: Any]] {
            for f in features { extractGeoJSONCoords(from: f, into: &out) }
        }
        if let geometry = dict["geometry"] as? [String: Any] {
            extractGeoJSONCoords(from: geometry, into: &out)
        }
        if let raw = dict["coordinates"] {
            collectCoordinatePairs(raw, into: &out)
        }
    }

    private static func collectCoordinatePairs(_ value: Any, into out: inout [CLLocationCoordinate2D]) {
        if let nums = value as? [Double], nums.count >= 2 {
            out.append(CLLocationCoordinate2D(latitude: nums[1], longitude: nums[0]))
        } else if let nums = value as? [NSNumber], nums.count >= 2 {
            out.append(CLLocationCoordinate2D(latitude: nums[1].doubleValue, longitude: nums[0].doubleValue))
        } else if let array = value as? [Any] {
            for item in array { collectCoordinatePairs(item, into: &out) }
        }
    }

    private static func parseCSV(_ data: Data) throws -> [CLLocationCoordinate2D] {
        let text = String(decoding: data, as: UTF8.self)
        var coords: [CLLocationCoordinate2D] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count >= 2,
                  let lat = Double(parts[0]),
                  let lon = Double(parts[1]),
                  (-90.0...90.0).contains(lat),
                  (-180.0...180.0).contains(lon) else { continue }
            coords.append(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        }
        guard !coords.isEmpty else {
            throw NSError(domain: "Locus", code: 6, userInfo: [NSLocalizedDescriptionKey: "No latitude,longitude rows found in CSV"])
        }
        return coords
    }
}
