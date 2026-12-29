import AppLogic
import Core
import SwiftUI

/// Behind the scenes: how smoothly the app draws, when the signature ends, and what is on disk.
struct WorkshopView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var frames = FrameWatch()
    @State private var voice = ""
    @State private var diary = FigureDiary()

    var body: some View {
        StepScreen(label: "Technical details", title: "How Völund runs", detail: "Scroll up and down for a while, then read the first card.") {
            Card {
                Text("Frames").role(.heading).accessibilityAddTraits(.isHeader)
                fact("Screen", "\(frames.rate) a second")
                fact("Shown", "\(frames.monitor.framesShown)")
                fact("Dropped", "\(frames.monitor.framesDropped)")
                fact("Longest", "\(Int((frames.monitor.longestFrame * 1_000).rounded())) ms")
            }
            if !model.frameLog.entries.isEmpty {
                Card {
                    Text("Last sessions").role(.heading).accessibilityAddTraits(.isHeader)
                    ForEach(model.frameLog.entries.prefix(5)) { entry in
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)), \(Int((entry.seconds / 60).rounded())) min").role(.bodyStrong)
                            Text(dropped("Screen", entry.screen)).role(.small, .textQuiet)
                            Text(dropped("Figure", entry.figure)).role(.small, .textQuiet)
                            if let repairs = entry.repairs { Text("Put right: \(repairs)").role(.small, .caution) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            let stalls = StallWatch.shared.log.lines
            if !stalls.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Slow moments").role(.heading).accessibilityAddTraits(.isHeader)
                        Text("When Völund could not answer a finger at once, and on which page.").role(.small, .textQuiet)
                    }
                    ForEach(stalls.prefix(8)) { line in
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            Text(line.place).role(.bodyStrong)
                            Text(line.words).role(.small, .textQuiet)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .accessibilityIdentifier("stalls")
            }
            if !diary.notes.isEmpty {
                Card {
                    Text("The figure").role(.heading).accessibilityAddTraits(.isHeader)
                    ForEach(diary.notes.prefix(6)) { note in
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            Text("\(note.date.formatted(date: .abbreviated, time: .standard)): \(note.why)").role(.bodyStrong)
                            Text(note.words).role(.small, .textQuiet)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            Card {
                Text("Signature").role(.heading).accessibilityAddTraits(.isHeader)
                Text(signature).role(.body, .textQuiet)
            }
            Card {
                Text("Saved on this iPhone").role(.heading).accessibilityAddTraits(.isHeader)
                fact("Sessions", "\(model.state?.record.sessions.count ?? 0)")
                fact("Tests", "\(model.state?.record.tests.count ?? 0)")
                fact("Voice", voice)
                if !model.damaged.isEmpty {
                    Text("\(model.damaged.count) saved entries cannot be read. They are kept as they are.").role(.small, .caution)
                }
            }
        } footer: {
            QuietButton(title: "Example session") { model.show(.debugSession) }
            QuietButton(title: "Back") { model.show(.setup) }
        }
        .onAppear {
            frames.start()
            diary = FigureDiaryFile.read()
        }
        .task { voice = await Voice.name(model.state?.settings.coach ?? .man, model.engine?.library) }
        .onDisappear { frames.stop() }
        .onChange(of: phase) { if phase != .active { frames.pause() } }
    }

    private func dropped(_ name: String, _ frames: FrameMonitor) -> String {
        "\(name): \(frames.framesDropped) dropped of \(frames.framesShown), longest \(Int((frames.longestFrame * 1_000).rounded())) ms"
    }

    private func fact(_ name: String, _ value: String) -> some View {
        // One layout that changes shape: the words stay the same views when the text size changes.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.medium))
        return layout {
            Text(name).role(.body, .textQuiet).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).role(.bodyStrong).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var signature: String {
        switch Signature.watch(now: .now).status {
        case .notNeeded: "None in this copy. Nothing can run out."
        case .unreadable: "It cannot be read. \(SignatureWatch.step)"
        case .valid(let end), .runsOutSoon(let end): "Runs out on \(end.formatted(date: .long, time: .shortened))."
        case .ranOut(let end): "Ran out on \(end.formatted(date: .long, time: .shortened)). \(SignatureWatch.step)"
        }
    }
}
