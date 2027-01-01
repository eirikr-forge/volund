import AppLogic
import Core
import SwiftUI

/// The figure to turn and to touch: every muscle says its name. The figure itself stands behind this page, as in a session.
/// Until one is touched, the work of the last days glows on it.
struct BodyTourView: View {
    @Environment(AppModel.self) private var model
    @State private var guide: BodyGuide?
    @State private var card: BodyCard?
    /// Where the finger was at the last picture.
    @State private var last: CGFloat?
    /// Where the figure stands. It is known before the guide is there.
    @State private var window = CGRect.zero
    let start: Muscle?

    var body: some View {
        VStack(spacing: 0) {
            stage
            VStack(alignment: .leading, spacing: Spacing.medium) {
                if let muscle = guide?.muscle { words(muscle) } else { rest }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The words take the height they need, and the figure stands in what is left.
            .fixedSize(horizontal: false, vertical: true)
            .padding(Spacing.regular)
            .background(ColorToken.surface.color.opacity(0.92), in: .rect(cornerRadius: Radius.poster))
            .overlay { RoundedRectangle(cornerRadius: Radius.poster).strokeBorder(ColorToken.line.color, lineWidth: Spacing.hairline) }
            .padding(.horizontal, Spacing.medium)
            .padding(.bottom, Spacing.small)
            .animated(.turn, value: guide?.muscle)
        }
        // These words are large from the start. Beyond this size they would take the place of the figure.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .sheet(item: $card) { BodyCardSheet(card: $0) }
        .onAppear {
            guard guide == nil, let record = model.state?.record, let engine = model.engine else { return }
            let today = LocalDay(.now, in: .current)
            let new = BodyGuide(
                showing: start, week: Warmth.heat(for: record, today: today, engine: engine), tags: BodyTag.three(for: record, today: today, engine: engine))
            guide = new
            new.window = window
            new.begin()
        }
        .onDisappear {
            guide?.end()
            guide = nil
        }
    }

    private var stage: some View {
        Color.clear
            .contentShape(.rect)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place in
                window = place
                guide?.window = place
            }
            .gesture(
                DragGesture(minimumDistance: 6).onChanged { drag in
                    guide?.drag(by: drag.translation.width - (last ?? 0))
                    last = drag.translation.width
                }
                .onEnded { drag in
                    last = nil
                    guide?.letGo(drag.predictedEndTranslation.width - drag.translation.width)
                }
            )
            .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { guide?.touch($0.location) })
            .accessibilityElement()
            .accessibilityLabel("Figure")
            .accessibilityValue(guide.map { guide in guide.muscle.map { BodyCard($0).title } ?? guide.spokenTags } ?? "")
            .accessibilityHint("Goes through the muscles")
            .accessibilityAdjustableAction { way in guide?.step(way == .decrement ? -1 : 1) }
            .accessibilityIdentifier("figure")
            .overlay {
                // The page is never empty: their picture stands there until they do.
                if guide?.isSeen != true {
                    PosterFigure(exerciseID: Poster.portrait, height: window.height * 0.9, width: window.width, alignment: .center).transition(.opacity).allowsHitTesting(false)
                }
            }
            .animated(.settle, value: guide?.isSeen)
            .overlay(alignment: .topLeading) {
                if let guide, guide.isSeen, guide.muscle == nil {
                    TagLayer(tags: guide.shown).transition(.opacity)
                    Text("Turn it. Touch a muscle.").role(.small, .textQuiet).padding(.horizontal, Spacing.regular)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        // Above the head, never across the body.
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animated(.turn, value: guide?.muscle == nil)
    }

    /// Before a muscle is touched: how far a joint has come, for whoever has one that is healing.
    @ViewBuilder private var rest: some View {
        HStack(alignment: .center, spacing: Spacing.medium) {
            if let path = model.progress(now: .now)?.paths.first {
                Button {
                    HapticPlayer.shared.play(.tap)
                    model.enter(.progress)
                } label: {
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Text("Your \(path.joint.phrase)").role(.heading)
                        Text("\(path.phase.title) · \(path.done) of \(path.asks.count) done").role(.small, .textQuiet)
                        Meter(share: path.asks.isEmpty ? 0 : Double(path.done) / Double(path.asks.count)).padding(.top, Spacing.tight)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(PressedStyle())
                .accessibilityElement(children: .combine)
                .accessibilityHint("Shows what comes next")
            } else {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("Your last seven days").role(.heading)
                    Text("What glows worked lately. With every day of rest it cools.").role(.small, .textQuiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            arrow("chevron.right", "Next muscle", 1)
        }
    }

    @ViewBuilder private func words(_ muscle: Muscle) -> some View {
        let chosen = BodyCard(muscle)
        HStack(alignment: .top, spacing: Spacing.small) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(chosen.title).role(.tile).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Text(chosen.anatomicalName ?? "").role(.body, .textQuiet)
                if let training = model.training(of: muscle, now: .now) { Text(training.week).role(.bodyStrong, .actionText) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            RoundButton(symbol: "xmark", name: "No muscle") { guide?.light(nil) }
        }
        HStack(spacing: Spacing.medium) {
            arrow("chevron.left", "Muscle before", -1)
            MainButton(title: "Read its card") { card = chosen }
            arrow("chevron.right", "Next muscle", 1)
        }
    }

    private func arrow(_ symbol: String, _ name: String, _ way: Int) -> some View {
        EdgedButton(symbol: symbol, name: name, size: 56, ground: .raised) { guide?.step(way) }
    }
}

/// A bar that fills with finished work.
struct Meter: View {
    let share: Double

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(ColorToken.raised.color)
                Capsule().fill(LinearGradient(colors: [ColorToken.effort.color, ColorToken.gold.color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: space.size.width * min(1, max(0, share)))
            }
        }
        .frame(height: 9)
        .accessibilityHidden(true)
    }
}

/// The words beside the figure, each with a line to its muscle. They follow the figure when it turns, and fade when the muscle turns away.
private struct TagLayer: View {
    let tags: [BodyGuide.Shown]

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            let rows = BodyTag.rows(of: tags.map { ($0.tag.side, Double($0.point.y)) }, in: space.size.height)
            ForEach(Array(zip(tags, rows)), id: \.0.id) { shown, row in
                let isLeft = shown.tag.side == .left
                let edge = isLeft ? 104.0 : width - 104
                ZStack {
                    Path { path in
                        path.move(to: CGPoint(x: edge, y: row - 12))
                        path.addLine(to: shown.point)
                    }
                    .stroke(RoomLight.pointer.color.opacity(0.75), lineWidth: 1)
                    Circle().fill(RoomLight.pointer.color).frame(width: 6, height: 6).position(shown.point)
                    VStack(alignment: isLeft ? .leading : .trailing, spacing: 0) {
                        Text(shown.tag.title).role(.bodyStrong)
                        Text(shown.tag.detail).role(.small)
                    }
                    .multilineTextAlignment(isLeft ? .leading : .trailing)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(width: 90, alignment: isLeft ? .leading : .trailing)
                    .position(x: isLeft ? 57 : width - 57, y: row)
                }
                // Gone only once the muscle has turned away.
                .opacity(min(1, max(0, 0.6 + shown.facing * 5)))
            }
        }
        .allowsHitTesting(false)
        // The figure says them.
        .accessibilityHidden(true)
    }
}

/// Moves the figure while this page is open.
@MainActor @Observable
final class BodyGuide: NSObject {
    /// The one that is lit.
    private(set) var muscle: Muscle?
    /// The words beside the figure, where they stand at the moment.
    private(set) var shown: [Shown] = []
    /// The living figure stands there, so its picture can go.
    private(set) var isSeen = false
    @ObservationIgnored private var entry = 0
    @ObservationIgnored private var waited = 0.0
    struct Shown: Identifiable, Equatable {
        let tag: BodyTag
        var point: CGPoint
        var facing: Double
        var id: Muscle { tag.muscle }
    }
    private let tags: [BodyTag]
    /// What the last days have left on the body. It warms up when the page is entered, in a few steps: each new colour costs the phone a moment.
    private let week: [Muscle: Double]
    @ObservationIgnored private var warmth = 0.0
    @ObservationIgnored private var entered = 0.0
    private static let steps = 8.0
    @ObservationIgnored private var spots: [Muscle: BodyTour.Spot] = [:]
    @ObservationIgnored private var tour: BodyTour
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: Double?
    @ObservationIgnored var window = CGRect.zero

    init(showing muscle: Muscle?, week: [Muscle: Double], tags: [BodyTag]) {
        tour = BodyTour(SkinInUse.skin, showing: muscle)
        self.week = week
        // At once where nothing may move.
        if UIAccessibility.isReduceMotionEnabled || Still.isAsked { (tour.week, warmth) = (week, 1) }
        self.tags = tags
        self.muscle = muscle
        super.init()
    }

    func begin() {
        FigureStage.shared.backdrop = .body
        entry = FigureStage.shared.entries
        Task { await FigureStage.shared.prepare() }
        let (tags, skin) = (tags, SkinInUse.skin)
        Task {
            spots = await Task.detached(priority: .userInitiated) {
                Dictionary(uniqueKeysWithValues: tags.compactMap { tag in BodyTour.spot(of: tag.muscle, on: tag.side, skin).map { (tag.muscle, $0) } })
            }.value
        }
        // It is held by the link for as long as that runs.
        link = .running(self, #selector(tick))
    }

    func end() {
        link?.invalidate()
        link = nil
        if FigureStage.shared.backdrop == .body { FigureStage.shared.backdrop = .forge }
    }

    var spokenTags: String { tags.map { "\($0.title), \($0.detail)" }.joined(separator: ". ") }

    func light(_ muscle: Muscle?) {
        tour.light(muscle)
        self.muscle = tour.muscle
    }

    func drag(by points: CGFloat) { tour.drag(by: Double(points)) }
    func letGo(_ points: CGFloat) { tour.letGo(Double(points)) }

    func touch(_ point: CGPoint) {
        guard let found = tour.muscle(at: point, in: window, of: FigureStage.shared.seen) else { return }
        HapticPlayer.shared.play(.tap)
        tour.light(found == muscle ? nil : found)
        muscle = tour.muscle
    }

    func step(_ way: Int) {
        HapticPlayer.shared.play(.tap)
        tour.step(way)
        muscle = tour.muscle
    }

    private func warm(_ seconds: Double) {
        guard warmth < 1, isSeen else { return }
        entered += seconds
        // A moment cold, so it is seen to come.
        let now = (min(1, max(0, (entered - 0.3) / 1.1)) * Self.steps).rounded(.down) / Self.steps
        guard now > warmth else { return }
        warmth = now
        tour.week = week.mapValues { $0 * now }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let seconds = min(0.1, link.timestamp - (last ?? link.timestamp))
        last = link.timestamp
        if !isSeen {
            waited += seconds
            // Its view may have opened a moment before this began.
            isSeen = FigureStage.shared.isSeen(after: waited > 3 ? 0 : entry)
        }
        warm(seconds)
        FigureStage.shared.show(tour.shot(after: seconds), in: window, after: seconds)
        guard muscle == nil, !spots.isEmpty, window.width > 1 else { return }
        let next = tags.compactMap { tag -> Shown? in
            guard let spot = spots[tag.muscle] else { return nil }
            let (point, facing) = tour.place(of: spot, in: window, of: FigureStage.shared.seen)
            return Shown(tag: tag, point: CGPoint(x: point.x - window.minX, y: point.y - window.minY), facing: facing)
        }
        // Nothing is drawn again while the figure stands still.
        let isStill = next.count == shown.count && zip(next, shown).allSatisfy { abs($0.point.x - $1.point.x) < 0.3 && abs($0.point.y - $1.point.y) < 0.3 }
        if !isStill { shown = next }
    }
}
