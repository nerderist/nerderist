import Foundation
import CoreLocation
import Combine

// MARK: - Location Manager
final class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var locationInfo: LocationInfo = .unknown
    @Published var compass: CompassReading = .unknown
    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var error: String?

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastGeocodedCoordinate: CLLocationCoordinate2D?
    private var geocodingDebounce: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 5  // Update every 5 meters
        manager.headingFilter = 2   // Update every 2 degrees
        manager.activityType = .otherNavigation
        authorizationStatus = manager.authorizationStatus
    }

    // MARK: - Start / Stop
    func requestPermissions() {
        manager.requestWhenInUseAuthorization()
    }

    func startUpdating() {
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stopUpdating() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    // MARK: - CLLocationManagerDelegate
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.authorizationStatus = manager.authorizationStatus
            if manager.authorizationStatus == .authorizedWhenInUse
                || manager.authorizationStatus == .authorizedAlways {
                self.startUpdating()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let info = LocationInfo(
            coordinate: location.coordinate,
            altitude: location.altitude,
            speed: max(location.speed, 0),
            heading: location.course >= 0 ? location.course : 0,
            county: locationInfo.county,    // Keep last known until geocoded
            state: locationInfo.state,
            country: locationInfo.country,
            horizontalAccuracy: location.horizontalAccuracy
        )
        DispatchQueue.main.async { self.locationInfo = info }

        // Debounce geocoding - only geocode if moved > 200m from last geocoded point
        let needsGeocode: Bool
        if let last = lastGeocodedCoordinate {
            let lastLoc = CLLocation(latitude: last.latitude, longitude: last.longitude)
            needsGeocode = location.distance(from: lastLoc) > 200
        } else {
            needsGeocode = true
        }

        if needsGeocode {
            lastGeocodedCoordinate = location.coordinate
            geocodingDebounce?.invalidate()
            geocodingDebounce = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
                self?.reverseGeocode(location: location)
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0 else { return }
        let degrees = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        let reading = CompassReading(degrees: degrees, accuracy: newHeading.headingAccuracy)
        DispatchQueue.main.async { self.compass = reading }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { self.error = error.localizedDescription }
    }

    // MARK: - Reverse Geocoding
    private func reverseGeocode(location: CLLocation) {
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, error in
            guard let self = self, let placemark = placemarks?.first else { return }
            let county = placemark.subAdministrativeArea ?? ""
            let state = placemark.administrativeArea ?? ""
            let country = placemark.country ?? ""
            DispatchQueue.main.async {
                self.locationInfo = LocationInfo(
                    coordinate: location.coordinate,
                    altitude: location.altitude,
                    speed: max(location.speed, 0),
                    heading: location.course >= 0 ? location.course : 0,
                    county: county,
                    state: state,
                    country: country,
                    horizontalAccuracy: location.horizontalAccuracy
                )
            }
        }
    }

    // MARK: - Formatted Strings
    var formattedCoordinates: String {
        let lat = locationInfo.coordinate.latitude
        let lon = locationInfo.coordinate.longitude
        let latDir = lat >= 0 ? "N" : "S"
        let lonDir = lon >= 0 ? "E" : "W"
        return String(format: "%.4f°%@ %.4f°%@", abs(lat), latDir, abs(lon), lonDir)
    }

    var formattedCountyState: String {
        let county = locationInfo.county
        let state = locationInfo.state
        if county.isEmpty && state.isEmpty { return "" }
        if county.isEmpty { return state }
        if state.isEmpty { return county }
        return "\(county), \(state)"
    }
}
