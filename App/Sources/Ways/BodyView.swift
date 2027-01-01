import AppLogic
import Core
import SwiftUI

enum BodyPart: Hashable, CaseIterable, Identifiable {
    /// The figure to turn and to touch, a card for everything on it, and the stretches.
    case worked, learn, stretch

    var id: Self { self }
    var title: String {
        switch self {
        case .worked: "Worked"
        case .learn: "Learn"
        case .stretch: "Stretch"
        }
    }
}

/// Everything about the user's own body: what has worked, what it is called, and what loosens it.
struct BodyRoom: View {
    @Environment(AppModel.self) private var model
    /// Where on the screen the figure stands.
    @State private var window = CGRect.zero
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ZStack {
            ForgeGround()
            // Only while it is looked at: the figure stands in one place at a time.
            if model.room == .body, model.bodyPart == .worked {
                // The same light as behind the figure, so nothing is dark until it stands there.
                GeometryReader { space in
                    RadialGradient(gradient: Gradient(stops: RoomLight.body(in: ThemeInUse.shared.theme).map(\.stop)), center: .center, startRadius: 0, endRadius: space.size.height * 0.37)
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
                // Their picture stands behind the living figure, whose view covers it as soon as it is really there. So the page is never empty.
                GeometryReader { _ in
                    PosterFigure(exerciseID: Poster.portrait, height: window.height * 0.9, width: window.width, alignment: .center).position(x: window.midX, y: window.midY)
                }
                .ignoresSafeArea()
                FigureView()
                BodyTourView(window: $window, start: model.bodyMuscle)
            }
            if model.bodyPart != .worked { ScrollView { page.entering().id(model.bodyPart) }.scrollBounceBehavior(.always) }
        }
        .safeAreaInset(edge: .top) { head }
        .environment(\.colorScheme, .dark)
    }

    private var head: some View {
        let layout = typeSize > .xLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small)) : AnyLayout(HStackLayout(spacing: Spacing.regular))
        return layout {
            RoomTitle(title: "Body")
            PartSwitch(chosen: model.bodyPart) { part in (model.bodyPart, model.bodyMuscle) = (part, nil) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.regular)
        .padding(.bottom, Spacing.tight)
        .background {
            if model.bodyPart != .worked {
                TopLight().overlay(alignment: .bottom) {
                    LinearGradient(colors: [ColorToken.ground.color, ColorToken.ground.color.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Spacing.regular).offset(y: Spacing.regular)
                }
            }
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: Spacing.regular) {
            if model.bodyPart == .learn { LearnPart() } else { StretchPart() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.regular)
    }
}

/// Three words in one capsule, one of them chosen.
private struct PartSwitch: View {
    let chosen: BodyPart
    let choose: (BodyPart) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BodyPart.allCases) { part in
                let isOn = part == chosen
                Button {
                    HapticPlayer.shared.play(.tap)
                    choose(part)
                } label: {
                    Text(part.title)
                        .font(TypeRole.small.font)
                        .foregroundStyle((isOn ? ColorToken.ground : .text).color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? ColorToken.text.color : .clear, in: .capsule)
                        .contentShape(.rect)
                }
                .buttonStyle(PressedStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(Spacing.tight)
        .background(ColorToken.raised.color, in: .capsule)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .animated(.strike, value: chosen)
    }
}

/// One card for every muscle, joint and word of training.
private struct LearnPart: View {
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

    @State private var part = Part.muscles
    @State private var open: BodyCard?

    private func picture(_ card: BodyCard) -> RowPicture? { if case .muscle(let muscle) = card.topic { .muscle(muscle) } else { nil } }

    var body: some View {
        Text("What works when you train, and what the words mean. A few minutes at a time is enough.").role(.body, .textQuiet)
        Chips(all: Part.allCases, chosen: part, title: \.title) { part = $0 }
        ChoiceList {
            ForEach(part.cards) { card in ForgedRow(picture: picture(card), title: card.title, detail: card.anatomicalName) { open = card } }
        }
        .sheet(item: $open) { BodyCardSheet(card: $0) }
        #if DEBUG
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-sheet") { open = BodyCard(Muscle.quads) } }
        #endif
    }
}

/// What loosens the body: a whole workout of it, or a few minutes before the breathing.
private struct StretchPart: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            Text("Stretching helps you move freely, and it is a good way to end a day.").role(.body, .textQuiet)
            if let ready = model.ways(now: .now)?.ready.first(where: { $0.workout.choices.style == .mobility }) {
                WidePoster(label: "A whole workout", title: ready.workout.name, detail: "\(ready.workout.title) · \(ready.size)", poster: ready.poster) { model.start(.chosen(choices: ready.workout.choices)) }
            }
            if let gentle = model.stretches(now: .now), let engine = model.engine {
                WidePoster(
                    label: "About four minutes", title: "Gentle stretches", detail: "Then Calm, if you like",
                    poster: Poster(gentle.items.first { $0.exerciseID != "childs-pose" }?.exerciseID ?? "childs-pose", .teal)
                ) { model.stretch(after: nil) }
                RoomHeading(title: "In them today")
                Card {
                    ForEach(names(gentle, engine), id: \.id) { one in
                        HStack(spacing: Spacing.medium) {
                            RowPictureView(picture: .exercise(one.id))
                            Text(one.name).role(.bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func names(_ session: Session, _ engine: Engine) -> [(id: String, name: String)] {
        var seen: Set<String> = []
        return session.items.compactMap { seen.insert($0.exerciseID).inserted ? engine.library[$0.exerciseID].map { ($0.id, $0.name) } : nil }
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
                    if model.screen == .body, model.bodyPart == .learn {
                        ForgedRow(symbol: "rotate.3d", title: "See it on the figure") {
                            dismiss()
                            (model.bodyMuscle, model.bodyPart) = (muscle, .worked)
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
