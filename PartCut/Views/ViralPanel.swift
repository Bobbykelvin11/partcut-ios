import SwiftUI
import UIKit

extension ViralTier {
    var color: Color {
        switch self {
        case .blowUp: return Color(red: 1.0, green: 0.36, blue: 0.22)
        case .strong: return Color(red: 1.0, green: 0.80, blue: 0.22)
        case .solid: return Theme.accent
        case .low: return Theme.textDim
        }
    }
}

/// Small score pill used on clip cards.
struct ViralBadge: View {
    let report: ViralReport
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: report.isTopPick ? "flame.fill" : "chart.line.uptrend.xyaxis").font(.system(size: 10, weight: .bold))
            Text("\(report.score)").font(.system(size: 11, weight: .heavy))
        }
        .foregroundColor(.black)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(report.tier.color))
    }
}

struct ViralPanel: View {
    @ObservedObject var model: EditorModel
    var onExportPicks: () -> Void
    @AppStorage("viralSpeechLang") private var speechLang = SpeechLang.enUS.rawValue

    var body: some View {
        VStack(spacing: 12) {
            header
            if let a = model.project.viral, !model.viralBusy {
                summary(a)
                controls
                let list = model.viralSegments
                if list.isEmpty {
                    Card {
                        Text(model.viralPicksOnly ? "No Top Picks (85+) yet. Turn off \"Viral Picks only\" to see every split, or try shorter splits with a strong opening."
                                                  : "No splits yet.")
                            .font(.system(size: 13)).foregroundColor(Theme.textDim)
                    }
                }
                ForEach(list) { s in
                    ViralReportCard(model: model, segment: s, index: model.index(of: s.id) ?? 0, report: model.viralReport(s))
                }
            }
        }
    }

    private var header: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill").foregroundColor(ViralTier.blowUp.color).font(.system(size: 20, weight: .bold))
                    Text("Viral AI Analyzer").font(.system(size: 18, weight: .heavy)).foregroundColor(.white)
                }
                Text("Finds the splits most likely to blow up on TikTok, Facebook Reels, Instagram Reels and YouTube Shorts. It listens to the hook, energy and pacing, looks for faces and scene changes, and reads what is said. Free, on your phone.")
                    .font(.system(size: 12)).foregroundColor(Theme.textDim)
                if model.viralBusy {
                    ProgressView(value: min(max(model.viralProgress, 0), 1)).tint(ViralTier.blowUp.color)
                    Text(model.viralStatus).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    Button("Cancel") { model.cancelViral() }.buttonStyle(PrimaryButtonStyle(color: Theme.danger, filled: false))
                } else {
                    HStack(spacing: 8) {
                        Text("Speech").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.textDim)
                        Picker("Speech", selection: $speechLang) {
                            ForEach(SpeechLang.allCases) { l in Text(l.label).tag(l.rawValue) }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        Spacer(minLength: 0)
                    }
                    Button {
                        model.analyzeViral()
                    } label: {
                        Label(model.project.viral == nil ? "Analyze Viral Picks" : "Re-analyze Viral Picks", systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryButtonStyle(color: ViralTier.blowUp.color))
                    if model.viralIsStale {
                        Text("Some splits changed since the last analysis. Tap Re-analyze to score them.")
                            .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.orange)
                    }
                }
            }
        }
    }

    private func summary(_ a: ViralAnalysis) -> some View {
        let picks = a.topPicks.filter { r in model.project.segments.contains { $0.id == r.segmentID && $0.startMs == r.startMs && $0.endMs == r.endMs } }
        let exportCount = model.topViralExport.count
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                Text(picks.isEmpty ? "No \u{1F525} Top Picks this time" : "\u{1F525} \(picks.count) Top Pick\(picks.count == 1 ? "" : "s") likely to blow up")
                    .font(.system(size: 16, weight: .heavy)).foregroundColor(.white)
                Text("Scored by \(a.engine.title)").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.textDim)
                ForEach(a.notes, id: \.self) { n in
                    Text("\u{2022} " + n).font(.system(size: 11)).foregroundColor(Theme.textDim)
                }
                Button { onExportPicks() } label: {
                    Label(picks.isEmpty ? "Export Best Splits (\(exportCount))" : "Export Top Viral Picks (\(exportCount))", systemImage: "square.and.arrow.up.fill")
                }
                .buttonStyle(PrimaryButtonStyle(color: ViralTier.blowUp.color))
                .disabled(exportCount == 0).opacity(exportCount == 0 ? 0.4 : 1)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            Picker("Sort", selection: $model.viralSort) {
                ForEach(ViralSortMode.allCases) { m in Text(m.title).tag(m) }
            }
            .pickerStyle(.segmented)
            Toggle(isOn: $model.viralPicksOnly) {
                Label("Viral Picks only (85+)", systemImage: "flame").font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
            }
            .tint(ViralTier.blowUp.color)
        }
        .padding(.horizontal, 2)
    }
}

struct ViralReportCard: View {
    @ObservedObject var model: EditorModel
    let segment: Segment
    let index: Int
    let report: ViralReport?
    @State private var copied = false

    var body: some View {
        let color = Theme.color(index)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                Text("\(index + 1)").font(.system(size: 13, weight: .heavy)).foregroundColor(.black)
                    .frame(width: 26, height: 26).background(Circle().fill(color))
                VStack(alignment: .leading, spacing: 2) {
                    Text(segment.name).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    Text("\(Timecode.format(ms: segment.startMs)) \u{00B7} \(Timecode.spoken(ms: segment.durationMs))")
                        .font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundColor(Theme.textDim)
                }
                Spacer(minLength: 0)
                if let r = report {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(r.score)").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundColor(r.tier.color)
                        Text("/ 100").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.textDim)
                    }
                }
            }
            if let r = report {
                HStack(spacing: 6) {
                    Text(r.tier.title).font(.system(size: 13, weight: .heavy)).foregroundColor(r.tier.color)
                    if r.isTopPick {
                        Text("TOP PICK").font(.system(size: 10, weight: .heavy)).foregroundColor(.black)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(r.tier.color))
                    }
                }
                platforms(r)
                section("Why it can blow up", r.reasons, icon: "checkmark.seal.fill", tint: Theme.accent)
                if !r.tips.isEmpty { section("To boost it", r.tips, icon: "lightbulb.fill", tint: Theme.orange) }
                postKit(r)
                HStack(spacing: 8) {
                    Button { model.select(segment.id); model.playSelected() } label: { Label("Play", systemImage: "play.fill") }
                        .buttonStyle(PrimaryButtonStyle(color: Theme.blue, filled: false))
                    Button { model.select(segment.id); model.tab = .clips } label: { Label("Edit", systemImage: "pencil") }
                        .buttonStyle(PrimaryButtonStyle(color: .white, filled: false))
                }
            } else {
                Text(model.project.viral == nil ? "Not analyzed yet." : "Changed since the last analysis \u{2014} tap Re-analyze Viral Picks.")
                    .font(.system(size: 12)).foregroundColor(Theme.textDim)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(report?.isTopPick == true ? ViralTier.blowUp.color : Color.clear, lineWidth: 2))
    }

    private func platforms(_ r: ViralReport) -> some View {
        let best = r.bestPlatforms
        return VStack(alignment: .leading, spacing: 6) {
            Text("PLATFORM FIT").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.textDim)
            ForEach(r.platforms, id: \.platform) { p in
                HStack(spacing: 8) {
                    Text(p.platform.title).font(.system(size: 12, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 112, alignment: .leading)
                    ProgressView(value: Double(p.score) / 100).tint(best.first == p.platform ? ViralTier.blowUp.color : Theme.blue)
                    Text("\(p.score)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(.white)
                        .frame(width: 28, alignment: .trailing)
                    if let rank = best.firstIndex(of: p.platform) {
                        Text("#\(rank + 1)").font(.system(size: 10, weight: .heavy)).foregroundColor(.black)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(rank == 0 ? ViralTier.blowUp.color : Theme.orange))
                    } else {
                        Color.clear.frame(width: 24, height: 1)
                    }
                }
            }
            if let first = best.first {
                Text("Best on \(first.title)" + (best.count > 1 ? ", then \(best[1].title)" : ""))
                    .font(.system(size: 12, weight: .bold)).foregroundColor(ViralTier.blowUp.color)
            }
        }
    }

    private func section(_ title: String, _ items: [String], icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased()).font(.system(size: 11, weight: .bold)).foregroundColor(Theme.textDim)
            ForEach(items, id: \.self) { t in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: icon).font(.system(size: 11)).foregroundColor(tint).padding(.top, 2)
                    Text(t).font(.system(size: 13, weight: .medium)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func postKit(_ r: ViralReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("READY-TO-POST").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.textDim)
            Text(r.hookTitle).font(.system(size: 15, weight: .heavy)).foregroundColor(.white)
            Text(r.caption).font(.system(size: 13)).foregroundColor(.white.opacity(0.9))
            Text(r.hashtags.joined(separator: " ")).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.blue)
            Button {
                UIPasteboard.general.string = r.copyText
                copied = true
                Task { @MainActor in try? await Task.sleep(nanoseconds: 1_800_000_000); copied = false }
            } label: {
                Label(copied ? "Copied!" : "Copy Title, Caption & Hashtags", systemImage: copied ? "checkmark" : "doc.on.doc.fill")
            }
            .buttonStyle(PrimaryButtonStyle(color: Theme.accent, filled: false))
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
    }
}
