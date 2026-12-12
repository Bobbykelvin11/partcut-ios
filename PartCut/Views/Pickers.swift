import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Files / iCloud picker. `asCopy: true` makes iOS copy (and download from iCloud) the file for us, so nothing is ever grayed out.
struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types: [UTType] = [.movie, .video, .mpeg4Movie, .quickTimeMovie, .item]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) { self.onPick = onPick; self.onCancel = onCancel }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let u = urls.first { onPick(u) } else { onCancel() }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onCancel() }
    }
}

/// Presents UIKit controllers from the top-most view controller, so they work even above a SwiftUI sheet.
enum Presenter {
    static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? scenes.flatMap { $0.windows }.first
        var vc = window?.rootViewController
        while let next = vc?.presentedViewController, !next.isBeingDismissed { vc = next }
        return vc
    }

    @discardableResult
    static func present(_ vc: UIViewController) -> Bool {
        guard let host = top() else { return false }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = host.view
            pop.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        host.present(vc, animated: true)
        return true
    }

    @discardableResult
    static func share(_ urls: [URL]) -> Bool {
        present(UIActivityViewController(activityItems: urls, applicationActivities: nil))
    }

    /// "Save to Files": pick a folder (iCloud Drive, On My iPhone, ...) and copy the clips there.
    @discardableResult
    static func saveToFiles(_ urls: [URL]) -> Bool {
        present(UIDocumentPickerViewController(forExporting: urls, asCopy: true))
    }
}
