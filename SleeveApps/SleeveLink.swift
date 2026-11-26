import Combine
import Foundation
import WatchConnectivity

final class SleeveLink: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var alertID: String?
    @Published private(set) var reachable = false
    @Published private(set) var activated = false
    @Published private(set) var message = "Connecting…"
    @Published private(set) var acknowledging = false
    @Published private(set) var scanPhase = "CAMERA OFF"
    @Published private(set) var environment: [String] = []
    @Published private(set) var resultSummary = ""
    @Published private(set) var saveEventID = ""
    @Published private(set) var saveMessage = ""
    @Published private(set) var saveOccurredAt: Double = 0
    @Published private(set) var missionName = "Expedition 01"
    @Published private(set) var discoveryCount = 0
    @Published private(set) var receivedAt = Date.distantPast
    @Published private(set) var fieldTitle = "Field Lab ready"
    @Published private(set) var fieldInstruction = "Open Field Lab on iPhone."
    @Published private(set) var fieldEventID = ""
    @Published private(set) var fieldPhase = "IDLE"
    @Published private(set) var fieldEventAt: Double = 0
    @Published private(set) var fieldCanCapture = false
    @Published private(set) var assistantTitle = ""
    @Published private(set) var assistantInstruction = ""
    @Published private(set) var assistantCaution = false
    @Published private(set) var fieldCommandPending = false
    @Published private(set) var navigationTitle = "Navigation stopped"
    @Published private(set) var navigationDetail = "Set your base on iPhone."
    @Published private(set) var navigationAngle: Double = 0
    @Published private(set) var navigationState = 0
    @Published private(set) var navigationDistance: Double = -1
    @Published private(set) var navigationAt: Double = 0
    @Published private(set) var rescuePhase = "idle"
    @Published private(set) var rescueSession = ""
    private var publishedAt = Date.distantPast

    override init() {
        super.init()
        guard WCSession.isSupported() else {
            message = "Watch connectivity unavailable"
            return
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func play(_ cue: SleeveCue) {
        #if os(iOS)
        playBoardCue?(cue.rawValue)
        #else
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(["cue": cue.rawValue], replyHandler: { _ in }, errorHandler: { _ in })
        #endif
    }

    func requestFieldAction(_ action: String, parameters: [String: String] = [:]) {
        #if os(watchOS)
        guard reachable, !fieldCommandPending else { return }
        fieldCommandPending = true
        var body = parameters
        body["action"] = action
        WCSession.default.sendMessage(["fieldAction": body], replyHandler: { reply in
            DispatchQueue.main.async {
                self.fieldCommandPending = false
                if reply["accepted"] as? Bool != true { self.message = "Could not start. Check iPhone and camera." }
            }
        }, errorHandler: { _ in
            DispatchQueue.main.async { self.fieldCommandPending = false; self.message = "Open Sleeve on iPhone." }
        })
        #endif
    }

    #if os(iOS)
    var performFieldAction: (([String: String]) async -> Bool)?
    var playBoardCue: ((Int) -> Void)?
    var acknowledgeBoard: ((String) async -> Bool)?

    func syncNavigation(title: String, detail: String, angle: Double, state: Int, distance: Double?) {
        navigationTitle = title; navigationDetail = detail; navigationAngle = angle; navigationState = state
        navigationDistance = distance ?? -1
        navigationAt = Date().timeIntervalSince1970
        publishAlert()
    }

    func syncField(title: String, instruction: String, eventID: String, phase: String, eventAt: Double = 0, canCapture: Bool, assistant: FieldAdaptive?) {
        let changed = title != fieldTitle || instruction != fieldInstruction || eventID != fieldEventID ||
            phase != fieldPhase || canCapture != fieldCanCapture || assistant?.title != assistantTitle ||
            assistant?.instruction != assistantInstruction || (assistant?.caution ?? false) != assistantCaution
        fieldTitle = title
        fieldInstruction = instruction
        fieldEventID = eventID
        fieldPhase = phase
        fieldEventAt = eventAt
        fieldCanCapture = canCapture
        assistantTitle = assistant?.title ?? ""
        assistantInstruction = assistant?.instruction ?? ""
        assistantCaution = assistant?.caution ?? false
        if changed { publishAlert() }
    }

    func syncAlert(_ id: String?) {
        guard alertID != id else { return }
        alertID = id
        publishAlert()
    }

    func syncScan(_ phase: String, result: String = "") {
        guard phase != scanPhase || result != resultSummary else { return }
        scanPhase = phase
        if ["LOW LIGHT", "HOLD STEADY", "SCANNING"].contains(phase) { saveMessage = "" }
        resultSummary = result
        publishAlert()
    }

    func syncSave(id: String, message: String, occurredAt: Double) {
        guard id != saveEventID else { return }
        saveEventID = id
        saveMessage = message
        saveOccurredAt = occurredAt
        publishAlert()
    }

    func syncMission(name: String, count: Int) {
        guard name != missionName || count != discoveryCount else { return }
        missionName = name
        discoveryCount = count
        publishAlert()
    }

    func syncRescue(_ phase: String, session: String) {
        guard phase != rescuePhase || session != rescueSession else { return }
        rescuePhase = phase
        rescueSession = session
        publishAlert()
    }

    func syncEnvironment(_ values: [String]) {
        guard values != environment || Date().timeIntervalSince(publishedAt) >= 1.5 else { return }
        environment = values
        publishAlert()
    }

    private func publishAlert() {
        guard WCSession.default.activationState == .activated else { return }
        do {
            try WCSession.default.updateApplicationContext([
                "rescuePhase": rescuePhase, "rescueSession": rescueSession,
                "alertID": alertID ?? "", "scanPhase": scanPhase, "environment": environment,
                "resultSummary": resultSummary, "saveEventID": saveEventID, "saveMessage": saveMessage,
                "missionName": missionName, "discoveryCount": discoveryCount, "saveOccurredAt": saveOccurredAt,
                "fieldTitle": fieldTitle, "fieldInstruction": fieldInstruction, "fieldEventID": fieldEventID,
                "fieldPhase": fieldPhase, "fieldEventAt": fieldEventAt, "fieldCanCapture": fieldCanCapture,
                "assistantTitle": assistantTitle, "assistantInstruction": assistantInstruction,
                "assistantCaution": assistantCaution,
                "navigationTitle": navigationTitle, "navigationDetail": navigationDetail,
                "navigationAngle": navigationAngle, "navigationState": navigationState,
                "navigationDistance": navigationDistance, "navigationAt": navigationAt,
                "updatedAt": Date().timeIntervalSince1970
            ])
            publishedAt = Date()
            message = alertID == nil ? "Alert clear" : "Alert sent to Apple Watch"
        } catch {
            message = error.localizedDescription
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func session(
        _ session: WCSession,
        didReceiveMessage data: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        if let parameters = data["fieldAction"] as? [String: String] {
            DispatchQueue.main.async {
                Task { @MainActor in
                    let accepted = await self.performFieldAction?(parameters) ?? false
                    replyHandler(["accepted": accepted])
                }
            }
            return
        }
        if let cue = data["cue"] as? Int, (0..<40).contains(cue) {
            DispatchQueue.main.async {
                self.playBoardCue?(cue)
                replyHandler(["accepted": true])
            }
            return
        }
        let id = data["acknowledge"] as? String
        DispatchQueue.main.async {
            guard let id, self.alertID == id else {
                replyHandler(["accepted": false])
                return
            }
            Task { @MainActor in
                let accepted = await self.acknowledgeBoard?(id) ?? false
                if accepted, self.alertID == id { self.syncAlert(nil) }
                replyHandler(["accepted": accepted])
            }
        }
    }
    #else
    func acknowledge() {
        guard let id = alertID, reachable, !acknowledging else { return }
        acknowledging = true
        WCSession.default.sendMessage(["acknowledge": id], replyHandler: { reply in
            let accepted = reply["accepted"] as? Bool == true
            DispatchQueue.main.async {
                self.acknowledging = false
                if accepted {
                    if self.alertID == id { self.alertID = nil }
                    self.message = "Acknowledged"
                } else {
                    self.message = "Could not clear the alert on UNO Q"
                }
            }
        }, errorHandler: { _ in
            DispatchQueue.main.async {
                self.acknowledging = false
                self.message = "Could not reach iPhone. Try again."
            }
        })
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        receiveAlert(context)
    }

    private func receiveAlert(_ context: [String: Any]) {
        guard let id = context["alertID"] as? String else { return }
        let phase = context["scanPhase"] as? String
        let readings = context["environment"] as? [String]
        DispatchQueue.main.async {
            self.rescueSession = context["rescueSession"] as? String ?? ""
            self.rescuePhase = context["rescuePhase"] as? String ?? "idle"
            self.alertID = id.isEmpty ? nil : id
            if let phase { self.scanPhase = phase }
            if let readings { self.environment = readings }
            self.resultSummary = context["resultSummary"] as? String ?? ""
            self.saveEventID = context["saveEventID"] as? String ?? ""
            self.saveMessage = context["saveMessage"] as? String ?? ""
            self.saveOccurredAt = context["saveOccurredAt"] as? Double ?? 0
            self.missionName = context["missionName"] as? String ?? "Expedition 01"
            self.discoveryCount = context["discoveryCount"] as? Int ?? 0
            self.fieldTitle = context["fieldTitle"] as? String ?? "Field Lab ready"
            self.fieldInstruction = context["fieldInstruction"] as? String ?? "Open Field Lab on iPhone."
            self.fieldEventID = context["fieldEventID"] as? String ?? ""
            self.fieldPhase = context["fieldPhase"] as? String ?? "IDLE"
            self.fieldEventAt = context["fieldEventAt"] as? Double ?? 0
            self.fieldCanCapture = context["fieldCanCapture"] as? Bool ?? false
            self.assistantTitle = context["assistantTitle"] as? String ?? ""
            self.assistantInstruction = context["assistantInstruction"] as? String ?? ""
            self.assistantCaution = context["assistantCaution"] as? Bool ?? false
            self.navigationTitle = context["navigationTitle"] as? String ?? "Navigation stopped"
            self.navigationDetail = context["navigationDetail"] as? String ?? "Open Sleeve on iPhone."
            self.navigationAngle = context["navigationAngle"] as? Double ?? 0
            self.navigationState = context["navigationState"] as? Int ?? 0
            self.navigationDistance = context["navigationDistance"] as? Double ?? -1
            self.navigationAt = context["navigationAt"] as? Double ?? 0
            self.receivedAt = Date(timeIntervalSince1970: context["updatedAt"] as? Double ?? 0)
        }
    }
    #endif

    func session(
        _ session: WCSession,
        activationDidCompleteWith state: WCSessionActivationState,
        error: Error?
    ) {
        refreshConnection(session, error: error)
        #if os(watchOS)
        receiveAlert(session.receivedApplicationContext)
        #else
        if state == .activated, error == nil {
            DispatchQueue.main.async { self.publishAlert() }
        }
        #endif
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        refreshConnection(session)
    }

    private func refreshConnection(_ session: WCSession, error: Error? = nil) {
        let isActivated = session.activationState == .activated
        let isReachable = session.isReachable
        let status = error?.localizedDescription ?? (isReachable ? "Connected" : "Open both apps")
        DispatchQueue.main.async {
            self.activated = isActivated
            self.reachable = isReachable
            self.message = status
        }
    }
}

import SwiftUI

enum SleeveTheme {
    static let background = Color(red: 0.04, green: 0.07, blue: 0.06)
    static let panel = Color(red: 0.08, green: 0.14, blue: 0.11)
    static let green = Color(red: 0.66, green: 0.95, blue: 0.66)
    static let amber = Color(red: 1, green: 0.72, blue: 0.36)
}

struct PixelSignal: View {
    let alert: Bool
    let unit: CGFloat

    var body: some View {
        let rows = alert ? ["00100", "01110", "11011", "11011", "11111", "11011"]
                         : ["00001", "00001", "00101", "00101", "10101", "10101"]
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(Array(rows[row]).indices, id: \.self) { column in
                        Rectangle()
                            .fill(Array(rows[row])[column] == "1"
                                  ? (alert ? SleeveTheme.amber : SleeveTheme.green) : .clear)
                            .frame(width: unit, height: unit)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct PixelAction: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .monospaced, weight: .bold))
            .foregroundStyle(SleeveTheme.background)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(SleeveTheme.amber.opacity(configuration.isPressed ? 0.65 : 1))
    }
}

// Shared IDs map to distinct 55 ms tones in the UNO Q sketch.
enum SleeveCue: Int {
    case explore, scanTab, logbook, cameraOn, cameraOff, scanStart, saveDiscovery, openDiscovery
    case saveNote, settingsOpen, settingsClose, missionSave, greenTheme, amberTheme, motionOn, motionOff
    case textSize, dismiss, watchScan, watchEnvironment, acknowledge, address, missionEdit, noteEdit
    case retry, cameraView, temperature, humidity, light, movement, missionClock, background
    case recordSite, compareSites, registerSpecimen, matchSpecimen, recordBaseline, checkChanges, researchTab, renameSpecimen
}
