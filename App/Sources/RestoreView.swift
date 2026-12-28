import AppLogic
import Core
import SwiftUI

/// Bringing training back from the folder with the copies: choose the folder, choose a copy, done. After a new installation the app has
/// no permission for the folder any more, so it asks for it again.
struct RestoreView: View {
    @Environment(AppModel.self) private var model
    @State private var folder: BackupKeeper.Folder?
    /// Nil while they are being read.
    @State private var copies: [BackupCopy]?
    @State private var chosen: BackupCopy.ID?
    @State private var hasFailed = false

    var body: some View {
        StepScreen(label: "Backup", title: "Bring back your training", detail: detail) {
            if hasFailed { NoteCard(symbol: "exclamationmark.triangle.fill", title: "Not saved", text: "This iPhone may be full. Free some space and try again. Nothing was changed.") }
            if let copies {
                ChoiceList {
                    ForEach(copies) { copy in
                        if copy.file == nil {
                            LockedTest(title: copy.title(today: today), reason: copy.detail)
                        } else {
                            ForgedRow(
                                title: copy.title(today: today), detail: [copy.detail, copy.gain(over: model.state?.record)].compactMap { $0 }.joined(separator: ". "),
                                isOn: chosen == copy.id) { chosen = copy.id }
                        }
                    }
                }
                if copies.isEmpty {
                    NoteCard(symbol: "folder.fill", tint: .steel, title: "No copies here", text: "Völund’s copies have names like “Volund 2026-12-23.json”. Choose the folder that holds them.")
                }
            } else if folder != nil {
                Text("Looking for your copies…").role(.body, .textQuiet)
            }
        } footer: {
            if copies?.contains(where: { $0.file != nil }) == true {
                MainButton(title: "Bring it back", action: restore).disabled(chosen == nil)
                FolderButton(title: "Choose another folder", isQuiet: true, picked: look)
            } else {
                FolderButton(title: folder == nil ? "Choose the folder" : "Choose another folder", picked: look)
            }
            QuietButton(title: "Back") { model.show(model.state == nil ? .onboarding : .setup) }
        }
        // The folder in use needs no question.
        .onAppear { if folder == nil, let known = model.backup.folder { look(in: known) } }
    }

    private var today: LocalDay { LocalDay(.now, in: .current) }

    private var detail: String {
        if copies?.contains(where: { $0.file != nil }) == true {
            return model.state == nil ? "The newest copy is chosen. Your sessions, tests and settings come back." : "What is on this iPhone stays. A copy only adds what is missing."
        }
        return "Choose the folder you picked for your copies, for example in iCloud Drive."
    }

    private func look(in folder: BackupKeeper.Folder) {
        self.folder = folder
        (copies, chosen) = (nil, nil)
        Task {
            let found = await model.backup.copies(in: folder)
            // Another folder may have been picked in the meantime.
            guard self.folder == folder else { return }
            copies = found
            chosen = found.first { $0.file != nil }?.id
        }
    }

    private func restore() {
        guard let folder, let file = copies?.first(where: { $0.id == chosen })?.file else { return }
        hasFailed = !model.restore(file, from: folder)
    }
}
