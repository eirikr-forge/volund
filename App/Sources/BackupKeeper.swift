import AppLogic
import Core
import Foundation
import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Writes the whole record into the folder the user picked, away from the screen, a moment after every change that counts.
@MainActor @Observable
final class BackupKeeper {
    private struct Kept: Codable {
        var status: BackupStatus
        /// The permission to use the folder, which outlives the app being closed.
        var bookmark: Data
        /// Something has changed since the last copy. It is remembered in case the app is closed before the copy is made.
        var isBehind = true
    }

    /// Nil when there is no folder.
    var status: BackupStatus? { kept?.status }
    /// The user has said no once, so the home screen does not ask again.
    private(set) var isDeclined: Bool

    // Beside the training data and not in it: a permission is worth nothing on another iPhone.
    private static let (key, declinedKey) = ("backup", "backup-declined")
    private var kept: Kept? { didSet { UserDefaults.standard.set(kept.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key) } }
    @ObservationIgnored private let queue = DispatchQueue(label: "dev.eirikr.volund.backup", qos: .utility)
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid

    init() {
        isDeclined = UserDefaults.standard.bool(forKey: Self.declinedKey)
        kept = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
    }

    /// - Returns: false when the folder is no good.
    func choose(_ folder: URL, for record: TrainingRecord) -> Bool {
        guard folder.startAccessingSecurityScopedResource() else { return false }
        defer { folder.stopAccessingSecurityScopedResource() }
        guard let bookmark = try? folder.bookmarkData() else { return false }
        kept = Kept(status: BackupStatus(folder: folder.lastPathComponent), bookmark: bookmark)
        write(record)
        return true
    }

    func decline() {
        isDeclined = true
        UserDefaults.standard.set(true, forKey: Self.declinedKey)
    }

    /// The copies stay where they are.
    func stop() {
        waiting?.cancel()
        kept = nil
        decline()
    }

    /// Once more, when the last try failed or never came to its end.
    func catchUp(_ record: TrainingRecord) { if kept?.isBehind == true { write(record) } }

    /// Several changes in a row are one copy.
    func write(_ record: TrainingRecord) {
        guard let bookmark = kept?.bookmark else { return }
        kept?.isBehind = true
        // The iPhone may put the app to sleep at any moment. This asks for the time it takes to finish.
        if background == .invalid { background = UIApplication.shared.beginBackgroundTask(withName: "backup") { [weak self] in self?.rest() } }
        waiting?.cancel()
        waiting = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let made = await withCheckedContinuation { done in queue.async { done.resume(returning: Self.put(record, bookmark)) } }
            // Another folder may have been picked in the meantime.
            if kept?.bookmark == bookmark {
                switch made {
                case .success(let renewed):
                    // Stopped in the meantime means that a newer change is waiting.
                    kept = kept.map { Kept(status: BackupStatus(folder: $0.status.folder, writtenAt: .now), bookmark: renewed ?? bookmark, isBehind: Task.isCancelled) }
                case .failure: kept?.status.hasFailed = true
                }
            }
            if !Task.isCancelled { rest() }
        }
    }

    private func rest() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    /// - Returns: a new permission when the old one has become stale, for example because the folder was moved.
    private nonisolated static func put(_ record: TrainingRecord, _ bookmark: Data) -> Result<Data?, any Error> {
        Result {
            var isStale = false
            let folder = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
            guard folder.startAccessingSecurityScopedResource() else { throw CocoaError(.fileWriteNoPermission) }
            defer { folder.stopAccessingSecurityScopedResource() }
            // The folder may belong to iCloud Drive, which moves files at the same time.
            var refusal: NSError?
            var problem: (any Error)?
            NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &refusal) { place in
                do { try Backup(folder: place).write(record, at: .now, timeZone: .current) } catch { problem = error }
            }
            if let failure = refusal ?? problem { throw failure }
            return isStale ? try? folder.bookmarkData() : nil
        }
    }
}

/// Asked once, when there is something to lose.
struct BackupOffer: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Image(systemName: "externaldrive.fill").foregroundStyle(ColorToken.steel.color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("Keep your training safe").role(.bodyStrong)
                    Text("If this app is ever deleted, your history goes with it. Choose a folder in iCloud Drive, and Völund keeps a copy there by itself.").role(.small, .textQuiet)
                }
            }
            .accessibilityElement(children: .combine)
            // The button at the foot of the screen stays the one next thing.
            FolderButton(title: "Choose a folder", isQuiet: true)
            QuietButton(title: "Not now") { model.backup.decline() }
        }
    }
}

/// Opens the iPhone's own folder picker.
struct FolderButton: View {
    @Environment(AppModel.self) private var model
    let title: String
    var isQuiet = false
    @State private var isPicking = false
    @State private var isRefused = false

    var body: some View {
        Group {
            if isQuiet { QuietButton(title: title) { isPicking = true } } else { MainButton(title: title) { isPicking = true } }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result, let record = model.state?.record else { return }
            if model.backup.choose(folder, for: record) { HapticPlayer.shared.play(.strike) } else { isRefused = true }
        }
        .alert("This folder does not work", isPresented: $isRefused) {
            Button("OK") {}
        } message: {
            Text("Choose a folder in iCloud Drive, or make a new one on this iPhone.")
        }
    }
}

/// The backup in the setup.
struct BackupView: View {
    @Environment(AppModel.self) private var model
    let done: () -> Void

    var body: some View {
        StepScreen(label: "Setup", title: "Backup", detail: "After every session and check-in, Völund writes all your training into a folder of yours. It stays there if this app is deleted.") {
            if let status = model.backup.status {
                NoteCard(
                    symbol: status.hasFailed ? "exclamationmark.triangle.fill" : "checkmark", tint: status.hasFailed ? .caution : .steel, title: status.folder,
                    text: status.hasFailed ? status.problem : status.writtenAt.map { "Last copy: \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "The first copy is being written.")
            } else {
                Text("iCloud Drive is the best place: the copy is safe even if the iPhone is lost.").role(.body)
            }
            FolderButton(title: model.backup.status == nil ? "Choose a folder" : "Choose another folder", isQuiet: model.backup.status != nil)
            if model.backup.status != nil { QuietButton(title: "Stop the backup") { model.backup.stop() } }
        } footer: {
            if model.backup.status == nil { QuietButton(title: "Back", action: done) } else { MainButton(title: "Done", action: done) }
        }
    }
}
