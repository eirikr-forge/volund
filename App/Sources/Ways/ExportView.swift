import AppLogic
import Core
import SwiftUI
import UIKit

/// The whole training as files, wherever the user wants them.
struct ExportRow: View {
    @Environment(AppModel.self) private var model
    @State private var files: ExportFolder?
    @State private var hasFailed = false
    @State private var saved: String?

    var body: some View {
        ForgedRow(symbol: "square.and.arrow.up", title: "Export to Files", detail: "Tables for any spreadsheet, and a copy that Völund can bring back") { export() }
            .sheet(item: $files) { folder in
                FilePicker(files: folder.files) { place in
                    files = nil
                    if place { saved = "Saved. The tables open in any spreadsheet. “Bring back a copy” in the setup reads the file that ends in “.json”." }
                }
                .ignoresSafeArea()
            }
            .alert("The files could not be made", isPresented: $hasFailed) {
                Button("OK") {}
            } message: {
                Text("This iPhone may be full. Free some space and try again. Nothing was changed.")
            }
        if let saved { NoteCard(symbol: "checkmark.circle.fill", tint: .actionText, title: "Exported", text: saved) }
    }

    private func export() {
        guard let folder = model.exportFolder() else { return hasFailed = true }
        #if DEBUG
            // The tests name a folder instead: the picker belongs to the iPhone and not to the app.
            let words = ProcessInfo.processInfo.arguments
            if let at = words.firstIndex(of: "-export"), words.indices.contains(at + 1) {
                let place = URL(fileURLWithPath: words[at + 1], isDirectory: true)
                try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                for file in folder.files {
                    let copy = place.appending(path: file.lastPathComponent)
                    try? FileManager.default.removeItem(at: copy)
                    try? FileManager.default.copyItem(at: file, to: copy)
                }
                return saved = "Saved."
            }
        #endif
        files = folder
    }
}

/// The files as they lie ready to be copied.
struct ExportFolder: Identifiable {
    let files: [URL]
    var id: [URL] { files }

    /// Nil when they could not be written.
    init?(_ made: [ExportFiles.File]) {
        let place = FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
        do {
            try? FileManager.default.removeItem(at: place)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            files = try made.map { file in
                let url = place.appending(path: file.name)
                try file.data.write(to: url, options: .atomic)
                return url
            }
        } catch {
            return nil
        }
    }
}

/// The iPhone's own page for choosing where files go.
private struct FilePicker: UIViewControllerRepresentable {
    let files: [URL]
    /// True when they were saved, false when it was cancelled.
    let done: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: files, asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let done: (Bool) -> Void
        init(_ done: @escaping (Bool) -> Void) { self.done = done }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(true) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done(false) }
    }
}
