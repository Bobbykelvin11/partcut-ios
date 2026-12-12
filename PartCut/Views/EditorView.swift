import AVFoundation
import SwiftUI

enum EditorSheet: Identifiable, Equatable {
    case export
    case clip(UUID)
    var id: String {
        switch self {
        case .export: return "export"
        case .clip(let id): return "clip-" + id.uuidString
        }
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }
    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        if uiView.playerLayer.player !== player { uiView.playerLayer.player = player }
    }
}

struct EditorView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var model: EditorModel
    @State private var sheet: EditorSheet?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            player
            transport
            TimelineStrip(model: model)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 6)
            chips
            tabBar
            ScrollView {
                panel.padding(.horizontal, 14).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .sheet(item: $sheet) { s in
            switch s {
            case .export:
                ExportSheet(model: model, exporter: model.exporter)
            case .clip(let id):
                SegmentEditorSheet(model: model, segmentID: id)
            }
        }
    }

    // MARK: top
    private var topBar: some View {
        HStack(spacing: 10) {
            Button { app.closeEditor() } label: {
                HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("Projects") }
                    .font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
            }
            Spacer()
            VStack(spacing: 1) {
                Text(model.project.name).font(.system(size: 15, weight: .bold)).foregroundColor(.white).lineLimit(1)
                Text("\(model.project.width)\u{00D7}\(model.project.height) \u{00B7} \(Timecode.short(ms: model.duration))\(model.project.isHDR ? " \u{00B7} HDR" : "")")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(Theme.textDim)
            }
            Spacer()
            Button { sheet = .export } label: {
                Text("Export").font(.system(size: 15, weight: .bold)).foregroundColor(.black)
                    .padding(.horizontal, 16).frame(height: 36)
                    .background(Capsule().fill(Theme.accent))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
    }

    // MARK: player
    private var player: some View {
        GeometryReader { geo in
            let aspect = CGFloat(max(model.project.width, 1)) / CGFloat(max(model.project.height, 1))
            let fitted = fit(aspect: aspect, in: geo.size)
            ZStack {
                PlayerLayerView(player: model.player)
                CropOverlay(project: model.project, crop: model.effectiveCrop(model.selected))
                    .allowsHitTesting(false)
            }
            .frame(width: fitted.width, height: fitted.height)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .frame(height: min(UIScreen.main.bounds.height * 0.32, 300))
        .padding(.horizontal, 14)
        .onTapGesture { model.togglePlay() }
    }

    private func fit(aspect: CGFloat, in size: CGSize) -> CGSize {
        var w = size.width, h = w / aspect
        if h > size.height { h = size.height; w = h * aspect }
        return CGSize(width: max(w, 1), height: max(h, 1))
    }

    // MARK: transport
    private var transport: some View {
        HStack(spacing: 10) {
            Button { model.togglePlay() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .bold)).foregroundColor(.black)
                    .frame(width: 44, height: 40).background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
            }
            Button { model.playSelected() } label: {
                Text("Play clip").font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 12).frame(height: 40).background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(Timecode.format(ms: model.currentMs)).font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundColor(.white)
                Text("of " + Timecode.format(ms: model.duration)).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundColor(Theme.textDim)
            }
            Spacer(minLength: 0)
            Button { model.splitHere() } label: {
                HStack(spacing: 5) { Image(systemName: "scissors"); Text("Split") }
                    .font(.system(size: 14, weight: .bold)).foregroundColor(.black)
                    .padding(.horizontal, 14).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.orange))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
    }

    // MARK: chips
    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(model.project.segments.enumerated()), id: \.element.id) { pair in
                        ClipChip(index: pair.offset, segment: pair.element, size: model.estimate(pair.element), selected: pair.element.id == model.selectedID,
                                 viral: model.viralReport(pair.element))
                            .id(pair.element.id)
                            .onTapGesture { model.select(pair.element.id) }
                    }
                }
                .padding(.horizontal, 14)
            }
            .onChange(of: model.selectedID) { id in
                if let id = id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
        }
        .frame(height: 64)
    }

    // MARK: tabs
    private var tabBar: some View {
        HStack(spacing: 3) {
            ForEach(EditorTab.allCases) { t in
                Button { model.tab = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 17, weight: .semibold))
                        Text(t.title).font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundColor(model.tab == t ? Color.black : Color.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 12).fill(model.tab == t ? Theme.accent : Theme.panel))
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var panel: some View {
        switch model.tab {
        case .parts: PartsPanel(model: model)
        case .interval: IntervalPanel(model: model)
        case .manual: ManualPanel(model: model)
        case .clips: ClipsPanel(model: model, onEdit: { sheet = .clip($0) })
        case .viral: ViralPanel(model: model, onExportPicks: { sheet = .export })
        case .style: StylePanel(model: model)
        }
    }
}

struct ClipChip: View {
    let index: Int
    let segment: Segment
    let size: SizeEstimate
    let selected: Bool
    var viral: ViralReport? = nil

    var body: some View {
        let color = Theme.color(index)
        HStack(spacing: 8) {
            Text("\(index + 1)").font(.system(size: 12, weight: .heavy)).foregroundColor(.black)
                .frame(width: 22, height: 22).background(Circle().fill(color))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(Timecode.short(ms: segment.durationMs)).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                    if segment.isMuted { Image(systemName: "speaker.slash.fill").font(.system(size: 10)).foregroundColor(Theme.orange) }
                    if let r = viral { ViralBadge(report: r) }
                }
                Text(size.label).font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.textDim)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 12).fill(selected ? color.opacity(0.28) : Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? color : Color.clear, lineWidth: 2))
        .opacity(segment.isEnabled ? 1 : 0.4)
    }
}

/// Dims everything outside the crop window so you can see the framing on the preview.
struct CropOverlay: View {
    let project: Project
    let crop: Crop

    var body: some View {
        GeometryReader { geo in
            if !crop.isOriginal && project.width > 0 && project.height > 0 {
                let r = CropMath.pixelRect(sourceWidth: project.width, sourceHeight: project.height, crop: crop)
                let sx = geo.size.width / CGFloat(project.width), sy = geo.size.height / CGFloat(project.height)
                let rect = CGRect(x: CGFloat(r.x) * sx, y: CGFloat(r.y) * sy, width: CGFloat(r.width) * sx, height: CGFloat(r.height) * sy)
                ZStack {
                    Path { p in
                        p.addRect(CGRect(origin: .zero, size: geo.size))
                        p.addRect(rect)
                    }
                    .fill(Color.black.opacity(0.6), style: FillStyle(eoFill: true))
                    Rectangle().stroke(Theme.accent, lineWidth: 2).frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }
}
