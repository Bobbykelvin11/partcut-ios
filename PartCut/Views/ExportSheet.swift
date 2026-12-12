import SwiftUI

struct ExportSheet: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var exporter: ExportRunner
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportDestination") private var destinationRaw = ExportRunner.Destination.photos.rawValue
    @AppStorage("exactCuts") private var exactCuts = false

    private var destination: ExportRunner.Destination { ExportRunner.Destination(rawValue: destinationRaw) ?? .photos }
    private var enabled: [Segment] { model.project.enabledSegments }
    private var totalBytes: Int64 { SizeEstimator.totalBytes(project: model.project, segments: enabled, exactCuts: exactCuts) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    switch exporter.state {
                    case .idle: setup
                    case .running(let index, let total, let progress, let name): running(index, total, progress, name)
                    case .finished(let summary, let urls, let failures): finished(summary, urls, failures)
                    case .failed(let message): failed(message)
                    }
                }
                .padding(14)
            }
            .background(Theme.bg)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { exporter.reset(); dismiss() }.disabled(exporter.isRunning) }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(exporter.isRunning)
        .presentationDetents([.large])
    }

    // MARK: states
    private var setup: some View {
        VStack(spacing: 12) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("DESTINATION").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.textDim)
                    Picker("Destination", selection: $destinationRaw) {
                        ForEach(ExportRunner.Destination.allCases) { d in Text(d.rawValue).tag(d.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Text(destinationHint).font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(enabled.count) clip\(enabled.count == 1 ? "" : "s") ready").font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    Text("\u{2248} \(ByteFormat.string(totalBytes)) \u{00B7} \(modeSummary)")
                        .font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
            }
            if model.project.viral != nil, !model.topViralExport.isEmpty {
                Button { model.startExportTopPicks(destination: destination) } label: {
                    Label("Export Top Viral Picks (\(model.topViralExport.count))", systemImage: "flame.fill")
                }
                .buttonStyle(PrimaryButtonStyle(color: ViralTier.blowUp.color))
                Text(model.topViralExport.map { s in "\(s.name) \u{00B7} \(model.viralReport(s)?.score ?? 0)" }.joined(separator: "   "))
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.textDim)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("Export All (\(enabled.count))") { model.startExport(all: true, destination: destination) }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(enabled.isEmpty).opacity(enabled.isEmpty ? 0.4 : 1)
            if let s = model.selected {
                Button("Export Selected: \(s.name)") { model.startExport(all: false, destination: destination) }
                    .buttonStyle(PrimaryButtonStyle(color: Theme.blue, filled: false))
            }
            Toggle("Frame-exact cuts (re-encode)", isOn: $exactCuts).tint(Theme.accent)
                .font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
        }
    }

    private var destinationHint: String {
        switch destination {
        case .photos: return "Saves every clip into a PartCut album in Photos. PartCut asks for Photos permission the first time."
        case .files: return "Exports the clips, then lets you pick a folder in Files or iCloud Drive."
        case .share: return "Exports the clips, then opens the share sheet (AirDrop, Messages, WhatsApp, TikTok...)."
        }
    }

    private var modeSummary: String {
        let plans = enabled.map { ExportPlanner.plan(segment: $0, defaultCrop: model.project.defaultCrop, watermark: model.project.watermark, sourceHasAudio: model.project.hasAudio, isHDR: model.project.isHDR, exactCuts: exactCuts) }
        let fast = plans.filter { $0.usesPassthrough }.count
        if fast == plans.count { return "lossless, no re-encode" }
        if fast == 0 { return "re-encoded at highest quality" }
        return "\(fast) lossless, \(plans.count - fast) re-encoded"
    }

    private func running(_ index: Int, _ total: Int, _ progress: Double, _ name: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Exporting clip \(index) of \(total)").font(.system(size: 18, weight: .bold)).foregroundColor(.white)
                Text(name).font(.system(size: 13)).foregroundColor(Theme.textDim)
                ProgressView(value: min(max((Double(index - 1) + progress) / Double(max(total, 1)), 0), 1)).tint(Theme.accent)
                ProgressView(value: min(max(progress, 0), 1)) { Text("This clip").font(.system(size: 11)).foregroundColor(Theme.textDim) }.tint(Theme.blue)
                Button("Cancel export") { exporter.cancel() }.buttonStyle(PrimaryButtonStyle(color: Theme.danger, filled: false))
                Text("Keep PartCut open until it finishes.").font(.system(size: 11)).foregroundColor(Theme.textDim)
            }
        }
    }

    private func finished(_ summary: String, _ urls: [URL], _ failures: [String]) -> some View {
        VStack(spacing: 12) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Done", systemImage: "checkmark.circle.fill").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.accent)
                    Text(summary).font(.system(size: 14)).foregroundColor(.white)
                    ForEach(failures, id: \.self) { f in
                        Text("\u{2022} " + f).font(.system(size: 12)).foregroundColor(Theme.danger)
                    }
                }
            }
            if !urls.isEmpty {
                Button("Save to Files") { Presenter.saveToFiles(urls) }.buttonStyle(PrimaryButtonStyle(color: Theme.blue))
                Button("Share") { Presenter.share(urls) }.buttonStyle(PrimaryButtonStyle(color: Theme.blue, filled: false))
            }
            Button("Export again") { exporter.reset() }.buttonStyle(PrimaryButtonStyle(color: Theme.accent, filled: false))
        }
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: 12) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Export problem", systemImage: "exclamationmark.triangle.fill").font(.system(size: 17, weight: .bold)).foregroundColor(Theme.danger)
                    Text(message).font(.system(size: 14)).foregroundColor(.white)
                }
            }
            Button("Try again") { exporter.reset() }.buttonStyle(PrimaryButtonStyle())
        }
    }
}
