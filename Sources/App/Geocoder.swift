import CoreLocation
import Core
import MapKit

/// Asks Apple Maps which country, state, county, city and time zone a square is in.
@MainActor
enum Geocoder {
    enum Failure: Error {
        case throttled(seconds: Double)
        case offline(String)
    }

    /// Looks up the centre of the square. If that is water (a beach, a harbour), also tries
    /// `nearby`, a photo's position rounded to about 100 m, and keeps the more precise answer.
    static func place(for cell: Cell, nearby: Sighting?) async throws -> Place {
        let centre = try await lookUp(cell.latitude, cell.longitude)
        if let centre, !centre.isWater, centre.place.country != nil { return centre.place }
        if let s = nearby,
           let spot = try await lookUp((s.latitude * 1000).rounded() / 1000,
                                       (s.longitude * 1000).rounded() / 1000),
           spot.place.country != nil {
            return spot.place
        }
        return centre?.place ?? Place(country: nil, city: nil, timeZone: nil)
    }

    private static func lookUp(_ latitude: Double, _ longitude: Double) async throws -> (place: Place, isWater: Bool)? {
        let location = CLLocation(latitude: latitude, longitude: longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        do {
            guard let item = try await request.mapItems.first else { return nil }
            let address = item.addressRepresentations
            // The newer address type has no state or county, so those come from the placemark.
            let country = address?.region?.identifier ?? item.placemark.isoCountryCode
            let place = Place(country: country,
                         state: StateNames.full(item.placemark.administrativeArea, country: country),
                         county: item.placemark.subAdministrativeArea, city: address?.cityName,
                         timeZone: item.timeZone?.identifier)
            return (place, item.placemark.ocean != nil)
        } catch let error as MKError {
            switch error.code {
            case .placemarkNotFound: return nil
            case .loadingThrottled: throw Failure.throttled(seconds: resetDelay(error))
            default: throw Failure.offline(error.localizedDescription)
            }
        } catch {
            throw Failure.offline(error.localizedDescription)
        }
    }

    private static func resetDelay(_ error: MKError) -> Double {
        let text = String(describing: error.errorUserInfo)
        if let m = text.firstMatch(of: /timeUntilReset"?\s*[=:]\s*"?(\d+)/), let s = Double(m.1) {
            return min(max(s, 1), 90) + 1
        }
        return 30
    }
}
