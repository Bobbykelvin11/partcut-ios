import SwiftUI

/// Type exact start / end timecodes (HH:MM:SS.mmm), rename, mute, and override the framing for a single clip.
struct SegmentEditorSheet: View {
    @ObservedObject var model: EditorModel
    let segmentID: UUID
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var startText = ""
    @State private var endText = ""
    @State private var muted = false
    @State private var enabled = true
    @State private var overrideCrop = false
    @State private var cropKind: CropKind = .portrait9x16
    @State private var focusX = 0.5
    @State private var focusY = 0.5
    @State private var loaded = false

    private var validation: TimecodeValidation {
        TimecodeEditing.validate(startText: startText, endText: endText, videoDurationMs: model.duration)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            label("NAME")
                            TextField("Clip name", text: $name)
                                .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            label("EXACT TIMES  (HH:MM:SS.mmm)")
                            timeField("Start", $startText, useHere: { startText = Timecode.format(ms: model.currentMs) })
                            timeField("End", $endText, useHere: { endText = Timecode.format(ms: model.currentMs) })
                            if let err = validation.error {
                                Text(err).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.danger)
                            } else if let d = validation.durationMs {
                                Text("Length \(Timecode.format(ms: d)) (\(Timecode.spoken(ms: d)))")
                                    .font(.system(size: 13, weight: .bold)).foregroundColor(Theme.accent)
                            }
                            Text("The playhead is at \(Timecode.format(ms: model.currentMs)). Use the playhead buttons to copy it into a field.")
                                .font(.system(size: 11)).foregroundColor(Theme.textDim)
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle("Include when exporting", isOn: $enabled).tint(Theme.accent)
                            Toggle("Mute this clip (no sound)", isOn: $muted).tint(Theme.orange)
                        }
                    }
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Own framing for this clip", isOn: $overrideCrop).tint(Theme.accent)
                            if overrideCrop {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 8)], spacing: 8) {
                                    ForEach(CropKind.allCases.filter { $0 != .custom }, id: \.self) { k in
                                        Button(k.title) { cropKind = k }.buttonStyle(ChipStyle(selected: cropKind == k))
                                    }
                                }
                                if cropKind != .original {
                                    Slider(value: $focusX, in: 0...1).tint(Theme.accent)
                                    Slider(value: $focusY, in: 0...1).tint(Theme.accent)
                                }
                            } else {
                                Text("Following the project framing: \(model.project.defaultCrop.kind.title).")
                                    .font(.system(size: 12)).foregroundColor(Theme.textDim)
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(Theme.bg)
            .navigationTitle("Edit clip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!validation.isValid) }
            }
            .onAppear(perform: load)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private func label(_ t: String) -> some View {
        Text(t).font(.system(size: 12, weight: .bold)).foregroundColor(Theme.textDim)
    }

    private func timeField(_ title: String, _ text: Binding<String>, useHere: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 14, weight: .bold)).foregroundColor(.white).frame(width: 46, alignment: .leading)
            TextField("00:00:00.000", text: text)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .font(.system(size: 17, weight: .semibold, design: .monospaced))
                .padding(10).background(RoundedRectangle(cornerRadius: 12).fill(Theme.panel2))
            Button(action: useHere) {
                Text("Playhead").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.blue)
                    .padding(.horizontal, 10).frame(height: 40).background(RoundedRectangle(cornerRadius: 10).fill(Theme.blue.opacity(0.16)))
            }
        }
    }

    private func load() {
        guard !loaded, let s = model.project.segments.first(where: { $0.id == segmentID }) else { return }
        loaded = true
        name = s.name
        startText = Timecode.format(ms: s.startMs)
        endText = Timecode.format(ms: s.endMs)
        muted = s.isMuted
        enabled = s.isEnabled
        if let c = s.crop { overrideCrop = true; cropKind = c.kind; focusX = c.focusX; focusY = c.focusY }
    }

    private func save() {
        guard let st = validation.startMs, let en = validation.endMs else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        model.update(segmentID) { s in
            if !clean.isEmpty { s.name = clean }
            s.isMuted = muted
            s.isEnabled = enabled
            s.crop = overrideCrop ? Crop(kind: cropKind, focusX: focusX, focusY: focusY) : nil
        }
        model.setTimes(segmentID, startMs: st, endMs: en)
        model.select(segmentID)
        model.seek(toMs: st)
        dismiss()
    }
}
