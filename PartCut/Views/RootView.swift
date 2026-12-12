import PhotosUI
import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if let editor = app.editor {
                EditorView(model: editor)
            } else {
                HomeView()
            }
            BannerOverlay()
            if app.isImporting {
                ZStack {
                    Color.black.opacity(0.6).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().progressViewStyle(.circular).scaleEffect(1.4).tint(Theme.accent)
                        Text(app.importStatus).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                        Text("Big 4K videos can take a moment.").font(.system(size: 12)).foregroundColor(Theme.textDim)
                    }
                    .padding(26)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Theme.panel))
                }
            }
        }
    }
}

enum HomeSheet: String, Identifiable {
    case gallery, files, settings
    var id: String { rawValue }
}

struct HomeView: View {
    @EnvironmentObject var app: AppModel
    @State private var sheet: HomeSheet?

    var body: some View {
        List {
            Section {
                header
                pickButtons
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))

            Section {
                if app.projects.isEmpty {
                    emptyState
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    ForEach(app.projects) { p in
                        Button { app.openProject(p) } label: { ProjectRow(project: p, bytes: app.sizes[p.id] ?? 0, thumbURL: app.store.thumbnailURL(for: p)) }
                            .buttonStyle(.plain)
                            .listRowBackground(Theme.panel)
                    }
                    .onDelete { offsets in
                        let items = offsets.map { app.projects[$0] }
                        for p in items { app.delete(p) }
                    }
                }
            } header: {
                HStack {
                    Text("Projects").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.textDim)
                    Spacer()
                    if !app.projects.isEmpty {
                        Text("\(app.projects.count) saved \u{00B7} \(ByteFormat.string(app.totalBytes))")
                            .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.textDim)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .sheet(item: $sheet) { s in
            switch s {
            case .gallery:
                GalleryPicker(onPick: { results in
                    sheet = nil
                    guard !results.isEmpty else { return }
                    Task { @MainActor in await app.importFromGallery(results) }
                })
                .ignoresSafeArea()
            case .files:
                DocumentPicker(onPick: { url in
                    sheet = nil
                    Task { @MainActor in await app.importFile(url) }
                }, onCancel: { sheet = nil })
                .ignoresSafeArea()
            case .settings:
                SettingsView()
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PartCut").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundColor(.white)
                Text("Split any video into clean parts. Free, unlimited, on your phone.")
                    .font(.system(size: 13, weight: .medium)).foregroundColor(Theme.textDim)
            }
            Spacer()
            Menu {
                Button { sheet = .gallery } label: { Label("Pick from Gallery", systemImage: "photo.on.rectangle.angled") }
                Button { sheet = .files } label: { Label("Pick from Files", systemImage: "folder.fill") }
            } label: {
                Image(systemName: "plus").font(.system(size: 20, weight: .bold))
                    .foregroundColor(.black).frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.accent))
            }
            .buttonStyle(.borderless)
            Button { sheet = .settings } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 20, weight: .semibold))
                    .foregroundColor(.white).frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.panel2))
            }
            .buttonStyle(.borderless)
        }
    }

    // Two separate, side-by-side buttons. Each has its own .borderless style: inside a List row, buttons with the
    // default style all fire together on any tap, which is why 1.0 could open Files when you tapped Photos.
    private var pickButtons: some View {
        HStack(spacing: 12) {
            Button { sheet = .gallery } label: {
                pickTile(icon: "photo.on.rectangle.angled", title: "Pick from Gallery", subtitle: "Camera roll, screen recordings, iCloud Photos", color: Theme.accent)
            }
            .buttonStyle(.borderless)
            Button { sheet = .files } label: {
                pickTile(icon: "folder.fill", title: "Pick from Files", subtitle: "iCloud Drive, On My iPhone, downloads", color: Theme.blue)
            }
            .buttonStyle(.borderless)
        }
        .disabled(app.isImporting)
    }

    private func pickTile(icon: String, title: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon).font(.system(size: 26, weight: .bold)).foregroundColor(.black)
                .frame(width: 54, height: 54).background(RoundedRectangle(cornerRadius: 14).fill(color))
            Text(title).font(.system(size: 17, weight: .heavy)).foregroundColor(.white)
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(subtitle).font(.system(size: 11, weight: .medium)).foregroundColor(Theme.textDim)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(color.opacity(0.6), lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 18))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "film.stack").font(.system(size: 40)).foregroundColor(Theme.textDim)
            Text("No projects yet").font(.system(size: 17, weight: .bold)).foregroundColor(.white)
            Text("Tap Pick from Gallery or Pick from Files above. Your splits are saved automatically, so you can close the app and come back any time.")
                .font(.system(size: 13)).multilineTextAlignment(.center).foregroundColor(Theme.textDim)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

struct ProjectRow: View {
    let project: Project
    let bytes: Int64
    let thumbURL: URL?

    var body: some View {
        HStack(spacing: 12) {
            thumb
            VStack(alignment: .leading, spacing: 4) {
                Text(project.name).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1)
                Text("\(Timecode.short(ms: project.durationMs)) \u{00B7} \(project.width)\u{00D7}\(project.height) \u{00B7} \(project.segments.count) clip\(project.segments.count == 1 ? "" : "s")")
                    .font(.system(size: 12, weight: .medium)).foregroundColor(Theme.textDim)
                HStack(spacing: 6) {
                    Text(ByteFormat.string(bytes)).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.accent)
                    if project.isHDR { tag("HDR") }
                    if project.width >= 3000 || project.height >= 3000 { tag("4K") }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.textDim)
        }
        .padding(.vertical, 4)
    }

    private func tag(_ t: String) -> some View {
        Text(t).font(.system(size: 10, weight: .heavy)).foregroundColor(.black)
            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Theme.orange))
    }

    @ViewBuilder private var thumb: some View {
        if let image = loadThumb() {
            Image(uiImage: image).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            RoundedRectangle(cornerRadius: 12).fill(Theme.panel2).frame(width: 72, height: 72)
                .overlay(Image(systemName: "film").foregroundColor(Theme.textDim))
        }
    }

    private func loadThumb() -> UIImage? {
        guard let url = thumbURL else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

struct SettingsView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exactCuts") private var exactCuts = false
    @AppStorage("viralUseSpeech") private var useSpeech = true
    @AppStorage("viralUseAI") private var useAI = true
    @AppStorage("viralSpeechLang") private var speechLang = SpeechLang.enUS.rawValue
    @State private var groqKey = ""
    @State private var hasGroq = Keychain.loadGroq() != nil

    var body: some View {
        NavigationStack {
            List {
                Section("Viral AI Analyzer") {
                    Toggle("Listen to speech (spoken hooks)", isOn: $useSpeech).tint(Theme.accent)
                    Picker("Speech accent", selection: $speechLang) {
                        ForEach(SpeechLang.allCases) { l in Text(l.label).tag(l.rawValue) }
                    }
                    Toggle("AI reasoning (Apple Intelligence / Groq)", isOn: $useAI).tint(Theme.accent)
                    HStack { Text("Apple Intelligence"); Spacer(); Text(ViralReasoners.appleStatus).font(.system(size: 12)).foregroundColor(Theme.textDim).multilineTextAlignment(.trailing) }
                    if hasGroq {
                        HStack {
                            Label("Groq key saved in Keychain", systemImage: "key.fill").foregroundColor(Theme.accent)
                            Spacer()
                            Button("Remove", role: .destructive) { Keychain.deleteGroq(); hasGroq = false }
                        }
                    } else {
                        SecureField("Optional free Groq key (gsk_...)", text: $groqKey)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Save Groq key") {
                            if GroqViralReasoner.isPlausibleKey(groqKey), Keychain.saveGroq(groqKey) {
                                hasGroq = true; groqKey = ""
                                app.show(.success, "Groq key saved on this iPhone only.")
                            } else {
                                app.show(.error, "That doesn't look like a Groq key. It starts with gsk_.")
                            }
                        }
                        .disabled(groqKey.isEmpty)
                    }
                    Text("The Smart Viral Scorer always works free and offline. Apple Intelligence (iOS 26+) or your own free Groq key (console.groq.com) only add extra reasoning and captions. Speech uses on-device recognition when your iPhone supports it.")
                        .font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
                Section("Storage") {
                    row("Saved projects", ByteFormat.string(app.totalBytes))
                    row("Temporary cache", ByteFormat.string(app.cacheBytes))
                    Button("Clear Unused Cache") { app.clearCache() }
                        .foregroundColor(Theme.accent)
                    Text("The cache holds old exports and import leftovers. Saved projects are never touched.")
                        .font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
                Section("Export") {
                    Toggle("Frame-exact cuts (re-encode)", isOn: $exactCuts).tint(Theme.accent)
                    Text("Off (default): clips without crop or watermark are cut with zero re-encoding, so 4K/HDR/60 fps stays untouched and exports take seconds. A clip may then start at the nearest keyframe. Turn this on to re-encode every clip so each one starts on the exact frame.")
                        .font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
                Section("About") {
                    row("Version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("PartCut is free with no limits and no watermark unless you add your own. Everything happens on your phone.")
                        .font(.system(size: 12)).foregroundColor(Theme.textDim)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { app.refreshSizes() }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).foregroundColor(Theme.textDim) }
    }
}
