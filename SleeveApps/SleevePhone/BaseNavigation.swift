import SwiftUI
import UIKit

struct USBNavigationStatus: Decodable {
    let state: Int
    let title, detail: String
    let distance: Double?
    let angle: Double
    let enabled, hasBase, cameraReady, mirror, testing: Bool
    let rotation: Int
    let height: Double
}

@MainActor final class BaseNavigation: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var hasBase = false
    @Published private(set) var cameraReady = false
    @Published private(set) var title = "USB camera navigation"
    @Published private(set) var detail = "Set the base while the USB camera sees stationary textured details."
    @Published private(set) var distance: Double?
    @Published private(set) var angle: Double = 0
    @Published private(set) var state = 0
    @Published private(set) var rotation = 3
    @Published private(set) var mirror = true
    @Published private(set) var referenceDistance: Double = 1.5
    @Published private(set) var submitting = false
    private weak var store: ExpeditionStore?
    private var foreground = true
    private var lastResponse = Date.distantPast
    var canSetBase: Bool { !submitting }
    var qualityText: String { state == 3 || state == 2 ? "USB camera map · estimated distance" : "Keep stationary details visible" }

    func setForeground(_ active: Bool) {
        foreground = active
        // Mapping runs on UNO Q and continues independently of this display.
        if !active { state = 1; distance = nil }
    }
    @MainActor func monitor(board: SleeveBoard, link: SleeveLink, store: ExpeditionStore) async {
        self.store = store
        while !Task.isCancelled {
            foreground = UIApplication.shared.applicationState == .active
            if foreground {
                do {
                    let next = try JSONDecoder().decode(USBNavigationStatus.self, from: await store.request("/navigation"))
                    if !Task.isCancelled { apply(next); lastResponse = Date() }
                } catch {
                    if Date().timeIntervalSince(lastResponse) > 1.5 {
                        state = 1; distance = nil; title = "USB navigation offline"
                        detail = "Keep phone and UNO Q on the same local network. The board runs the camera tracker."
                    }
                }
                link.syncNavigation(title: title, detail: detail, angle: angle, state: state, distance: distance)
            }
            try? await Task.sleep(for: .milliseconds(600))
        }
    }
    private func apply(_ value: USBNavigationStatus) {
        enabled = value.enabled; hasBase = value.hasBase; cameraReady = value.cameraReady
        rotation = value.rotation; mirror = value.mirror; referenceDistance = value.height
        state = value.testing ? 3 : value.state
        title = value.testing ? "LED alignment test" : value.title
        detail = value.testing ? "Test arrow only. Position is not being simulated." : value.detail
        angle = value.testing ? 0 : value.angle
        distance = value.testing ? nil : value.distance
    }
    private func send(_ action: String, _ parameters: [String: String] = [:]) async {
        guard !submitting, let store else { return }
        submitting = true
        defer { submitting = false }
        do {
            var body = parameters; body["action"] = action
            let data = try await store.request("/navigation/action", body: body)
            apply(try JSONDecoder().decode(USBNavigationStatus.self, from: data))
            if action == "base" { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        } catch {
            title = "Navigation request failed"
            detail = "Check the USB camera, live sensor link and local network, then retry."
        }
    }
    func startTracking() { Task { await send(enabled ? "stop" : "start") } }
    func setBase() { Task { await send("base") } }
    func checkMatrix() { Task { await send("test") } }
    func rotateMatrix() {
        Task { await send("configure", ["rotation": String((rotation+1)%4),"mirror": mirror ? "true" : "false","height": String(referenceDistance)]) }
    }
    func setMirror(_ value: Bool) {
        Task { await send("configure", ["rotation": String(rotation),"mirror": value ? "true" : "false","height": String(referenceDistance)]) }
    }
    func setReferenceDistance(cm: String) {
        guard let value = Double(cm.replacingOccurrences(of: ",", with: ".")), (20...500).contains(value) else {
            detail = "Enter a reference distance between 20 and 500 cm."; return
        }
        Task { await send("configure", ["rotation": String(rotation),"mirror": mirror ? "true" : "false","height": String(value/100)]) }
    }
}

struct BaseNavigationView: View {
    @ObservedObject var navigation: BaseNavigation
    @ObservedObject var store: ExpeditionStore
    let live: Bool
    let ink: Color
    @State private var replaceBase = false
    @State private var alignment = false
    @State private var referenceCM = "150"
    @FocusState private var editingScale: Bool
    var body: some View {
        HStack(spacing: 16) {
            VStack(spacing: 6) {
                CameraViewport(store: store, live: live, showResult: false, ink: ink)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: navigation.state == 3 ? "arrow.up" : navigation.state == 2 ? "location.circle" : "location.slash")
                            .font(.system(size: 42, weight: .bold))
                            .rotationEffect(.degrees(navigation.state == 3 ? navigation.angle : 0))
                            .padding(16).background(SleeveTheme.background.opacity(0.8)).padding(8)
                    }
                Text(navigation.distance.map { String(format: "≈ %.1f m to base", $0) } ?? "No tracked distance yet").bold()
                Text(navigation.qualityText).font(.system(size: 10, design: .monospaced))
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                Text(navigation.title.uppercased()).font(.system(size: 14, weight: .bold, design: .monospaced))
                TextPages(text: navigation.detail)
                HStack {
                    Button(navigation.enabled ? "STOP NAV" : "START USB NAV") { navigation.startTracking() }
                    Button(navigation.hasBase ? "NEW BASE" : "SET BASE") {
                        if navigation.hasBase { replaceBase = true } else { navigation.setBase() }
                    }
                }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(navigation.submitting)
                Button("SCALE / ALIGN LED…") {
                    referenceCM = String(format: "%.0f", navigation.referenceDistance*100); alignment = true
                }.buttonStyle(HUDAction(ink: ink, prominent: false))
                Text("Move Sleeve and its USB camera together. Phone camera is unused.")
                    .font(.system(size: 10, design: .monospaced))
                Spacer(minLength: 0)
            }.frame(width: 330)
        }
        .confirmationDialog("Record a new base and discard the current visual map?", isPresented: $replaceBase) {
            Button("Record new base") { navigation.setBase() }
        }
        .sheet(isPresented: $alignment) {
            NavigationStack {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("REFERENCE DISTANCE").bold()
                        Text("Approximate distance from the USB camera to the scene when recording the base.").font(.caption)
                        HStack {
                            TextField("cm", text: $referenceCM).keyboardType(.decimalPad).textFieldStyle(.roundedBorder).focused($editingScale)
                            Text("cm")
                            Button("SAVE SCALE") { editingScale = false; navigation.setReferenceDistance(cm: referenceCM) }
                        }.buttonStyle(HUDAction(ink: ink, prominent: false))
                        Text("Changing scale requires a new base. This is an estimate, not calibrated ranging.").font(.caption)
                    }.frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("LED ALIGNMENT").bold()
                        HStack {
                            Button("ROTATE \(navigation.rotation*90)°") { navigation.rotateMatrix() }
                            Button("TEST ↑") { navigation.checkMatrix() }
                        }.buttonStyle(HUDAction(ink: ink, prominent: false))
                        Toggle("Mirror LED left / right", isOn: Binding(get: { navigation.mirror }, set: { navigation.setMirror($0) }))
                        Text("Move Sleeve right of its base: the real return arrow should point back left. Rotate or mirror if needed.").font(.caption)
                    }.frame(maxWidth: .infinity)
                }.padding(16).foregroundStyle(ink).background(SleeveTheme.background).disabled(navigation.submitting)
                .navigationTitle("USB navigation setup").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { alignment = false } }
                    ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { editingScale = false } }
                }
            }.preferredColorScheme(.dark)
        }
    }
}
