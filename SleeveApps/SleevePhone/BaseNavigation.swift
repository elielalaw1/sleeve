import SwiftUI
import CoreLocation
import UIKit

struct SleeveBase: Codable {
    let latitude, longitude, accuracy: Double
    let savedAt: Date
}

final class BaseNavigation: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var base: SleeveBase?
    @Published private(set) var enabled = false
    @Published private(set) var title = "Set your base"
    @Published private(set) var detail = "Enable GPS outdoors, then mark your base."
    @Published private(set) var distance: Double?
    @Published private(set) var accuracy: Double?
    @Published private(set) var angle: Double = 0
    @Published private(set) var state = 0
    @Published private(set) var canSetBase = false
    @Published private(set) var gpsStarted = false
    @Published var rotation = (UserDefaults.standard.object(forKey: "sleeve.navigation.rotation.v1") as? Int ?? 1) {
        didSet { UserDefaults.standard.set(rotation, forKey: "sleeve.navigation.rotation.v1") }
    }
    private let manager = CLLocationManager()
    private var location: CLLocation?
    private var heading: CLHeading?
    private var foreground = true
    private var checking = false
    private var checkUntil = Date.distantPast
    private var checkDirection = 0
    private var errorMessage: String?
    private let baseKey = "sleeve.navigation.base.v1"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: baseKey), let saved = try? JSONDecoder().decode(SleeveBase.self, from: data),
           (-90...90).contains(saved.latitude), (-180...180).contains(saved.longitude), saved.accuracy >= 0, saved.accuracy <= 15 { base = saved }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 1
        manager.headingFilter = 3
        manager.pausesLocationUpdatesAutomatically = false
    }
    func startGPS() {
        gpsStarted = true
        errorMessage = nil
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        resumeUpdates()
    }
    private func resumeUpdates() {
        guard gpsStarted && foreground else { return }
        guard manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways else { return }
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { manager.startUpdatingHeading() }
    }
    func setForeground(_ value: Bool) {
        guard foreground != value else { return }
        foreground = value
        if value { resumeUpdates() }
        else { checking = false; manager.stopUpdatingLocation(); manager.stopUpdatingHeading(); heading = nil }
    }
    func setBase() {
        guard canSetBase, authorized, let location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 15, abs(Date().timeIntervalSince(location.timestamp)) <= 10 else { return }
        base = SleeveBase(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude, accuracy: location.horizontalAccuracy, savedAt: Date())
        if let data = try? JSONEncoder().encode(base) { UserDefaults.standard.set(data, forKey: baseKey) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    func toggleNavigation() {
        if enabled { enabled = false; checking = false }
        else { enabled = base != nil; startGPS() }
    }
    func checkMatrix() {
        // Direction 0 means top of the phone display, independent of GPS.
        checkDirection = 0; checking = true; checkUntil = Date().addingTimeInterval(5)
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { resumeUpdates() }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0 else { return }
        location = latest; errorMessage = nil
    }
    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) { heading = newHeading }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { errorMessage = "GPS unavailable. Move outdoors with a clear sky view." }
    func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { true }

    private var screenQuarter = 0
    private let orientationKey = "sleeve.navigation.matrixOrientation.v1"
    private var matrixRotation: Int {
        let anchor = UserDefaults.standard.object(forKey: orientationKey) as? Int ?? screenQuarter
        return (rotation + screenQuarter - anchor + 4) % 4
    }
    private func updateOrientation() {
        // Use the actual interface even when the phone lies flat (UIDevice reports faceUp).
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let orientation: CLDeviceOrientation
        switch scene.interfaceOrientation {
        case .portrait: orientation = .portrait; screenQuarter = 0
        case .portraitUpsideDown: orientation = .portraitUpsideDown; screenQuarter = 2
        // UIKit interface and physical-device landscape names are reversed.
        case .landscapeLeft: orientation = .landscapeRight; screenQuarter = 3
        case .landscapeRight: orientation = .landscapeLeft; screenQuarter = 1
        default: return
        }
        if UserDefaults.standard.object(forKey: orientationKey) == nil { UserDefaults.standard.set(screenQuarter, forKey: orientationKey) }
        if manager.headingOrientation != orientation {
            manager.headingOrientation = orientation
            heading = nil
        }
    }
    @MainActor func monitor(board: SleeveBoard, link: SleeveLink) async {
        while !Task.isCancelled {
            setForeground(UIApplication.shared.applicationState == .active)
            refresh()
            var matrixState = state, direction = NavigationMath.sector(angle)
            if checking && foreground && Date() < checkUntil { matrixState = 3; direction = checkDirection }
            else { checking = false }
            if !foreground { matrixState = enabled ? 1 : 0 }
            _ = board.navigation(state: matrixState, direction: direction, rotation: matrixRotation)
            link.syncNavigation(title: title, detail: detail, angle: angle, state: foreground ? state : 1,
                                distance: distance, accuracy: accuracy)
            try? await Task.sleep(for: .seconds(1))
        }
        _ = board.navigation(state: 0, direction: 0, rotation: matrixRotation)
    }
    private func refresh() {
        updateOrientation()
        let now = Date()
        accuracy = location?.horizontalAccuracy
        canSetBase = foreground && gpsStarted && authorized && location.map { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 15 && abs(now.timeIntervalSince($0.timestamp)) <= 10 } == true
        if let base, let location { distance = location.distance(from: CLLocation(latitude: base.latitude, longitude: base.longitude)) }
        else { distance = nil }
        guard foreground else { state = 1; title = "Navigation paused"; detail = "Keep Sleeve open on the phone for live arrows."; return }
        guard authorized else {
            state = enabled ? 1 : 0
            title = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted ? "Location permission needed" : "Enable GPS"
            detail = "Allow precise location while using Sleeve. GPS works best outdoors."
            return
        }
        guard enabled else {
            state = 0; title = base == nil ? "Set your base" : "Base saved"
            detail = errorMessage ?? (canSetBase ? "Ready to mark this position or navigate to the saved base." : "Waiting for a fresh GPS fix with accuracy of 15 m or better.")
            return
        }
        guard let base, let location, let distance else { state = 1; title = "Waiting for GPS"; detail = "Move outdoors; keep Sleeve open."; return }
        state = NavigationMath.state(distance: distance, accuracy: location.horizontalAccuracy, baseAccuracy: base.accuracy,
                                     positionAge: now.timeIntervalSince(location.timestamp), headingAccuracy: heading?.headingAccuracy ?? -1,
                                     headingAge: heading.map { now.timeIntervalSince($0.timestamp) } ?? 999, trueHeading: heading?.trueHeading ?? -1)
        if state == 2 {
            title = "Near base area"; detail = "You are within GPS uncertainty of the base. Look for your base; GPS cannot pinpoint it."
        } else if state == 3, let heading {
            let bearing = NavigationMath.bearing(lat1: location.coordinate.latitude, lon1: location.coordinate.longitude, lat2: base.latitude, lon2: base.longitude)
            angle = NavigationMath.relative(bearing: bearing, heading: heading.trueHeading)
            title = "Return to base"; detail = "Arrow is relative to the top of the phone display. It points directly, not around obstacles."
        } else {
            title = "GPS / compass uncertain"; detail = errorMessage ?? "Wait for a fresh precise fix and compass heading. Keep away from magnets and metal."
        }
    }
    private var authorized: Bool { manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways }
}

struct BaseNavigationView: View {
    @ObservedObject var navigation: BaseNavigation
    let ink: Color
    @State private var replaceBase = false
    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 8) {
                Text(navigation.title.uppercased()).font(.system(size: 16, weight: .bold, design: .monospaced))
                Image(systemName: navigation.state == 3 ? "arrow.up" : navigation.state == 2 ? "location.circle" : "location.slash")
                    .font(.system(size: 62, weight: .bold)).rotationEffect(.degrees(navigation.state == 3 ? navigation.angle : 0))
                    .frame(maxHeight: .infinity)
                Text(navigation.distance.map { $0 < 1000 ? String(format: "%.0f m to base", $0) : String(format: "%.2f km to base", $0/1000) } ?? "No distance yet").bold()
                Text(navigation.accuracy.map { String(format: "GPS accuracy ±%.0f m", $0) } ?? "GPS not ready").font(.caption)
            }.frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                TextPages(text: navigation.detail)
                HStack {
                    Button(navigation.gpsStarted ? "REFRESH GPS" : "ENABLE GPS") { navigation.startGPS() }
                    Button(navigation.base == nil ? "SET BASE" : "REPLACE BASE") {
                        if navigation.base == nil { navigation.setBase() } else { replaceBase = true }
                    }.disabled(!navigation.canSetBase).opacity(navigation.canSetBase ? 1 : 0.4)
                }.buttonStyle(HUDAction(ink: ink, prominent: false))
                Button(navigation.enabled ? "STOP NAVIGATION" : "RETURN TO BASE") { navigation.toggleNavigation() }
                    .buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(navigation.base == nil).opacity(navigation.base == nil ? 0.4 : 1)
                HStack {
                    Button("ROTATE LED \(navigation.rotation*90)°") { navigation.rotation = (navigation.rotation+1)%4; navigation.checkMatrix() }
                    Button("TEST ↑") { navigation.checkMatrix() }
                }.buttonStyle(.plain).frame(minHeight: 36)
                Text("Test arrow must point toward the top of the phone display. Rotate until aligned.")
                    .font(.system(size: 10, design: .monospaced))
            }.frame(width: 350)
        }.confirmationDialog("Replace the saved base with your current GPS position?", isPresented: $replaceBase) {
            Button("Replace base") { navigation.setBase() }
        }
    }
}
