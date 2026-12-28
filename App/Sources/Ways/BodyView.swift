import AppLogic
import Core
import SwiftUI

/// Know your body: one card for every muscle, joint and word of training.
struct BodyView: View {
    enum Part: CaseIterable, Hashable {
        case muscles, joints, words

        var title: String {
            switch self {
            case .muscles: "Muscles"
            case .joints: "Joints"
            case .words: "Words of training"
            }
        }
        var cards: [BodyCard] {
            switch self {
            case .muscles: BodyCard.muscles
            case .joints: BodyCard.joints
            case .words: BodyCard.words
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var part = Part.muscles
    @State private var open: BodyCard?

    var body: some View {
        StepScreen(label: "More ways to train", title: "Know your body", detail: "What works when you train, and what the words mean. A few minutes at a time is enough.") {
            ForgedRow(symbol: "hand.point.up.left.fill", title: "Touch the figure", detail: "Turn it, and touch a muscle to learn its name") { model.waysPage = .figure(nil) }
            Chips(all: Part.allCases, chosen: part, title: \.title) { part = $0 }
            ChoiceList {
                ForEach(part.cards) { card in ForgedRow(title: card.title, detail: card.anatomicalName) { open = card } }
            }
        } footer: {
            QuietButton(title: "Back") { model.waysPage = .all }
        }
        .sheet(item: $open) { BodyCardSheet(card: $0) }
        #if DEBUG
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { open = BodyCard(Muscle.quads) } }
        #endif
    }
}

/// One card. A muscle also shows where it lies, and what the user's own training did for it.
struct BodyCardSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// More than one when an exercise led here: all it trains, the main ones first.
    let cards: [BodyCard]
    /// The exercise, or where else it belongs to.
    var label = "Know your body"
    @State private var chosen: BodyCard.Topic?

    init(card: BodyCard) { cards = [card] }
    init(_ exercise: ExerciseCards) { (cards, label) = (exercise.cards, exercise.name) }

    private var card: BodyCard { cards.first { $0.topic == chosen } ?? cards[0] }

    var body: some View {
        ZStack {
            ForgeGround()
            StepScreen(label: label, title: card.title, detail: card.anatomicalName) {
                if cards.count > 1 {
                    Chips(all: cards.map(\.topic), chosen: card.topic, title: { topic in cards.first { $0.topic == topic }?.title ?? "" }) { chosen = $0 }
                }
                if case .muscle(let muscle) = card.topic {
                    MuscleMapView(heat: [muscle: 1]).frame(height: 260).frame(maxWidth: .infinity)
                    if model.screen == .ways, model.waysPage == .body {
                        ForgedRow(symbol: "rotate.3d", title: "See it on the figure") {
                            dismiss()
                            model.waysPage = .figure(muscle)
                        }
                    }
                }
                Card { Text(card.text).role(.body) }
                if let more = card.more {
                    Card {
                        Text(heading).role(.heading).accessibilityAddTraits(.isHeader)
                        Text(more).role(.body)
                    }
                }
                if case .muscle(let muscle) = card.topic, let training = model.training(of: muscle, now: .now) {
                    Card {
                        Text("In your training").role(.heading).accessibilityAddTraits(.isHeader)
                        Text(training.week).role(.bodyStrong, .actionText)
                        ForEach(training.exercises.filter(\.isAtHome)) { Text($0.name).role(.body) }
                        let others = training.exercises.filter { !$0.isAtHome }
                        if !others.isEmpty {
                            Text("With tools you don’t have").role(.small, .textQuiet)
                            ForEach(others) { Text($0.name).role(.body, .textQuiet) }
                        }
                    }
                }
            } footer: {
                QuietButton(title: "Close") { dismiss() }
            }
            .sheetEdge()
        }
    }

    private var heading: String {
        if case .joint = card.topic { return "What keeps it stable" }
        return "Feel it work"
    }
}

extension AppModel {
    func cards(of exerciseID: String) -> ExerciseCards? { engine.flatMap { ExerciseCards(exerciseID, library: $0.library) } }

    func training(of muscle: Muscle, now: Date) -> MuscleTraining? {
        guard let record = state?.record, let engine else { return nil }
        return MuscleTraining(muscle, record: record, today: LocalDay(now, in: .current), engine: engine)
    }
}
