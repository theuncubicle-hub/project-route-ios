import MapKit

@MainActor
final class StartLocation: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    @Published var place: Place?
    @Published var message: String?
    private var waiting = false
    private var timeout: Task<Void, Never>?

    func request() {
        waiting = true
        message = "Finding your location…"
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        checkAccess()
        timeout?.cancel()
        timeout = Task { @MainActor in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, waiting else { return }
            cancel()
            message = "Couldn't find your location. Choose a start address instead."
        }
    }

    func cancel() {
        timeout?.cancel()
        waiting = false
        manager.stopUpdatingLocation()
        message = nil
    }

    private func checkAccess() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default:
            cancel()
            message = "Location access is off for Project Route. Turn it on in Settings, or choose a start address."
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
        // The first fix is often not ready yet; keep waiting until the timeout.
        if (error as? CLError)?.code == .locationUnknown {
            manager.requestLocation()
            return
        }
        cancel()
        message = "Couldn't find your location. Choose a start address instead."
    }
}
