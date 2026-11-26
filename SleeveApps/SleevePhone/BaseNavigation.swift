import SwiftUI
import UIKit
import ARKit
import AVFoundation
import simd

final class BaseNavigation: NSObject, ObservableObject, ARSessionDelegate {
    @Published private(set) var indoorStarted = false
    var hasBase: Bool { indoorBase != nil }
    var qualityText: String { trackingNormal ? "Visual tracking · estimated metres" : "Camera tracking not ready" }
    private let arSession = ARSession()
    private var indoorRequested = false
    private var indoorBase: SIMD2<Double>?
    private var indoorPosition: SIMD2<Double>?
    private var indoorForward: SIMD2<Double>?
    private var trackingNormal = false
    private var normalSince: Date?
    private var lastFrameAt = Date.distantPast
    private var trackingMessage = "Start the phone camera to measure movement indoors."
    @Published private(set) var enabled = false
    @Published private(set) var title = "Set your base"
    @Published private(set) var detail = "Start the phone camera, then mark your indoor base."
    @Published private(set) var distance: Double?
    @Published private(set) var angle: Double = 0
    @Published private(set) var state = 0
    @Published private(set) var canSetBase = false
    @Published var rotation = (UserDefaults.standard.object(forKey: "sleeve.navigation.rotation.v1") as? Int ?? 1) {
        didSet { UserDefaults.standard.set(rotation, forKey: "sleeve.navigation.rotation.v1") }
    }
    private var foreground = true
    private var checking = false
    private var checkUntil = Date.distantPast
    private var checkDirection = 0
    override init() {
        super.init()
        arSession.delegate = self
        arSession.delegateQueue = .main
    }
    func setForeground(_ value: Bool) {
        guard foreground != value else { return }
        foreground = value
        if value {
            if indoorRequested { runIndoor() }
        } else {
            checking = false
            arSession.pause(); invalidateIndoorBase(); indoorStarted = false
        }
    }
    func setBase() {
        guard canSetBase, trackingNormal, Date().timeIntervalSince(lastFrameAt) <= 1, let position = indoorPosition else { return }
        indoorBase = position
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    func toggleNavigation() {
        if enabled { enabled = false; checking = false }
        else { enabled = hasBase }
    }
    func checkMatrix() {
        // Direction 0 means top of the phone display, independent of camera tracking.
        checkDirection = 0; checking = true; checkUntil = Date().addingTimeInterval(5)
    }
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
        switch scene.interfaceOrientation {
        case .portrait: screenQuarter = 0
        case .portraitUpsideDown: screenQuarter = 2
        // UIKit interface and physical-device landscape names are reversed.
        case .landscapeLeft: screenQuarter = 3
        case .landscapeRight: screenQuarter = 1
        default: return
        }
        if UserDefaults.standard.object(forKey: orientationKey) == nil { UserDefaults.standard.set(screenQuarter, forKey: orientationKey) }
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
                                distance: distance)
            try? await Task.sleep(for: .seconds(1))
        }
        _ = board.navigation(state: 0, direction: 0, rotation: matrixRotation)
    }
    private func refresh() {
        updateOrientation()
        refreshIndoor()
    }
    func startTracking() {
        if indoorRequested { stopIndoor(); return }
        indoorRequested = true
        guard ARWorldTrackingConfiguration.isSupported else {
            indoorRequested = false; trackingMessage = "Camera position tracking is not supported on this phone."; return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: runIndoor()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] allowed in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if allowed { self.runIndoor() }
                    else { self.indoorRequested = false; self.trackingMessage = "Allow camera access in Settings to use indoor tracking." }
                }
            }
        default:
            indoorRequested = false; trackingMessage = "Allow camera access in Settings to use indoor tracking."
        }
    }
    private func runIndoor() {
        guard indoorRequested, UIApplication.shared.applicationState == .active else { return }
        invalidateIndoorBase()
        let config = ARWorldTrackingConfiguration()
        config.worldAlignment = .gravity
        config.isAutoFocusEnabled = true
        arSession.run(config, options: [.resetTracking, .removeExistingAnchors])
        indoorStarted = true
        trackingMessage = "Move the phone slowly over a well-lit, textured floor or desk."
    }
    private func stopIndoor() {
        indoorRequested = false; indoorStarted = false
        arSession.pause(); invalidateIndoorBase()
        trackingMessage = "Start the phone camera to measure movement indoors."
    }
    private func invalidateIndoorBase() {
        indoorBase = nil; indoorPosition = nil; indoorForward = nil; normalSince = nil
        trackingNormal = false; lastFrameAt = .distantPast; enabled = false; canSetBase = false; checking = false
    }
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard indoorStarted else { return }
        let now = Date()
        switch frame.camera.trackingState {
        case .normal:
            let p = frame.camera.transform.columns.3
            let position = SIMD2<Double>(Double(p.x), Double(p.z))
            if let previous = indoorPosition, lastFrameAt != .distantPast,
               simd_length(position-previous) > max(0.5, now.timeIntervalSince(lastFrameAt)*5) {
                indoorBase = nil; enabled = false
                trackingMessage = "Tracking position changed unexpectedly. Set the base again."
            } else { trackingMessage = "Camera tracking ready. Distances are visual estimates." }
            indoorPosition = position
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let orientation = (scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first)?.interfaceOrientation ?? .landscapeRight
            let screenCamera = simd_inverse(frame.camera.viewMatrix(for: orientation))
            indoorForward = SIMD2<Double>(Double(screenCamera.columns.1.x), Double(screenCamera.columns.1.z))
            trackingNormal = true; normalSince = normalSince ?? now
        case .limited(let reason):
            trackingNormal = false; normalSince = nil
            switch reason {
            case .initializing: trackingMessage = "Starting camera tracking. Move slowly over a textured surface."
            case .insufficientFeatures: trackingMessage = "Too few visual details. Add light and point at a textured floor or desk."
            case .excessiveMotion: trackingMessage = "Move more slowly to restore camera tracking."
            case .relocalizing:
                indoorBase = nil; enabled = false
                trackingMessage = "Tracking restarted. Wait, then set the indoor base again."
            @unknown default: trackingMessage = "Camera tracking is uncertain. Guidance is paused."
            }
        case .notAvailable:
            trackingNormal = false; normalSince = nil; trackingMessage = "Camera tracking unavailable."
        }
        lastFrameAt = now
    }
    func sessionWasInterrupted(_ session: ARSession) {
        guard indoorRequested else { return }
        invalidateIndoorBase(); indoorStarted = false
        trackingMessage = "Camera interrupted. Set the base again when tracking returns."
    }
    func sessionInterruptionEnded(_ session: ARSession) { if indoorRequested { runIndoor() } }
    func session(_ session: ARSession, didFailWithError error: Error) {
        invalidateIndoorBase(); indoorStarted = false; indoorRequested = false
        trackingMessage = "Camera tracking stopped. Restart indoor tracking and mark the base again."
    }
    private func refreshIndoor() {
        let age = Date().timeIntervalSince(lastFrameAt)
        canSetBase = foreground && indoorStarted && trackingNormal && age <= 1 && normalSince.map { Date().timeIntervalSince($0) >= 1 } == true
        guard foreground else {
            state = indoorRequested ? 1 : 0; title = "Indoor tracking paused"; detail = "Keep Sleeve open. Set the indoor base again after returning."; distance = nil; return
        }
        guard indoorStarted else {
            state = 0; title = "Start indoor tracking"; detail = trackingMessage; distance = nil; return
        }
        guard let origin = indoorBase, let position = indoorPosition else {
            state = 0; title = canSetBase ? "Set indoor base" : "Preparing camera tracking"
            detail = trackingMessage; distance = nil; return
        }
        let delta = origin-position
        let forward = indoorForward ?? .zero
        let estimate = NavigationMath.indoor(dx: delta.x, dz: delta.y, forwardX: forward.x, forwardZ: forward.y,
                                             tracking: trackingNormal, age: age)
        distance = estimate.distance
        guard enabled else { state = 0; title = "Indoor base saved"; detail = "Start RETURN TO BASE. Keep the phone camera uncovered and Sleeve open."; return }
        state = estimate.state
        if state == 2 { title = "Near indoor base"; detail = "Within about 0.65 m of the recorded base. This is a visual position estimate." }
        else if state == 3 { angle = estimate.angle; title = "Indoor return to base"; detail = "Camera-tracked direction. Keep the phone roughly flat and the camera facing a textured surface." }
        else { title = "Indoor guidance paused"; detail = trackingNormal ? "Hold the phone roughly flat so screen-up gives a useful ground direction." : trackingMessage }
    }

}

struct BaseNavigationView: View {
    @ObservedObject var navigation: BaseNavigation
    let ink: Color
    @State private var replaceBase = false
    @State private var alignment = false
    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text(navigation.title.uppercased()).font(.system(size: 15, weight: .bold, design: .monospaced))
                    Image(systemName: navigation.state == 3 ? "arrow.up" : navigation.state == 2 ? "location.circle" : "location.slash")
                        .font(.system(size: 48, weight: .bold)).rotationEffect(.degrees(navigation.state == 3 ? navigation.angle : 0))
                        .frame(maxHeight: .infinity)
                    Text(navigation.distance.map {
                        String(format: "≈ %.1f m to base", $0)
                    } ?? "No distance yet").bold()
                    Text(navigation.qualityText).font(.system(size: 10, design: .monospaced))
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    TextPages(text: navigation.detail)
                    HStack {
                        Button(navigation.indoorStarted ? "STOP CAMERA" : "START CAMERA") { navigation.startTracking() }
                        Button(navigation.hasBase ? "REPLACE BASE" : "SET BASE") {
                            if navigation.hasBase { replaceBase = true } else { navigation.setBase() }
                        }.disabled(!navigation.canSetBase).opacity(navigation.canSetBase ? 1 : 0.4)
                    }.buttonStyle(HUDAction(ink: ink, prominent: false))
                    Button(navigation.enabled ? "STOP NAVIGATION" : "RETURN TO BASE") { navigation.toggleNavigation() }
                        .buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(!navigation.hasBase).opacity(navigation.hasBase ? 1 : 0.4)
                    Button("ALIGN LED ARROW…") { alignment = true }.buttonStyle(.plain).frame(minHeight: 36)
                    Spacer(minLength: 0)
                }.frame(width: 350)
            }.frame(maxHeight: .infinity)
        }.confirmationDialog("Replace the saved base with your current position?", isPresented: $replaceBase) {
            Button("Replace base") { navigation.setBase() }
        }
        .sheet(isPresented: $alignment) {
            NavigationStack {
                VStack(spacing: 12) {
                    Text("Tap TEST ↑. The matrix arrow must point toward the top of the phone display. Rotate until it agrees.")
                    HStack {
                        Button("ROTATE LED \(navigation.rotation*90)°") { navigation.rotation = (navigation.rotation+1)%4; navigation.checkMatrix() }
                        Button("TEST ↑") { navigation.checkMatrix() }
                    }.buttonStyle(HUDAction(ink: ink, prominent: true))
                    Text("Calibration test only · no position is simulated.").font(.caption)
                    Spacer(minLength: 0)
                }.padding(16).foregroundStyle(ink).background(SleeveTheme.background)
                .navigationTitle("Align matrix").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { alignment = false } } }
            }.preferredColorScheme(.dark)
        }
    }
}
