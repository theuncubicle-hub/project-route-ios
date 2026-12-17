import MapKit

@MainActor
final class StartLocation: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var place: Place?
    @Published var message: String?
    private var waiting = false

    func request() {
        waiting = true
        message = "Finding your location…"
        manager.delegate = self
        checkAccess()
    }

    func cancel() {
        waiting = false
        manager.stopUpdatingLocation()
        message = nil
    }

    private func checkAccess() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default:
            waiting = false
            message = "Location unavailable. Choose a start address."
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if waiting && manager.authorizationStatus != .notDetermined { checkAccess() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard waiting, let location = locations.last else { return }
        cancel()
        let item = MKMapItem(placemark: MKPlacemark(coordinate: location.coordinate))
        item.name = "Current location"
        place = Place(item: item)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard waiting else { return }
        cancel()
        message = "Location unavailable. Choose a start address."
    }
}
