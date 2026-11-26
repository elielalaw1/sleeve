import SwiftUI
import WatchKit

@main
struct SleeveApp: App {
    @StateObject private var link = SleeveLink()
    @State private var page = 0
    @AppStorage("sleeve.lastRescueReceipt") private var lastReceipt = ""
    @State private var site = "A"

    var body: some Scene {
        WindowGroup {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let fresh = timeline.date.timeIntervalSince(link.receivedAt) < 6
                let navFresh = fresh && abs(timeline.date.timeIntervalSince1970-link.navigationAt) < 4
                TabView(selection: $page) {
                    WatchReadout(title: fresh ? title : "LINK PAUSED", text: fresh ? ([link.resultSummary, instruction, link.saveMessage].filter { !$0.isEmpty }.joined(separator: "\n")) : "Open Sleeve on iPhone.")
                        .tag(0)
                    VStack(spacing: 8) {
                        Text("ENVIRONMENT").font(.system(size: 11, weight: .bold, design: .monospaced))
                        reading("Temperature", at: 0, fresh: fresh)
                        reading("Humidity", at: 1, fresh: fresh)
                        reading("Light", at: 2, fresh: fresh)
                    }.padding(4).tag(1)
                    WatchReadout(title: fresh ? link.fieldTitle : "LINK PAUSED", text: fresh ? link.fieldInstruction : "Open Sleeve on iPhone.").tag(2)
                    VStack(spacing: 6) {
                        Text("RECORD SITE").font(.system(size: 11, weight: .bold, design: .monospaced))
                        Button("SITE \(site) · CHANGE") { site = site == "A" ? "B" : "A" }.buttonStyle(.plain).frame(height: 30)
                        Button("RECORD \(site)") { link.requestFieldAction("site", parameters: ["site": site]) }
                            .buttonStyle(PixelAction()).disabled(!fresh || !link.reachable || !link.fieldCanCapture || link.fieldCommandPending)
                        if link.fieldPhase == "RUNNING" {
                            Button("CANCEL") {
                                link.requestFieldAction("cancel", parameters: ["id": String(link.fieldEventID.split(separator: "|").first ?? "")])
                            }.buttonStyle(PixelAction()).disabled(!link.reachable || link.fieldCommandPending)
                        }
                    }.padding(4).tag(3)
                    VStack(spacing: 8) {
                        Text(link.assistantTitle).font(.system(size: 12, weight: .bold, design: .monospaced))
                        if link.alertID != nil {
                            Button("ACKNOWLEDGE") { link.acknowledge() }.buttonStyle(PixelAction()).disabled(!fresh || !link.reachable || link.acknowledging)
                        } else { Text("No active alert").font(.caption) }
                        Text("\(link.discoveryCount) discoveries").font(.caption)
                    }.padding(4).tag(4)
                    VStack(spacing: 6) {
                        Text(navFresh ? link.navigationTitle : "NAVIGATION PAUSED")
                            .font(.system(size: 11, weight: .bold, design: .monospaced)).lineLimit(2)
                        Image(systemName: navFresh && link.navigationState == 3 ? "arrow.up" : navFresh && link.navigationState == 2 ? "location.circle" : "location.slash")
                            .font(.system(size: 35, weight: .bold))
                            .rotationEffect(.degrees(navFresh && link.navigationState == 3 ? link.navigationAngle : 0))
                        Text(navFresh && link.navigationDistance >= 0 ? String(format: "≈ %.1f m to base", link.navigationDistance) : "Open Sleeve on iPhone")
                            .font(.system(size: 12, design: .monospaced))
                        if navFresh {
                            Text("USB camera-relative").font(.caption2)
                        }
                    }.padding(4).tag(5)
                    WatchReadout(title: "Rescue Beacon", text: !fresh || link.rescuePhase == "offline" ? "Check iPhone connection" :
                        link.rescuePhase == "received" ? "Picked up by rescue receiver" :
                        link.rescuePhase == "broadcasting" ? "Broadcasting SOS" :
                        link.rescuePhase == "starting" ? "Starting beacon…" : "Beacon off").tag(6)
                }
                .tabViewStyle(.page)
                .onChange(of: page) { _, selected in
                    link.play(selected == 0 ? .watchScan : selected == 1 ? .watchEnvironment : .researchTab)
                    WKInterfaceDevice.current().play(.click)
                }
            }
            .foregroundStyle(SleeveTheme.green)
            .background(SleeveTheme.background.ignoresSafeArea())
            .onChange(of: link.rescuePhase) { _, state in
                if state == "received", !link.rescueSession.isEmpty, lastReceipt != link.rescueSession {
                    lastReceipt = link.rescueSession
                    page = 6
                    WKInterfaceDevice.current().play(.success)
                } else if state == "broadcasting" { page = 6 }
            }
            .onChange(of: link.navigationState) { old, state in
                if state != old && state >= 2 && abs(Date().timeIntervalSince1970-link.navigationAt) < 4 {
                    page = 5
                    WKInterfaceDevice.current().play(state == 2 ? .notification : .click)
                }
            }
            .onChange(of: link.fieldEventID) { old, event in
                guard !event.isEmpty, event != old, Date().timeIntervalSince(link.receivedAt) < 6,
                      abs(Date().timeIntervalSince1970 - link.fieldEventAt) < 10 else { return }
                page = 2
                if link.fieldPhase == "DONE" { WKInterfaceDevice.current().play(.success) }
                else if link.fieldPhase == "ERROR" { WKInterfaceDevice.current().play(.retry) }
                else if link.fieldPhase == "CANCELLED" { WKInterfaceDevice.current().play(.stop) }
                else { WKInterfaceDevice.current().play(.start) }
            }
            .onChange(of: link.assistantTitle) { _, _ in
                if link.assistantCaution && Date().timeIntervalSince(link.receivedAt) < 6 {
                    WKInterfaceDevice.current().play(.notification)
                }
            }
            .onChange(of: link.scanPhase) { _, phase in
                guard Date().timeIntervalSince(link.receivedAt) < 6 else { return }
                switch phase {
                case "HOLD STEADY": WKInterfaceDevice.current().play(.directionDown)
                case "SCANNING": WKInterfaceDevice.current().play(.start)
                case "LOW LIGHT": WKInterfaceDevice.current().play(.notification)
                case "SCAN COMPLETE": WKInterfaceDevice.current().play(.success)
                case "NAME THIS OBJECT", "NO CLEAR MATCH", "TRY AGAIN", "SCAN UNAVAILABLE", "SENSOR LINK LOST":
                    WKInterfaceDevice.current().play(.retry)
                default: break
                }
            }
            .onChange(of: link.saveEventID) { old, new in
                guard !new.isEmpty, Date().timeIntervalSince(link.receivedAt) < 6,
                      Date().timeIntervalSince1970 - link.saveOccurredAt < 8 else { return }
                WKInterfaceDevice.current().play(link.saveMessage.hasPrefix("Discovery") ? .notification : .retry)
            }
        }
    }

    private var warning: Bool {
        ["LOW LIGHT", "TRY AGAIN", "NO CLEAR MATCH", "SCAN UNAVAILABLE", "SENSOR LINK LOST",
         "MOTION SENSOR UNAVAILABLE", "UNO Q OFFLINE", "SENSOR DATA STALE"].contains(link.scanPhase)
    }

    private var title: String {
        switch link.scanPhase {
        case "READY TO SCAN": link.assistantTitle.isEmpty ? "READY TO EXPLORE" : link.assistantTitle.uppercased()
        case "CAMERA OFF": "CAMERA OFF"
        case "SCAN COMPLETE": "OBJECT FOUND"
        default: link.scanPhase
        }
    }

    private var instruction: String {
        switch link.scanPhase {
        case "CAMERA OFF": "Hold A to open the camera."
        case "READY TO SCAN": link.assistantInstruction.isEmpty ? "Point the camera. Press B to scan." : link.assistantInstruction
        case "LOW LIGHT": "Add light to the scene."
        case "HOLD STEADY": "Keep your arm still."
        case "SCANNING": "Analyzing the camera image…"
        case "SCAN COMPLETE": "Press C to save this discovery."
        case "NAME THIS OBJECT": "Name this object on your iPhone."
        case "NO CLEAR MATCH": "Try a different angle. Press B again."
        case "MOTION SENSOR UNAVAILABLE": "Check the movement module."
        case "UNO Q OFFLINE", "SENSOR LINK LOST", "SENSOR DATA STALE": "Check UNO Q power and connection."
        default: "Check the iPhone for details."
        }
    }

    private func reading(_ name: String, at index: Int, fresh: Bool) -> some View {
        HStack(spacing: 4) {
            Text(name).font(.system(size: 10, weight: .medium, design: .monospaced))
            Text(fresh && link.environment.indices.contains(index) ? link.environment[index] : "—")
                .font(.system(size: 16, weight: .bold, design: .monospaced))
        }
        .contentShape(Rectangle())
        .onTapGesture { link.play(index == 0 ? .temperature : index == 1 ? .humidity : .light) }
    }
}

struct WatchReadout: View {
    let title: String
    let text: String
    @State private var page = 0
    private var chunks: [String] {
        let chars = Array(text)
        return stride(from: 0, to: max(1,chars.count), by: 72).map { String(chars[$0..<min($0+72, chars.count)]) }
    }
    var body: some View {
        VStack(spacing: 4) {
            Text(title.uppercased()).font(.system(size: 12, weight: .bold, design: .monospaced)).lineLimit(2).minimumScaleFactor(0.7)
            Text(chunks[min(page,chunks.count-1)]).font(.system(size: 12, design: .monospaced)).frame(maxHeight: .infinity)
            if chunks.count > 1 {
                HStack {
                    Button("‹") { page = max(0,page-1) }.frame(minWidth: 36,minHeight: 36).disabled(page == 0)
                    Text("\(page+1)/\(chunks.count)").font(.caption2)
                    Button("›") { page = min(chunks.count-1,page+1) }.frame(minWidth: 36,minHeight: 36).disabled(page+1 == chunks.count)
                }.buttonStyle(.plain)
            }
        }.padding(4).onChange(of: text) { _, _ in page = 0 }
    }
}
