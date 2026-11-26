import SwiftUI

struct FieldAdaptive: Decodable {
    let code, title, instruction: String
    let caution: Bool
}
struct FieldSite: Decodable, Identifiable {
    let id, capturedAt: String
    let averages: SensorSnapshot
    let samples: Int
    let duration: Double
}
struct FieldSpecimen: Decodable, Identifiable {
    let id, name, note, createdAt: String
    let views: Int
}
struct FieldBaseline: Decodable, Identifiable {
    let id, name, createdAt: String
}
struct SiteComparison: Decodable {
    let title, detail: String
    let differences: SensorSnapshot
    let lines: [String]
}
struct FieldResult: Decodable {
    let title, detail: String
    let specimenId, baselineId: String?
    let changedPercent: Double?
    let inliers: Int?
    let site: FieldSite?
    let sites: [FieldSite]?
    let comparison: SiteComparison?
    let lines: [String]?
}
struct FieldJob: Decodable, Identifiable {
    let id, kind, phase, title, detail: String
    let progress, updatedAt: Double
    let result: FieldResult?
    var running: Bool { phase == "RUNNING" }
}
struct FieldState: Decodable {
    let adaptive: FieldAdaptive
    let job: FieldJob?
    let sites: [FieldSite]
    let specimens: [FieldSpecimen]
    let baselines: [FieldBaseline]
    let comparison: SiteComparison?
}

struct GuidanceBanner: View {
    let guidance: FieldAdaptive
    let ink: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(guidance.title.uppercased()).font(.system(size: 12, weight: .bold, design: .monospaced))
            Text(guidance.instruction).font(.system(size: 11, design: .monospaced))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(guidance.caution ? SleeveTheme.amber : ink)
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(SleeveTheme.background.opacity(0.92))
    }
}

struct FieldLabView: View {
    @ObservedObject var store: ExpeditionStore
    let live: Bool
    let ink: Color
    @State private var section = 0
    @State private var step = 0
    @State private var specimenName = ""
    @State private var baselineName = "Camp"
    @State private var specimenIndex = 0
    @State private var baselineIndex = 0
    @State private var alignmentOverlay = false
    @State private var showSitePhotos = false
    @State private var editingSpecimen: FieldSpecimen?
    @FocusState private var editing: Bool
    private var busy: Bool { store.fieldSubmitting || store.fieldJob?.running == true }
    private var specimens: [FieldSpecimen] { store.field?.specimens ?? [] }
    private var baselines: [FieldBaseline] { store.field?.baselines ?? [] }
    private var specimen: FieldSpecimen? { specimens.isEmpty ? nil : specimens[min(specimenIndex, specimens.count-1)] }
    private var baseline: FieldBaseline? { baselines.isEmpty ? nil : baselines[min(baselineIndex, baselines.count-1)] }
    var body: some View {
        VStack(spacing: 6) {
            Picker("Field tools", selection: $section) {
                Text("COMPARE SITES").tag(0); Text("OBJECT LIBRARY").tag(1); Text("SCENE CHANGES").tag(2)
            }.pickerStyle(.segmented).onChange(of: section) { _, _ in step = 0; store.play(.researchTab) }
            if let job = store.fieldJob {
                HStack(spacing: 8) {
                    Image(systemName: job.running ? "record.circle" : job.phase == "DONE" ? "checkmark.circle.fill" : "xmark.circle")
                    Text(job.running ? job.title : job.phase == "DONE" ? "Saved to logbook" : job.title).bold().lineLimit(1)
                    if job.running { ProgressView(value: job.progress).frame(width: 90) }
                    Spacer()
                    if job.running {
                        Button("CANCEL") { Task { await store.fieldAction("cancel", ["id": job.id]) } }
                            .buttonStyle(HUDAction(ink: ink, prominent: false)).disabled(store.fieldSubmitting)
                    } else { Text(job.phase == "CANCELLED" || job.phase == "ERROR" ? "Not saved" : "Complete").font(.caption) }
                }.frame(height: 44).padding(.horizontal, 8).background(ink.opacity(0.1))
            }
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .bottom) {
                    if showSitePhotos && section == 0 {
                        HStack { photo("/field/image/site/A", "SITE A"); photo("/field/image/site/B", "SITE B") }
                    } else if let job = store.fieldJob, job.phase == "DONE", step == 1 && section == 2 && job.kind == "changes" {
                        HStack { photo("/field/image/reference/\(job.id)", "REFERENCE"); photo("/field/image/job/\(job.id)", "CURRENT") }
                    } else {
                        CameraViewport(store: store, live: live, showResult: false, ink: ink)
                            .overlay {
                                if alignmentOverlay, let baseline, section == 2 {
                                    AsyncImage(url: store.url("/field/image/baseline/\(baseline.id)")) { image in image.resizable().scaledToFit().opacity(0.35) } placeholder: { Color.clear }.allowsHitTesting(false)
                                }
                            }
                    }
                    if let guidance = store.field?.adaptive {
                        Text(guidance.title + " · " + guidance.instruction).font(.system(size: 10, design: .monospaced))
                            .padding(6).frame(maxWidth: .infinity).background(SleeveTheme.background.opacity(0.9))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(alignment: .leading, spacing: 6) {
                    if let issue = store.fieldIssue { TextPages(text: issue) }
                    if section == 0 { siteControls }
                    else if section == 1 { libraryControls }
                    else { sceneControls }
                    Spacer(minLength: 0)
                }.frame(width: 330)
            }.frame(maxHeight: .infinity)
        }
        .sheet(item: $editingSpecimen) { SpecimenEditor(specimen: $0, store: store, ink: ink) }
    }
    private var siteControls: some View {
        VStack(spacing: 6) {
            Text("6 seconds + photo · stops automatically").font(.system(size: 10, design: .monospaced))
            ForEach(["A", "B"], id: \.self) { id in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SITE \(id)").bold()
                        Text(store.field?.sites.first(where: { $0.id == id }).map { sensorLine($0.averages) } ?? "Not recorded")
                            .font(.system(size: 10, design: .monospaced))
                    }
                    Spacer()
                    Button("RECORD \(id)") { action("site", ["site": id]) }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(busy || !live)
                }
            }
            if let comparison = store.field?.comparison {
                Text(comparison.lines.joined(separator: "\n")).font(.system(size: 10, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading)
                Button(showSitePhotos ? "LIVE CAMERA" : "COMPARE PHOTOS") { showSitePhotos.toggle() }.buttonStyle(.plain).frame(height: 32)
            }
        }
    }
    private var libraryControls: some View {
        VStack(spacing: 6) {
            Text("Name new objects directly in SCAN.").font(.system(size: 11, design: .monospaced))
            if let specimen {
                PageButtons(index: $specimenIndex, count: specimens.count, label: "OBJECT")
                Text(specimen.name).bold().lineLimit(2)
                Text("\(specimen.views) saved views").font(.caption)
                HStack {
                    Button("ADD ANGLE") { action("addView", ["id": specimen.id]) }.disabled(busy || !live || specimen.views >= 6)
                    Button("NAME / NOTES") { editingSpecimen = specimen }
                }.buttonStyle(HUDAction(ink: ink, prominent: false))
            } else { Text("No named objects yet. Scan with B and give the object a name.") }
        }
    }
    private var sceneControls: some View {
        VStack(spacing: 6) {
            Picker("Scene task", selection: $step) { Text("NEW SCENE").tag(0); Text("REVISIT").tag(1) }.pickerStyle(.segmented)
            if step == 0 {
                TextField("Scene name", text: $baselineName).textFieldStyle(.roundedBorder).focused($editing).submitLabel(.done).onSubmit { editing = false }
                Text("Keep fixed background details in view.").font(.system(size: 11, design: .monospaced))
                Button("SAVE BASELINE") { action("baseline", ["name": baselineName]) }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(busy || !live || baselineName.isEmpty)
            } else if let baseline {
                PageButtons(index: $baselineIndex, count: baselines.count, label: "SCENE")
                Text(baseline.name).bold().lineLimit(1)
                Toggle("Alignment overlay", isOn: $alignmentOverlay).font(.system(size: 11, design: .monospaced))
                Button("CHECK CHANGES") { action("changes", ["id": baseline.id]) }.buttonStyle(HUDAction(ink: ink, prominent: true)).disabled(busy || !live)
            } else { Text("Save a scene baseline first.") }
        }
    }
    private func action(_ name: String, _ values: [String: String] = [:]) {
        editing = false; store.play(.recordSite)
        Task { await store.fieldAction(name, values) }
    }
    private func photo(_ path: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption)
            AsyncImage(url: store.url(path + "?v=" + String(store.fieldJob?.updatedAt ?? 0))) { image in image.resizable().scaledToFit() } placeholder: { Text("No image") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PageButtons: View {
    @Binding var index: Int
    let count: Int
    var label = "PAGE"
    private var current: Int { min(index, max(0, count-1)) }
    var body: some View {
        HStack(spacing: 8) {
            Button { index = max(0, current-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.disabled(current == 0)
            Spacer(minLength: 0)
            Text("\(label) \(count == 0 ? 0 : current+1) / \(count)").font(.system(size: 10, design: .monospaced))
            Spacer(minLength: 0)
            Button { index = min(count-1, current+1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.disabled(current+1 >= count)
        }.buttonStyle(.plain)
    }
}

struct TextPages: View {
    let text: String
    @State private var page = 0
    private var chunks: [String] { let chars = Array(text); return stride(from: 0, to: max(1, chars.count), by: 140).map { String(chars[$0..<min($0+140, chars.count)]) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(chunks[min(page, chunks.count-1)]).font(.system(size: 12, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
            if chunks.count > 1 { PageButtons(index: $page, count: chunks.count, label: "TEXT") }
        }.onChange(of: text) { _, _ in page = 0 }
    }
}

struct NotePagesEditor: View {
    @Binding var text: String
    @State private var page = 0
    private var count: Int { min(25, text.count / 80 + 1) }
    private var segment: Binding<String> {
        Binding(get: {
            let chars = Array(text); let start = min(page*80, chars.count)
            return String(chars[start..<min(start+80, chars.count)])
        }, set: { value in
            var chars = Array(text); let start = min(page*80, chars.count)
            chars.replaceSubrange(start..<min(start+80, chars.count), with: Array(value.prefix(80)))
            text = String(chars.prefix(2000))
        })
    }
    var body: some View {
        VStack(spacing: 4) {
            TextField("Field notes", text: segment, axis: .vertical).lineLimit(3...3).textFieldStyle(.roundedBorder)
            PageButtons(index: $page, count: count, label: "NOTE")
        }
    }
}

struct SpecimenEditor: View {
    let specimen: FieldSpecimen
    @ObservedObject var store: ExpeditionStore
    let ink: Color
    @State private var name = ""
    @State private var note = ""
    @State private var message: String?
    @State private var submittedID: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                NotePagesEditor(text: $note)
                Button("SAVE SPECIMEN") {
                    store.play(.renameSpecimen)
                    Task {
                        let accepted = await store.fieldAction("updateSpecimen", ["id": specimen.id, "name": name, "note": note])
                        if accepted { submittedID = store.fieldJob?.id; message = "Saving specimen…" }
                        else { message = "Could not submit changes. Check the connection." }
                    }
                }.disabled(store.fieldSubmitting || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 60 || note.count > 2000)
                if let message { Text(message) }
            }
            .padding(12)
            .navigationTitle("Specimen")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { store.play(.dismiss); dismiss() } } }
            .onAppear { name = specimen.name; note = specimen.note }
            .onChange(of: store.fieldJob?.phase) { _, phase in
                guard store.fieldJob?.id == submittedID else { return }
                if phase == "DONE" { dismiss() }
                else if phase == "ERROR" { message = store.fieldJob?.detail }
            }
        }.tint(ink)
    }
}

func sensorLine(_ values: SensorSnapshot) -> String {
    func value(_ number: Double?, _ unit: String) -> String {
        number.map { "\($0.formatted(.number.precision(.fractionLength(1)))) \(unit)" } ?? "—"
    }
    return "\(value(values.temperature,"°C")) · \(value(values.humidity,"% RH")) · \(value(values.lux,"lx"))"
}

struct LogbookView: View {
    @ObservedObject var store: ExpeditionStore
    let ink: Color
    @State private var section = 0
    @State private var page = 0
    @State private var selected: FieldJob?
    @State private var showTools = false
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Picker("Logbook", selection: $section) { Text("DISCOVERIES").tag(0); Text("FIELD RECORDINGS").tag(1) }.pickerStyle(.segmented)
                Button("FIELD TOOLS") { showTools = true }.buttonStyle(.plain).frame(minHeight: 36)
                Button { Task { await store.loadLogbook() } } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 36) }
            }
            if section == 0 { DiscoveryLogbookView(store: store, ink: ink) }
            else {
                if let issue = store.logbookIssue { TextPages(text: issue) }
                if store.fieldHistory.isEmpty { Text("Completed field recordings save here automatically.").frame(maxHeight: .infinity) }
                else {
                    HStack(spacing: 12) {
                        ForEach(Array(store.fieldHistory.dropFirst(min(page,max(0,(store.fieldHistory.count-1)/3))*3).prefix(3))) { entry in
                            Button { selected = entry } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(entry.kind.uppercased()).font(.caption)
                                    Text(entry.title).bold().lineLimit(3)
                                    Text(Date(timeIntervalSince1970: entry.updatedAt), style: .date)
                                    Text(Date(timeIntervalSince1970: entry.updatedAt), style: .time)
                                    Label("Saved", systemImage: "checkmark.circle.fill").font(.caption)
                                }.padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(SleeveTheme.panel)
                            }.buttonStyle(.plain)
                        }
                    }.frame(maxHeight: .infinity)
                }
                PageButtons(index: $page, count: max(1,(store.fieldHistory.count+2)/3))
            }
        }.task { await store.loadLogbook() }
        .sheet(item: $selected) { FieldHistoryDetail(entry: $0, store: store, ink: ink) }
        .sheet(isPresented: $showTools) {
            NavigationStack {
                FieldLabView(store: store, live: store.board?.status?.cameraEnabled == true, ink: ink).padding(12)
                    .navigationTitle("Field tools").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showTools = false } } }
            }.preferredColorScheme(.dark)
        }
    }
}

struct FieldHistoryDetail: View {
    let entry: FieldJob
    @ObservedObject var store: ExpeditionStore
    let ink: Color
    @State private var section = 0
    @State private var imagePage = 0
    @Environment(\.dismiss) private var dismiss
    private var detail: String {
        var parts = [entry.title, Date(timeIntervalSince1970: entry.updatedAt).formatted(), entry.detail]
        if let result = entry.result {
            let sites = result.sites ?? result.site.map { [$0] } ?? []
            parts += sites.map { "Site \($0.id) · \($0.samples) samples\n" + sensorLine($0.averages) }
            parts += result.comparison?.lines ?? result.lines ?? []
        }
        return parts.joined(separator: "\n")
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                Picker("Recording detail", selection: $section) { Text("RESULT & READINGS").tag(0); Text("IMAGES").tag(1) }.pickerStyle(.segmented)
                if section == 0 { TextPages(text: detail); Spacer(minLength: 0) }
                else {
                    AsyncImage(url: store.url("/field/image/\(imagePage == 0 ? "job" : "reference")/\(entry.id)")) { image in image.resizable().scaledToFit() } placeholder: { Text("No image recorded for this view") }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    PageButtons(index: $imagePage, count: entry.kind == "compare" || entry.kind == "recognize" || entry.kind == "changes" ? 2 : 1, label: "IMAGE")
                }
            }.padding(12).frame(maxHeight: .infinity, alignment: .top)
            .foregroundStyle(ink).background(SleeveTheme.background)
            .navigationTitle("Saved field recording").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.preferredColorScheme(.dark)
    }
}
