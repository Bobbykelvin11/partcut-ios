import PhotosUI
import SwiftUI

private func sectionTitle(_ t: String) -> some View {
    Text(t).font(.system(size: 13, weight: .bold)).foregroundColor(Theme.textDim)
}

private func hint(_ t: String) -> some View {
    Text(t).font(.system(size: 12)).foregroundColor(Theme.textDim).fixedSize(horizontal: false, vertical: true)
}

// MARK: - Parts

struct PartsPanel: View {
    @ObservedObject var model: EditorModel
    @State private var parts: Int

    init(model: EditorModel) {
        self.model = model
        _parts = State(initialValue: min(max(model.project.partsCount, 2), SplitEngine.maxParts))
    }

    private var partsBinding: Binding<Int> {
        Binding(get: { parts }, set: { parts = min(max($0, 2), SplitEngine.maxParts) })
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("SPLIT BY NUMBER OF PARTS")
                HStack(spacing: 14) {
                    stepButton("minus") { parts = max(2, parts - 1) }
                    TextField("2", value: partsBinding, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel2))
                    stepButton("plus") { parts = min(SplitEngine.maxParts, parts + 1) }
                }
                Slider(value: Binding(get: { Double(parts) }, set: { parts = Int($0.rounded()) }), in: 2...Double(SplitEngine.maxParts), step: 1)
                    .tint(Theme.accent)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([2, 3, 4, 5, 6, 8, 10, 20], id: \.self) { n in
                            Button("\(n)") { parts = n }.buttonStyle(ChipStyle(selected: parts == n))
                        }
                    }
                }
                hint("Each part is about \(Timecode.spoken(ms: model.duration / max(parts, 1))). Boundaries are exact to the millisecond, with no gaps or overlaps.")
                Button("Split into \(parts) parts") { model.applyParts(parts) }
                    .buttonStyle(PrimaryButtonStyle())
                hint("This replaces your current clips. You can fine-tune any clip afterwards in Manual or Clips.")
            }
        }
    }

    private func stepButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                .frame(width: 56, height: 56).background(Circle().fill(Theme.panel2))
        }
    }
}

// MARK: - Interval

struct IntervalPanel: View {
    @ObservedObject var model: EditorModel
    @State private var text: String
    @State private var inMinutes: Bool
    @State private var remainder: RemainderPolicy

    private static let presets: [(String, Double)] = [("15s", 15), ("30s", 30), ("60s", 60), ("90s", 90), ("3m", 180)]

    init(model: EditorModel) {
        self.model = model
        let s = model.project.intervalSeconds
        let minutes = s >= 60 && s.truncatingRemainder(dividingBy: 60) == 0
        let value = minutes ? s / 60 : s
        _inMinutes = State(initialValue: minutes)
        _text = State(initialValue: value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(value))
        _remainder = State(initialValue: model.project.remainder)
    }

    private var intervalMs: Int? {
        guard let v = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")), v.isFinite, v > 0 else { return nil }
        let ms = Int((v * (inMinutes ? 60_000 : 1000)).rounded())
        return ms >= 500 ? ms : nil
    }

    private var preview: [Segment] {
        guard let ms = intervalMs else { return [] }
        return SplitEngine.splitByInterval(durationMs: model.duration, intervalMs: ms, remainder: remainder)
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                sectionTitle("SPLIT BY TIME INTERVAL")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.0) { p in
                            Button(p.0) { set(seconds: p.1) }.buttonStyle(ChipStyle(selected: intervalMs == Int(p.1 * 1000)))
                        }
                    }
                }
                hint("15s Stories \u{00B7} 30s Reels / Status \u{00B7} 60s Shorts / TikTok")
                HStack(spacing: 10) {
                    TextField("30", text: $text)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.panel2))
                    Picker("Unit", selection: $inMinutes) {
                        Text("seconds").tag(false)
                        Text("minutes").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }
                sectionTitle("LAST CLIP")
                Picker("Remainder", selection: $remainder) {
                    Text("Keep short last clip").tag(RemainderPolicy.keep)
                    Text("Merge short last clip").tag(RemainderPolicy.merge)
                }
                .pickerStyle(.segmented)
                if intervalMs == nil {
                    Text("Enter at least 0.5 seconds.").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.danger)
                } else {
                    let p = preview
                    hint("\(p.count) clip\(p.count == 1 ? "" : "s")" + (p.last.map { " \u{00B7} last one is \(Timecode.spoken(ms: $0.durationMs))" } ?? ""))
                }
                Button("Create clips") { if let ms = intervalMs { model.applyInterval(ms: ms, remainder: remainder) } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(intervalMs == nil)
                    .opacity(intervalMs == nil ? 0.4 : 1)
                hint("Merge folds a leftover shorter than half the interval into the clip before it.")
            }
        }
    }

    private func set(seconds: Double) {
        if seconds >= 60 && seconds.truncatingRemainder(dividingBy: 60) == 0 { inMinutes = true; text = String(Int(seconds / 60)) }
        else { inMinutes = false; text = String(Int(seconds)) }
    }
}

// MARK: - Manual

struct ManualPanel: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        VStack(spacing: 12) {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("PLAYHEAD")
                    Text(Timecode.format(ms: model.currentMs))
                        .font(.system(size: 30, weight: .heavy, design: .monospaced)).foregroundColor(.white)
                    HStack(spacing: 8) {
                        nudge("-1s") { model.nudge(seconds: -1) }
                        nudge("\u{2039} frame") { model.stepFrames(-1) }
                        nudge("frame \u{203A}") { model.stepFrames(1) }
                        nudge("+1s") { model.nudge(seconds: 1) }
                    }
                    HStack(spacing: 10) {
                        Button { model.splitHere() } label: { Label("Split Here", systemImage: "scissors") }
                            .buttonStyle(PrimaryButtonStyle(color: Theme.orange))
                        Button { model.addSegment() } label: { Label("Add Segment", systemImage: "plus") }
                            .buttonStyle(PrimaryButtonStyle())
                    }
                    hint("Drag the orange playhead on the timeline to scrub. Tap a band to select a clip, then drag the white handles to set its start and end.")
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle(model.selected.map { "SELECTED: \($0.name.uppercased())" } ?? "NO CLIP SELECTED")
                    if let s = model.selected {
                        Text("\(Timecode.format(ms: s.startMs))  \u{2192}  \(Timecode.format(ms: s.endMs))")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundColor(.white)
                        HStack(spacing: 10) {
                            Button("Start = playhead") { model.setStartToPlayhead() }.buttonStyle(PrimaryButtonStyle(color: Theme.blue, filled: false))
                            Button("End = playhead") { model.setEndToPlayhead() }.buttonStyle(PrimaryButtonStyle(color: Theme.blue, filled: false))
                        }
                        Button { model.playSelected() } label: { Label("Play this clip", systemImage: "play.fill") }
                            .buttonStyle(PrimaryButtonStyle(color: Theme.accent, filled: false))
                    } else {
                        hint("Tap a clip above or on the timeline.")
                    }
                }
            }
        }
    }

    private func nudge(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 40).background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel2))
        }
    }
}

// MARK: - Clips

struct ClipsPanel: View {
    @ObservedObject var model: EditorModel
    var onEdit: (UUID) -> Void

    private var totalBytes: Int64 {
        SizeEstimator.totalBytes(project: model.project, segments: model.project.enabledSegments, exactCuts: model.exactCuts)
    }

    var body: some View {
        VStack(spacing: 10) {
            Button {
                model.tab = .viral
                model.analyzeViral()
            } label: {
                Label(model.viralBusy ? "Analyzing\u{2026}" : (model.project.viral == nil ? "Analyze Viral Picks" : "Re-analyze Viral Picks"), systemImage: "flame.fill")
            }
            .buttonStyle(PrimaryButtonStyle(color: ViralTier.blowUp.color))
            .disabled(model.viralBusy)
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(model.project.enabledSegments.count) of \(model.project.segments.count) clips on")
                                .font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            Text("\u{2248} \(ByteFormat.string(totalBytes)) \u{00B7} \(Timecode.spoken(ms: SplitEngine.totalDurationMs(model.project.segments, onlyEnabled: true)))")
                                .font(.system(size: 12, weight: .medium)).foregroundColor(Theme.textDim)
                        }
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Button { model.setMuteAll(true) } label: { Label("Mute all", systemImage: "speaker.slash.fill") }
                            .buttonStyle(PrimaryButtonStyle(color: Theme.orange, filled: false))
                        Button { model.setMuteAll(false) } label: { Label("Unmute all", systemImage: "speaker.wave.2.fill") }
                            .buttonStyle(PrimaryButtonStyle(color: Theme.accent, filled: false))
                    }
                }
            }
            ForEach(Array(model.project.segments.enumerated()), id: \.element.id) { pair in
                ClipCard(model: model, index: pair.offset, segment: pair.element, onEdit: onEdit)
            }
            if model.project.segments.isEmpty {
                Card { hint("No clips. Use Parts, Interval or Manual to create some.") }
            }
        }
    }
}

struct ClipCard: View {
    @ObservedObject var model: EditorModel
    let index: Int
    let segment: Segment
    var onEdit: (UUID) -> Void
    @State private var confirmDelete = false

    var body: some View {
        let color = Theme.color(index)
        let selected = segment.id == model.selectedID
        let size = model.estimate(segment)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Button { model.update(segment.id) { $0.isEnabled.toggle() } } label: {
                    Image(systemName: segment.isEnabled ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 26)).foregroundColor(segment.isEnabled ? color : Theme.textDim)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(segment.name).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1)
                    Text("\(Timecode.format(ms: segment.startMs)) \u{2192} \(Timecode.format(ms: segment.endMs))")
                        .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundColor(Theme.textDim)
                    HStack(spacing: 8) {
                        Text(Timecode.spoken(ms: segment.durationMs)).font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                        Text(size.label).font(.system(size: 12, weight: .bold)).foregroundColor(Theme.accent)
                        if let c = segment.crop, !c.isOriginal { badge(c.kind.title) }
                        if let r = model.viralReport(segment) { ViralBadge(report: r) }
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                iconButton(segment.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", tint: segment.isMuted ? Theme.orange : Theme.accent) {
                    model.update(segment.id) { $0.isMuted.toggle() }
                }
                iconButton("pencil", tint: Theme.blue) { onEdit(segment.id) }
                iconButton("arrow.up", tint: .white) { model.move(segment.id, by: -1) }
                iconButton("arrow.down", tint: .white) { model.move(segment.id, by: 1) }
                iconButton("trash", tint: Theme.danger) { confirmDelete = true }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(selected ? color.opacity(0.14) : Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(selected ? color : Color.clear, lineWidth: 2))
        .opacity(segment.isEnabled ? 1 : 0.55)
        .contentShape(Rectangle())
        .onTapGesture { model.select(segment.id) }
        .confirmationDialog("Delete \(segment.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete clip", role: .destructive) { model.delete(segment.id) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func badge(_ t: String) -> some View {
        Text(t).font(.system(size: 10, weight: .heavy)).foregroundColor(.black)
            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Theme.blue))
    }

    private func iconButton(_ icon: String, tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundColor(tint)
                .frame(maxWidth: .infinity, minHeight: 40).background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel2))
        }
    }
}

// MARK: - Style (crop + watermark)

struct StylePanel: View {
    @ObservedObject var model: EditorModel
    @State private var logoItem: PhotosPickerItem?

    private func wm<T>(_ kp: WritableKeyPath<Watermark, T>) -> Binding<T> {
        Binding(get: { model.project.watermark[keyPath: kp] }, set: { model.project.watermark[keyPath: kp] = $0 })
    }
    private func crop<T>(_ kp: WritableKeyPath<Crop, T>) -> Binding<T> {
        Binding(get: { model.project.defaultCrop[keyPath: kp] }, set: { model.project.defaultCrop[keyPath: kp] = $0 })
    }
    private func custom(_ kp: WritableKeyPath<NormalizedRect, Double>) -> Binding<Double> {
        Binding(get: { model.project.defaultCrop.custom[keyPath: kp] }, set: { model.project.defaultCrop.custom[keyPath: kp] = $0 })
    }

    var body: some View {
        VStack(spacing: 12) {
            cropCard
            watermarkCard
        }
        .onChange(of: logoItem) { item in
            guard let item = item else { return }
            logoItem = nil
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self) {
                    if model.setWatermarkImage(data) { model.project.watermark.isEnabled = true }
                } else {
                    model.app?.show(.error, "Couldn't load that image.")
                }
            }
        }
    }

    private var cropCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("CROP / FRAMING (ALL CLIPS)")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(CropKind.allCases, id: \.self) { k in
                        Button { model.project.defaultCrop.kind = k } label: {
                            VStack(spacing: 2) {
                                Text(k.title).font(.system(size: 15, weight: .bold))
                                Text(k.subtitle).font(.system(size: 9, weight: .medium)).lineLimit(1)
                            }
                            .foregroundColor(model.project.defaultCrop.kind == k ? .black : .white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(RoundedRectangle(cornerRadius: 12).fill(model.project.defaultCrop.kind == k ? Theme.accent : Theme.panel2))
                        }
                    }
                }
                let kind = model.project.defaultCrop.kind
                if kind == .custom {
                    labeled("Left", custom(\.x), 0...0.95)
                    labeled("Top", custom(\.y), 0...0.95)
                    labeled("Width", custom(\.width), 0.05...1)
                    labeled("Height", custom(\.height), 0.05...1)
                } else if kind != .original {
                    labeled("Left \u{2194} Right", crop(\.focusX), 0...1)
                    labeled("Top \u{2195} Bottom", crop(\.focusY), 0...1)
                }
                hint(kind == .original
                     ? "Original keeps the full frame. Clips with no crop and no watermark are cut with zero re-encoding (4K / HDR safe)."
                     : "The dimmed area on the preview is cut away. Cropped clips are re-encoded at the highest quality, which takes longer than a plain cut. You can also override the crop for one clip in its editor.")
            }
        }
    }

    private var watermarkCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    sectionTitle("MY WATERMARK")
                    Spacer()
                    Toggle("", isOn: wm(\.isEnabled)).labelsHidden().tint(Theme.accent)
                }
                if model.project.watermark.isEnabled {
                    TextField("Your name or handle, e.g. @bobby", text: wm(\.text))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
                    labeled("Size", wm(\.fontSize), 20...160)
                    labeled("Opacity", wm(\.opacity), 0.1...1)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(WatermarkPosition.allCases, id: \.self) { p in
                                Button(p.title) { model.project.watermark.position = p }
                                    .buttonStyle(ChipStyle(selected: model.project.watermark.position == p))
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        PhotosPicker(selection: $logoItem, matching: .images, photoLibrary: .shared()) {
                            Label(model.project.watermark.imageFileName == nil ? "Use a logo image" : "Change logo", systemImage: "photo")
                                .font(.system(size: 14, weight: .bold)).foregroundColor(Theme.blue)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.blue.opacity(0.16)))
                        }
                        if model.project.watermark.imageFileName != nil {
                            Button("Remove logo") { model.clearWatermarkImage() }
                                .buttonStyle(PrimaryButtonStyle(color: Theme.danger, filled: false))
                        }
                    }
                    if model.project.watermark.imageFileName != nil {
                        labeled("Logo size", wm(\.imageScale), 0.05...0.8)
                    }
                    if !model.project.watermark.isActive {
                        Text("Type some text or choose a logo, or nothing will be added.")
                            .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.orange)
                    }
                }
                hint("Off by default: PartCut never adds a watermark of its own. When on, clips are re-encoded at the highest quality with your watermark burned in.")
            }
        }
    }

    private func labeled(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.textDim)
            Slider(value: value, in: range).tint(Theme.accent)
        }
    }
}
