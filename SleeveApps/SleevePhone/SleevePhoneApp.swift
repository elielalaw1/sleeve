import SwiftUI
import CoreBluetooth
import UIKit

struct BoardStatus {
    let temperature: Double?
    let humidity: Double?
    let lux: Double?
    let acceleration: [Double]?
    let rotation: [Double]?
    let buttons: [Bool]
    let buttonsReady: Bool
    let buzzerReady: Bool
    let cameraEnabled: Bool
    let alert: Int

    init?(data: Data) {
        let bytes = Array(data)
        guard bytes.count == 20, bytes[18] & 32 != 0 else { return nil }
        func word(_ i: Int) -> UInt16 {
            UInt16(bytes[i]) | (UInt16(bytes[i + 1]) << 8)
        }
        func signed(_ i: Int, scale: Double) -> Double? {
            let raw = Int16(bitPattern: word(i))
            return raw == 32767 ? nil : Double(raw) / scale
        }
        func vector(_ start: Int, scale: Double) -> [Double]? {
            let values = (0..<3).compactMap { signed(start + $0 * 2, scale: scale) }
            return values.count == 3 ? values : nil
        }

        temperature = signed(0, scale: 100)
        humidity = signed(2, scale: 100)
        lux = word(4) == 65535 ? nil : Double(word(4))
        acceleration = vector(6, scale: 100)
        rotation = vector(12, scale: 10)
        buttons = (0..<3).map { bytes[18] & (1 << $0) != 0 }
        buttonsReady = bytes[18] & 8 != 0
        buzzerReady = bytes[18] & 16 != 0
        cameraEnabled = bytes[18] & 64 != 0
        alert = Int(bytes[19])
    }
}

final class SleeveBoard: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var status: BoardStatus?
    @Published private(set) var connection = "STARTING BLUETOOTH"
    private let serviceID = CBUUID(string: "E78CBC00-C911-4D6C-828D-B22AEEC3E701")
    private let statusID = CBUUID(string: "E78CBC01-C911-4D6C-828D-B22AEEC3E701")
    private let commandID = CBUUID(string: "E78CBC02-C911-4D6C-828D-B22AEEC3E701")
    private var manager: CBCentralManager?
    private var board: CBPeripheral?
    private var statusCharacteristic: CBCharacteristic?
    private var commandCharacteristic: CBCharacteristic?
    private weak var link: SleeveLink?
    private var lastWatchUpdate = Date.distantPast
    private var lastPacket = Date.distantPast
    private var connectionAttempt = Date.distantPast
    private var connectedAt = Date.distantPast

    @MainActor func monitor(link: SleeveLink) async {
        self.link = link
        link.playBoardCue = { [weak self] cue in
            _ = self?.send([6, UInt8(cue)])
        }
        link.acknowledgeBoard = { [weak self] id in
            guard let self, let alert = UInt8(id), self.status?.alert == Int(alert),
                  self.send([2, alert]) else { return false }
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(150))
                guard self.board?.state == .connected, let state = self.status else { return false }
                if state.alert != Int(alert) { return true }
            }
            return false
        }
        if manager == nil { manager = CBCentralManager(delegate: self, queue: .main) }
        while !Task.isCancelled {
            if status == nil { link.syncEnvironment([]) }
            if let statusCharacteristic, board?.state == .connected {
                board?.readValue(for: statusCharacteristic)
            }
            if board?.state == .connected, Date().timeIntervalSince(lastPacket) > 3,
               Date().timeIntervalSince(connectedAt) > 3 {
                status = nil
                connection = "SENSOR DATA STALE"
                link.syncEnvironment([])
                link.syncScan("SENSOR DATA STALE")
            }
            if let board, board.state == .connecting, Date().timeIntervalSince(connectionAttempt) > 10 {
                manager?.cancelPeripheralConnection(board)
            } else if let board, board.state == .connected,
                      Date().timeIntervalSince(max(lastPacket, connectedAt)) > 8 {
                manager?.cancelPeripheralConnection(board)
            }
            try? await Task.sleep(for: .milliseconds(350))
        }
    }

    @discardableResult func navigation(state: Int, direction: Int, rotation: Int) -> Bool {
        guard (0...3).contains(state), (0...7).contains(direction), (0...3).contains(rotation) else { return false }
        return send([7, UInt8(state), UInt8(direction), UInt8(rotation)])
    }

    func beep() { _ = send([1]) }
    @discardableResult func camera() -> Bool { send([3]) }
    @discardableResult func scanObject() -> Bool { send([4]) }
    @discardableResult func saveDiscovery() -> Bool { send([5]) }

    private func send(_ bytes: [UInt8]) -> Bool {
        guard let board, board.state == .connected, let commandCharacteristic else { return false }
        board.writeValue(Data(bytes), for: commandCharacteristic, type: .withResponse)
        return true
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: scan(central)
        case .unauthorized: connection = "BLUETOOTH ACCESS REQUIRED"
        case .poweredOff: connection = "BLUETOOTH OFF"
        case .unsupported: connection = "BLUETOOTH UNAVAILABLE"
        default: connection = "STARTING BLUETOOTH"
        }
        if central.state != .poweredOn { status = nil }
    }

    private func scan(_ central: CBCentralManager) {
        status = nil
        link?.syncEnvironment([])
        link?.syncScan("UNO Q OFFLINE")
        statusCharacteristic = nil
        commandCharacteristic = nil
        board = nil
        connection = "SEARCHING FOR UNO Q"
        if central.state == .poweredOn { central.scanForPeripherals(withServices: [serviceID]) }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard board == nil else { return }
        central.stopScan()
        board = peripheral
        peripheral.delegate = self
        connection = "CONNECTING TO UNO Q"
        connectionAttempt = Date()
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedAt = Date()
        lastPacket = Date.distantPast
        peripheral.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        scan(central)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        scan(central)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceID }) else {
            manager?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([statusID, commandID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        statusCharacteristic = service.characteristics?.first { $0.uuid == statusID }
        commandCharacteristic = service.characteristics?.first { $0.uuid == commandID }
        if statusCharacteristic == nil || commandCharacteristic == nil {
            manager?.cancelPeripheralConnection(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == statusID else { return }
        if error == nil, characteristic.value != nil { lastPacket = Date() }
        guard error == nil, let data = characteristic.value, let next = BoardStatus(data: data) else {
            status = nil
            connection = "WAITING FOR SENSOR DATA"
            link?.syncEnvironment([])
            link?.syncScan("SENSOR DATA STALE")
            return
        }
        status = next
        connection = "UNO Q ONLINE"
        link?.syncAlert(next.alert == 0 ? nil : String(next.alert))
        if !next.cameraEnabled { link?.syncScan("CAMERA OFF") }
        if Date().timeIntervalSince(lastWatchUpdate) >= 1 {
            lastWatchUpdate = Date()
            func reading(_ value: Double?, _ unit: String) -> String {
                guard let value else { return "—" }
                return "\(value.formatted(.number.precision(.fractionLength(0)))) \(unit)"
            }
            link?.syncEnvironment([reading(next.temperature, "°C"), reading(next.humidity, "% RH"),
                                   reading(next.lux, "lx")])
        }
    }
}

struct Detection: Codable, Equatable {
    let label: String
    let score: Double
    let source: String?
    let x, y, width, height: Double
    var summary: String { source == "personal" ? label + " · your library" : "\(label.capitalized) · \(Int((score * 100).rounded()))%" }
}

struct SaveEvent: Decodable, Equatable {
    let eventID: String
    let createdAt: Double
    let id: String?
    let number: Int?
    let phase: String
    var message: String {
        if let number, phase == "DISCOVERY SAVED" { return String(format: "Discovery %03d saved", number) }
        return "Nothing to save — scan an object first."
    }
}

struct ScanResult: Decodable, Equatable {
    let id: String?
    let phase: String
    let objects: [Detection]
    let suggestions: [Detection]?
    let personal: Bool?
    let sensorOnline: Bool?
    let saveEvent: SaveEvent?
    var finished: Bool { phase == "SCAN COMPLETE" || phase == "NO CLEAR MATCH" || phase == "NAME THIS OBJECT" }
}

struct Mission: Decodable {
    let name: String
    let startedAt: String
    let discoveryCount: Int
}

struct Discovery: Decodable, Identifiable {
    let id: String
    let number: Int
    let capturedAt: String
    let objects: [Detection]
    let sensors: SensorSnapshot
    let note: String
    let missionName: String
    var title: String { String(format: "DISCOVERY %03d", number) }
}

struct SensorSnapshot: Decodable {
    let temperature, humidity, lux: Double?
}

struct RescueStatus: Decodable {
    let session: String
    let phase: String
    let message: String
}

@MainActor
final class ExpeditionStore: ObservableObject {
    @Published var rescue: RescueStatus?
    @Published var rescueBusy = false
    @Published var rescueError: String?
    private var rescueRevision = 0

    func monitorRescue(host: String, link: SleeveLink) async {
        while !Task.isCancelled {
            let revision = rescueRevision
            if self.host == host && !rescueBusy {
                do {
                    let value = try JSONDecoder().decode(RescueStatus.self, from: await request("/rescue"))
                    if !Task.isCancelled && revision == rescueRevision {
                        rescue = value
                        link.syncRescue(value.phase, session: value.session)
                    }
                } catch {
                    if !Task.isCancelled && revision == rescueRevision {
                        rescue = nil
                        link.syncRescue("offline", session: "")
                    }
                }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    func changeRescue(_ body: [String: String]) async {
        guard !rescueBusy else { return }
        rescueBusy = true
        rescueRevision += 1
        rescueError = nil
        defer { rescueBusy = false }
        do {
            let value = try JSONDecoder().decode(RescueStatus.self, from: await request("/rescue", body: body))
            rescue = value
            link?.syncRescue(value.phase, session: value.session)
        } catch {
            rescueError = "Command unconfirmed. Check the board connection and beacon status."
        }
    }

    @Published var scan: ScanResult?
    @Published var mission: Mission?
    @Published var discoveries: [Discovery] = []
    @Published var fieldHistory: [FieldJob] = []
    @Published var networkIssue: String?
    @Published var logbookIssue: String?
    @Published var actionMessage: String?
    @Published var saving = false
    @Published var loadingLogbook = false
    @Published var field: FieldState?
    @Published var fieldJob: FieldJob?
    @Published var fieldIssue: String?
    @Published var fieldSubmitting = false
    private var lastFieldPoll = Date.distantPast
    func play(_ cue: SleeveCue) { link?.play(cue) }
    private(set) var host = ""
    private var seenSaveEvent = ""
    private var lastMissionPoll = Date.distantPast
    private var lastResponse = Date.distantPast
    private weak var link: SleeveLink?
    weak var board: SleeveBoard?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 4
        return URLSession(configuration: config)
    }()

    func url(_ path: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        parts.port = 7000
        let split = path.split(separator: "?", maxSplits: 1).map(String.init)
        parts.path = split[0]
        if split.count > 1 { parts.percentEncodedQuery = split[1] }
        return parts.url
    }

    func request(_ path: String, body: [String: String]? = nil) async throws -> Data {
        guard let url = url(path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func monitor(host: String, link: SleeveLink, board: SleeveBoard) async {
        self.host = host
        self.link = link
        self.board = board
        link.performFieldAction = { [weak self] parameters in
            guard let action = parameters["action"], let self else { return false }
            var body = parameters
            body.removeValue(forKey: "action")
            return await self.fieldAction(action, body)
        }
        lastFieldPoll = .distantPast
        field = nil
        fieldJob = nil
        scan = nil
        mission = nil
        discoveries = []
        seenSaveEvent = ""
        lastMissionPoll = .distantPast
        lastResponse = .distantPast
        while !Task.isCancelled {
            do {
                let next = try JSONDecoder().decode(ScanResult.self, from: await request("/scan/status"))
                guard !Task.isCancelled else { return }
                if scan?.id != next.id { actionMessage = nil }
                scan = next
                networkIssue = nil
                lastResponse = Date()
                let phase = board.status == nil ? (board.connection == "UNO Q ONLINE" ? "SENSOR DATA STALE" : "UNO Q OFFLINE") :
                    (board.status?.cameraEnabled == true ? next.phase : "CAMERA OFF")
                link.syncScan(phase, result: phase == "SCAN COMPLETE" ? next.objects.first?.summary ?? "" : "")
                if let event = next.saveEvent, event.eventID != seenSaveEvent {
                    let initial = seenSaveEvent.isEmpty && lastMissionPoll == .distantPast
                    seenSaveEvent = event.eventID
                    if !initial { actionMessage = event.message }
                    link.syncSave(id: event.eventID, message: event.message, occurredAt: event.createdAt)
                    lastMissionPoll = .distantPast
                    await loadLogbook()
                }
                if Date().timeIntervalSince(lastFieldPoll) > 0.8 {
                    await loadField()
                    lastFieldPoll = Date()
                }
                if Date().timeIntervalSince(lastMissionPoll) > 4 {
                    await loadMission()
                    lastMissionPoll = Date()
                }
            } catch {
                if Task.isCancelled { return }
                networkIssue = "Camera and logbook unavailable. Check the UNO Q address and local network."
                if Date().timeIntervalSince(lastResponse) > 3 {
                    scan = nil
                    field = nil
                    fieldJob = nil
                    link.syncField(title: "FIELD LAB OFFLINE", instruction: "Check the UNO Q network connection.", eventID: "", phase: "OFFLINE", canCapture: false, assistant: nil)
                    link.syncScan(board.status == nil ? "UNO Q OFFLINE" : "SCAN UNAVAILABLE")
                }
            }
            try? await Task.sleep(for: .milliseconds(350))
        }
    }

    func loadField() async {
        do {
            let next = try JSONDecoder().decode(FieldState.self, from: await request("/field"))
            guard !Task.isCancelled else { return }
            let previousEvent = fieldJob.map { $0.id + "|" + $0.phase }
            let currentEvent = next.job.map { $0.id + "|" + $0.phase }
            field = next
            fieldJob = next.job
            if let job = next.job, previousEvent != currentEvent,
               abs(Date().timeIntervalSince1970 - job.updatedAt) < 10 {
                if job.phase == "DONE" {
                    actionMessage = "Saved to logbook · " + job.title
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    await loadLogbook()
                } else if job.phase == "CANCELLED" {
                    actionMessage = "Recording cancelled · nothing saved"
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                } else if job.phase == "ERROR" {
                    actionMessage = "Not saved · " + job.detail
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
            fieldIssue = nil
            let job = next.job
            link?.syncField(title: job?.title ?? "Field Lab ready",
                            instruction: job?.detail ?? "Record a site, register a specimen or save a scene baseline.",
                            eventID: job.map { $0.id + "|" + $0.phase } ?? "",
                            phase: job?.phase ?? "IDLE", eventAt: job?.updatedAt ?? 0,
                            canCapture: board?.status?.cameraEnabled == true && job?.running != true,
                            assistant: next.adaptive)
        } catch {
            fieldIssue = "Field Lab unavailable. Check UNO Q and the local network."
            field = nil
            fieldJob = nil
            link?.syncField(title: "FIELD LAB OFFLINE", instruction: fieldIssue!, eventID: "", phase: "OFFLINE", canCapture: false, assistant: nil)
        }
    }

    func fieldAction(_ action: String, _ parameters: [String: String] = [:]) async -> Bool {
        guard !fieldSubmitting, action == "cancel" || fieldJob?.running != true else { return false }
        fieldSubmitting = true
        defer { fieldSubmitting = false }
        do {
            var body = parameters
            body["action"] = action
            fieldJob = try JSONDecoder().decode(FieldJob.self, from: await request("/field/action", body: body))
            fieldIssue = nil
            actionMessage = action == "cancel" ? "Cancelling recording…" : "Recording started · stops automatically after capture"
            lastFieldPoll = .distantPast
            return true
        } catch {
            fieldIssue = "Could not start. Check the camera, connection and required reference."
            return false
        }
    }

    func loadMission() async {
        do {
            mission = try JSONDecoder().decode(Mission.self, from: await request("/mission"))
            if let mission { link?.syncMission(name: mission.name, count: mission.discoveryCount) }
        } catch { /* Scan polling owns the connection warning. */ }
    }

    func renameMission(_ name: String) async -> Bool {
        do {
            mission = try JSONDecoder().decode(Mission.self, from: await request("/mission", body: ["name": name]))
            if let mission { link?.syncMission(name: mission.name, count: mission.discoveryCount) }
            return true
        } catch { return false }
    }

    func loadLogbook() async {
        guard !loadingLogbook else { return }
        loadingLogbook = true
        defer { loadingLogbook = false }
        do {
            discoveries = try JSONDecoder().decode([Discovery].self, from: await request("/discoveries"))
            fieldHistory = try JSONDecoder().decode([FieldJob].self, from: await request("/field/history"))
            logbookIssue = nil
        } catch { logbookIssue = "Could not load discoveries. Reconnect to UNO Q and retry." }
    }

    func learnScan(_ name: String) async -> Bool {
        guard let id = scan?.id else { return false }
        do {
            _ = try await request("/scan/learn", body: ["id": id, "name": name])
            actionMessage = "Learned: " + name + " · saved to logbook"
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await loadLogbook()
            return true
        } catch {
            actionMessage = "Could not learn. Keep the label centred, add light and scan again."
            return false
        }
    }

    func saveDiscovery() async {
        guard !saving, let scan, !scan.objects.isEmpty, let id = scan.id else { return }
        saving = true
        defer { saving = false }
        do {
            _ = try await request("/scan/save/\(id)", body: [:])
            actionMessage = "Discovery saved to the UNO Q logbook."
            await loadLogbook()
            await loadMission()
        } catch { actionMessage = "Could not save. Keep this result open and try again." }
    }

    func saveNote(id: String, note: String) async -> Bool {
        do {
            _ = try await request("/discoveries/\(id)/note", body: ["note": note])
            await loadLogbook()
            return true
        } catch { return false }
    }
}

private enum ExpeditionMode: String, CaseIterable {
    case explore = "EXPLORE", scan = "SCAN", logbook = "LOGBOOK", lab = "LAB", navigation = "NAVIGATE"
}

@main
struct SleevePhoneApp: App {
    @StateObject private var link = SleeveLink()
    @StateObject private var board = SleeveBoard()
    @StateObject private var expedition = ExpeditionStore()
    @StateObject private var navigation = BaseNavigation()
    @AppStorage("sleeve.photoHost") private var host = "satsuma.local"
    @AppStorage("sleeve.hudScale") private var hudScale = 1.0
    @AppStorage("sleeve.hudAmber") private var amberHUD = false
    @AppStorage("sleeve.showMotion") private var showMotion = true
    @State private var mode = ProcessInfo.processInfo.arguments.contains("--sleeve-lab") ? ExpeditionMode.lab : ProcessInfo.processInfo.arguments.contains("--sleeve-scan") ? .explore : ProcessInfo.processInfo.arguments.contains("--sleeve-logbook") ? .logbook : .explore
    @State private var showRescue = false
    @State private var distressMessage = "One survivor. Requesting pickup at the wreck."
    @State private var rescueSound = false
    @State private var showSettings = false
    @State private var draftMission = ""
    @State private var settingsError: String?
    @State private var objectName = ""
    @State private var learning = false
    @State private var correctingName = false
    @State private var showAnalyzedFrame = true
    @State private var objectPage = 0
    @State private var settingsPage = 0
    @Environment(\.scenePhase) private var scenePhase
    private var live: Bool { board.status?.cameraEnabled == true }
    private var ink: Color { amberHUD ? SleeveTheme.amber : SleeveTheme.green }

    var body: some Scene {
        WindowGroup {
            GeometryReader { geometry in
                VStack(spacing: 8) {
                    header
                    if mode == .logbook {
                        LogbookView(store: expedition, ink: ink)
                    } else if mode == .navigation {
                        BaseNavigationView(navigation: navigation, store: expedition, live: live, ink: ink)
                    } else if mode == .lab {
                        FieldLabView(store: expedition, live: live, ink: ink)
                    } else {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 4) {
                              VStack(spacing: 4) {
                                metric("TEMPERATURE", reading(board.status?.temperature, "°C")).onTapGesture { link.play(.temperature) }
                                metric("HUMIDITY", reading(board.status?.humidity, "% RH")).onTapGesture { link.play(.humidity) }
                                metric("LIGHT", reading(board.status?.lux, "lx", precision: 0)).onTapGesture { link.play(.light) }
                                if showMotion {
                                    metric("ACCELERATION", vector(board.status?.acceleration, "g")).onTapGesture { link.play(.movement) }
                                    metric("ROTATION", vector(board.status?.rotation, "°/s")).onTapGesture { link.play(.movement) }
                                }
                              }
                            }
                            .frame(width: max(116, min(160, geometry.size.width * 0.19)))
                            CameraViewport(store: expedition, live: live, showResult: showAnalyzedFrame, ink: ink)
                                .overlay(alignment: .bottom) {
                                    if mode == .explore, let guidance = expedition.field?.adaptive {
                                        GuidanceBanner(guidance: guidance, ink: ink)
                                    }
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            scanInstructions.frame(width: max(200, min(240, geometry.size.width * 0.29)))
                        }
                        .frame(maxHeight: .infinity)
                    }
                    footer
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
            .font(.system(size: 12 * hudScale, weight: .medium, design: .monospaced))
            .foregroundStyle(ink)
            .background(SleeveTheme.background.ignoresSafeArea().onTapGesture { link.play(.background) })
            .statusBarHidden()
            .preferredColorScheme(.dark)
            .task { await board.monitor(link: link) }
            .task { await navigation.monitor(board: board, link: link, store: expedition) }
            .task(id: host) { await expedition.monitor(host: host, link: link, board: board) }
            .onChange(of: expedition.scan?.id) { _, id in
                if id != nil, live { mode = .explore; showAnalyzedFrame = true; correctingName = false; objectName = ""; objectPage = 0 }
            }
            .onChange(of: scenePhase) { _, phase in
                navigation.setForeground(phase == .active)
                UIApplication.shared.isIdleTimerDisabled = phase == .active
            }
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .task(id: host) { await expedition.monitorRescue(host: host, link: link) }
            .sheet(isPresented: $showRescue) { rescuePanel }
            .sheet(isPresented: $showSettings) { settings }
        }
    }

    private var rescuePanel: some View {
        NavigationStack {
            Form {
                if let state = expedition.rescue {
                    if state.phase == "idle" {
                        TextField("Distress message", text: $distressMessage)
                        Toggle("Sound locator buzzer", isOn: $rescueSound)
                        Button("Start broadcasting SOS") {
                            Task { await expedition.changeRescue(["action": "start", "message": distressMessage,
                                                                  "sound": rescueSound ? "on" : "off"]) }
                        }.disabled(distressMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || distressMessage.utf8.count > 120)
                    } else {
                        Label(state.phase == "received" ? "Picked up by rescue receiver" :
                                state.phase == "starting" ? "Starting Bluetooth beacon…" : "Broadcasting SOS",
                              systemImage: state.phase == "received" ? "checkmark.circle" : "antenna.radiowaves.left.and.right")
                        Text(state.message)
                        Button("Stop rescue beacon", role: .destructive) {
                            Task { await expedition.changeRescue(["action": "stop", "session": state.session]) }
                        }
                    }
                } else {
                    Text("Beacon status unavailable. Connect to the UNO Q local network and check its address in Settings.")
                }
                if let error = expedition.rescueError { Text(error) }
            }
            .disabled(expedition.rescueBusy)
            .navigationTitle("Rescue Beacon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { showRescue = false } }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("SLEEVE").font(.system(size: 20, weight: .bold, design: .monospaced))
                Text(expedition.mission?.name ?? "Expedition 01").font(.system(size: 10, design: .monospaced))
                    .lineLimit(1).frame(maxWidth: 160, alignment: .leading)
            }
            ForEach([ExpeditionMode.explore, .navigation, .logbook], id: \.self) { item in
                Button {
                    link.play(item == .explore ? .explore : item == .scan ? .scanTab : item == .lab ? .researchTab : .logbook)
                    mode = item
                    if item == .logbook { Task { await expedition.loadLogbook() } }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(mode == item ? ink.opacity(0.16) : .clear)
                        .overlay(alignment: .bottom) { if mode == item { Rectangle().fill(ink).frame(height: 2) } }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                VStack(alignment: .trailing, spacing: 4) {
                    Text(missionTime(at: timeline.date)).monospacedDigit()
                    Text("\(expedition.mission?.discoveryCount ?? 0) DISCOVERIES")
                        .font(.system(size: 10, design: .monospaced))
                }
            }
            .onTapGesture { link.play(.missionClock) }
            Button {
                link.play(.settingsOpen)
                draftMission = expedition.mission?.name ?? "Expedition 01"
                showSettings = true
            } label: {
                Image(systemName: "gearshape").frame(width: 44, height: 44)
            }.buttonStyle(.plain).accessibilityLabel("Settings")
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Circle().fill(board.status == nil ? SleeveTheme.amber : ink).frame(width: 6, height: 6)
            Text(board.connection).font(.system(size: 10, weight: .bold, design: .monospaced))
            if let message = expedition.actionMessage {
                Text(message).lineLimit(1).foregroundStyle(SleeveTheme.amber)
                    .onTapGesture { link.play(.dismiss); expedition.actionMessage = nil }
            } else {
                Text(live ? (mode == .lab ? "LAB RECORDINGS AUTO-SAVE · HOLD A OFF" : "A PHOTO · B SCAN · C SAVE · HOLD A OFF") : "HOLD A TO OPEN CAMERA")
                    .font(.system(size: 10, design: .monospaced)).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Rescue Beacon") { showRescue = true }
                .buttonStyle(HUDAction(ink: SleeveTheme.amber, prominent: true))
            if mode != .logbook {
                Button(live ? "CAMERA OFF" : "CAMERA ON") {
                    link.play(live ? .cameraOff : .cameraOn)
                    if !board.camera() { expedition.actionMessage = "Connect to UNO Q first." }
                }
                .buttonStyle(HUDAction(ink: ink, prominent: false))
                .disabled(board.status == nil)
            }
        }
        .frame(minHeight: 44)
    }

    private var scanInstructions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(phaseTitle).font(.system(size: 15, weight: .bold, design: .monospaced))
            if live, let scan = expedition.scan, scan.phase == "NAME THIS OBJECT" || correctingName {
                Text("What is this? Name the object in the centre.").font(.system(size: 11, design: .monospaced))
                TextField("e.g. snus", text: $objectName).textFieldStyle(.roundedBorder).submitLabel(.done)
                Button(learning ? "LEARNING…" : "LEARN & SAVE") {
                    learning = true
                    Task {
                        if await expedition.learnScan(objectName) { correctingName = false }
                        learning = false
                    }
                }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(learning || objectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || objectName.count > 60)
                Text("Next B scan checks your saved objects first.").font(.system(size: 10, design: .monospaced))
            } else {
                Text(instruction).font(.system(size: 11, design: .monospaced))
                if let scan = expedition.scan, live, !scan.objects.isEmpty {
                    Text(scan.objects[min(objectPage, scan.objects.count-1)].summary).bold()
                    if scan.objects.count > 1 { PageButtons(index: $objectPage, count: scan.objects.count, label: "OBJECT") }
                    HStack {
                        Button(savedCurrent ? "SAVED" : "SAVE · C") { Task { await expedition.saveDiscovery() } }.disabled(expedition.saving || savedCurrent)
                        Button("RENAME") { correctingName = true; objectName = scan.objects.first?.label ?? "" }
                    }.buttonStyle(HUDAction(ink: ink, prominent: false))
                }
            }
            HStack {
                Button("SCAN · B") { showAnalyzedFrame = true; link.play(.scanStart); if !board.scanObject() { expedition.actionMessage = "Connect to UNO Q first." } }
                    .disabled(!live || scanBusy || learning)
                if expedition.scan?.finished == true {
                    Button(showAnalyzedFrame ? "LIVE" : "RESULT") { showAnalyzedFrame.toggle() }
                }
            }.buttonStyle(HUDAction(ink: ink, prominent: false))
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var savedCurrent: Bool {
        guard let scan = expedition.scan else { return false }
        return scan.id != nil && scan.saveEvent?.id == scan.id && scan.saveEvent?.phase == "DISCOVERY SAVED"
    }
    private var scanBusy: Bool {
        ["LOW LIGHT", "HOLD STEADY", "SCANNING", "MOTION SENSOR UNAVAILABLE"].contains(expedition.scan?.phase ?? "")
    }
    private var phaseTitle: String {
        if board.status == nil { return "CONNECT UNO Q" }
        if !live { return "CAMERA OFF" }
        return expedition.scan?.phase ?? "CONNECTING CAMERA"
    }
    private var instruction: String {
        if board.status == nil { return "Check power and Bluetooth. Live readings appear after reconnection." }
        if let issue = expedition.networkIssue { return issue }
        if !live { return "Hold A or tap CAMERA ON. Then point the camera and press B." }
        switch expedition.scan?.phase {
        case "LOW LIGHT": return "Add light to the scene. The scan continues automatically."
        case "HOLD STEADY": return "Keep your arm still for a moment."
        case "SCANNING": return "Analyzing this frame locally on UNO Q."
        case "SCAN COMPLETE": return "Press C or SAVE to record the image and sensor readings."
        case "NAME THIS OBJECT": return "Name this object to teach Sleeve."
        case "NO CLEAR MATCH": return "Try another angle or move closer, then press B again."
        case "MOTION SENSOR UNAVAILABLE": return "Reconnect the Movement module to continue scanning."
        case "TRY AGAIN", "SCAN UNAVAILABLE": return "Check the camera and sensor connection, then press B to retry."
        default: return "Point the camera at an object and press B."
        }
    }

    private var settings: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Settings page", selection: $settingsPage) { Text("EXPEDITION").tag(0); Text("DISPLAY").tag(1); Text("CONNECTION").tag(2) }.pickerStyle(.segmented)
                if settingsPage == 0 {
                    TextField("Mission name", text: $draftMission).textFieldStyle(.roundedBorder)
                    Button("SAVE MISSION") {
                        Task { settingsError = await expedition.renameMission(draftMission) ? "Mission saved." : "Could not save. Check connection." }
                    }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(draftMission.isEmpty || draftMission.count > 60)
                    if let settingsError { Text(settingsError) }
                } else if settingsPage == 1 {
                    HStack {
                        Picker("Accent", selection: $amberHUD) { Text("Green").tag(false); Text("Amber").tag(true) }.pickerStyle(.segmented)
                        Toggle("Motion readings", isOn: $showMotion)
                    }
                    HStack { Text("Text size"); Slider(value: $hudScale, in: 0.85...1.2, step: 0.05) }
                } else {
                    TextField("UNO Q hostname or IP", text: $host).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("Bluetooth: controls and sensors. Same Wi-Fi: camera and saved records.")
                }
                Spacer(minLength: 0)
            }.padding(16)
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } } }
        }.tint(ink)
    }

    private func missionTime(at date: Date) -> String {
        guard let start = expedition.mission.flatMap({ parseDate($0.startedAt) }) else { return "T+ —:—:—" }
        let seconds = max(0, Int(date.timeIntervalSince(start)))
        return String(format: "T+ %02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
    private func reading(_ value: Double?, _ unit: String, precision: Int = 1) -> String {
        guard let value else { return "—" }
        return "\(value.formatted(.number.precision(.fractionLength(precision)))) \(unit)"
    }
    private func vector(_ values: [Double]?, _ unit: String) -> String {
        guard let values else { return "—" }
        return values.map { $0.formatted(.number.precision(.fractionLength(1))) }.joined(separator: " / ") + " " + unit
    }
    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10, design: .monospaced)).foregroundStyle(ink.opacity(0.65))
            Text(value).font(.system(size: 12 * hudScale, weight: .bold, design: .monospaced))
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(6).frame(maxWidth: .infinity, alignment: .leading)
        .background(SleeveTheme.panel)
    }
}

struct HUDAction: ButtonStyle {
    let ink: Color
    let prominent: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .foregroundStyle(prominent ? SleeveTheme.background : ink)
            .padding(.horizontal, 12).frame(minHeight: 44)
            .background(prominent ? ink.opacity(configuration.isPressed ? 0.65 : 1) : ink.opacity(configuration.isPressed ? 0.2 : 0.08))
    }
}

struct CameraViewport: View {
    @ObservedObject var store: ExpeditionStore
    let live: Bool
    let showResult: Bool
    let ink: Color
    @State private var image: UIImage?
    @State private var imageIsResult = false
    @State private var loadedResultID: String?
    @State private var message = "Opening camera…"
    private var resultID: String? { showResult && store.scan?.finished == true ? store.scan?.id : nil }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Rectangle().fill(SleeveTheme.panel)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .accessibilityLabel(imageIsResult ? "Analyzed scan image" : live ? "Live camera view" : "Last captured photo")
                    if imageIsResult, let scan = store.scan, scan.id == loadedResultID {
                        boxes(scan.objects, image: image, size: geometry.size)
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: live ? "camera" : "camera.aperture").font(.system(size: 28))
                        Text(message).multilineTextAlignment(.center)
                    }
                    .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Text(imageIsResult ? "SCAN FRAME" : live ? "LIVE VIEW" : "LAST CAPTURE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(8).background(SleeveTheme.background.opacity(0.9)).padding(8)
                if let issue = store.networkIssue {
                    Text(issue).font(.system(size: 11, design: .monospaced))
                        .padding(8).background(SleeveTheme.background)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
            .clipped()
            .overlay { Rectangle().strokeBorder(ink.opacity(0.35), lineWidth: 1) }
        }
        .onTapGesture { store.play(.cameraView) }
        .task(id: "\(store.host)|\(live)|\(resultID ?? "live")") { await load() }
    }

    private func load() async {
        image = nil
        imageIsResult = false
        loadedResultID = nil
        message = live ? "Opening camera…" : "Hold A or tap CAMERA ON to explore."
        let snapshotID = resultID
        let path = snapshotID.map { "/scan/frame.jpg?id=\($0)" } ?? (live ? "/video/frame.jpg" : "/photos/latest.jpg")
        guard let url = store.url(path) else { message = "Enter the UNO Q address in Settings."; return }
        repeat {
            do {
                let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url,
                    cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3))
                guard !Task.isCancelled else { return }
                guard (response as? HTTPURLResponse)?.statusCode == 200, let next = UIImage(data: data) else {
                    image = nil
                    message = live ? "Camera unavailable. Check its USB connection." : "No saved photo yet. Hold A to open the camera."
                    if !live || snapshotID != nil { return }
                    try? await Task.sleep(for: .milliseconds(600))
                    continue
                }
                image = next
                imageIsResult = snapshotID != nil
                loadedResultID = snapshotID
            } catch {
                guard !Task.isCancelled else { return }
                image = nil
                message = "Could not reach the camera. Check the local network and UNO Q address."
            }
            if !live || snapshotID != nil { return }
            try? await Task.sleep(for: .milliseconds(120))
        } while !Task.isCancelled
    }

    private func boxes(_ objects: [Detection], image: UIImage, size: CGSize) -> some View {
        let scale = min(size.width / image.size.width, size.height / image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale
        return ForEach(Array(objects.enumerated()), id: \.offset) { _, object in
            Rectangle().strokeBorder(ink, lineWidth: 2)
                .overlay(alignment: .topLeading) {
                    Text(object.summary).font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(SleeveTheme.background).padding(4).background(ink)
                }
                .frame(width: object.width * width, height: object.height * height)
                .position(x: (size.width - width) / 2 + (object.x + object.width / 2) * width,
                          y: (size.height - height) / 2 + (object.y + object.height / 2) * height)
        }
    }
}

struct DiscoveryLogbookView: View {
    @ObservedObject var store: ExpeditionStore
    let ink: Color
    @State private var page = 0
    @State private var selected: Discovery?
    private var count: Int { max(1, (store.discoveries.count+2)/3) }
    var body: some View {
        VStack(spacing: 6) {
            if let issue = store.logbookIssue { TextPages(text: issue) }
            if store.discoveries.isEmpty { Text("No discoveries saved. Scan with B and name an object.").frame(maxHeight: .infinity) }
            else {
                HStack(spacing: 12) {
                    ForEach(Array(store.discoveries.dropFirst(min(page,count-1)*3).prefix(3))) { entry in
                        Button { selected = entry } label: {
                            VStack(spacing: 6) {
                                AsyncImage(url: store.url("/discoveries/\(entry.id)/photo.jpg")) { image in image.resizable().scaledToFit() } placeholder: { Image(systemName: "photo") }
                                    .frame(maxHeight: .infinity)
                                Text(entry.title).bold()
                                Text(entry.objects.first?.label ?? "Observation").lineLimit(1)
                                Text(displayDate(entry.capturedAt)).font(.system(size: 10, design: .monospaced))
                            }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).background(SleeveTheme.panel)
                        }.buttonStyle(.plain)
                    }
                }.frame(maxHeight: .infinity)
            }
            PageButtons(index: $page, count: count)
        }.task { await store.loadLogbook() }
        .sheet(item: $selected) { DiscoveryDetail(discovery: $0, store: store, ink: ink) }
    }
}

struct DiscoveryDetail: View {
    let discovery: Discovery
    @ObservedObject var store: ExpeditionStore
    let ink: Color
    @State private var section = 0
    @State private var note = ""
    @State private var message = ""
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("Discovery detail", selection: $section) { Text("IMAGE").tag(0); Text("READINGS").tag(1); Text("NOTES").tag(2) }.pickerStyle(.segmented)
                if section == 0 {
                    AsyncImage(url: store.url("/discoveries/\(discovery.id)/photo.jpg")) { image in image.resizable().scaledToFit() } placeholder: { ProgressView() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if section == 1 {
                    TextPages(text: ([discovery.missionName, displayDate(discovery.capturedAt), sensorLine(discovery.sensors)] + discovery.objects.map(\.summary)).joined(separator: "\n"))
                    Spacer(minLength: 0)
                } else {
                    NotePagesEditor(text: $note)
                    HStack {
                        Text(message).font(.caption)
                        Spacer()
                        Button(saving ? "SAVING…" : "SAVE NOTE") {
                            saving = true
                            Task { message = await store.saveNote(id: discovery.id, note: note) ? "Note saved" : "Not saved. Retry."; saving = false }
                        }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(saving)
                    }
                }
            }.padding(12).frame(maxHeight: .infinity, alignment: .top)
            .background(SleeveTheme.background).foregroundStyle(ink)
            .navigationTitle(discovery.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { note = discovery.note }
        }.tint(ink)
    }
}

func parseDate(_ value: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
}

func displayDate(_ value: String) -> String {
    parseDate(value)?.formatted(date: .abbreviated, time: .shortened) ?? value
}
