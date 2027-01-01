import AppLogic
import Core
import SwiftUI
import UIKit

/// The first thing on the screen: today's work as one picture, a few large words, and the button that starts it.
struct HeroView<Deck: View>: View {
    let hero: Hero
    /// "Tuesday evening"
    let moment: String
    /// Of the bar with the clock.
    let top: CGFloat
    let openSetup: () -> Void
    /// What can be done, at the foot.
    @ViewBuilder var deck: Deck
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The trainer, once they move.
    @State private var trainer: TodayTrainer?
    /// Where the figure stands on this page.
    @State private var place = CGRect.zero

    /// They move only while somebody looks at them, and for whoever wants movement. Arms that are held up stay a picture.
    private var isWatched: Bool { model.room == .today && !model.isRoomCovered && hero.mood != .done && !reduceMotion && !typeSize.isAccessibilitySize && !Still.isAsked }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            HStack {
                Text(moment.uppercased()).role(.label, .actionText).accessibilityLabel(moment)
                Spacer(minLength: Spacing.small)
                RoundButton(symbol: "gearshape.fill", name: "Setup", action: openSetup)
            }
            if typeSize.isAccessibilitySize {
                title.dynamicTypeSize(DynamicTypeSize.xLarge)
                PosterFigure(exerciseID: hero.exerciseID, height: 220, width: 300).frame(maxWidth: .infinity)
            } else {
                stage.frame(minHeight: 300, maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text(hero.line).role(.statement)
                if !hero.chips.isEmpty { FactLine(facts: hero.chips) }
                deck
            }
        }
        .padding(.horizontal, Spacing.large)
        .padding(.top, top + Spacing.small)
        .padding(.bottom, Spacing.regular)
        .background {
            ZStack {
                HeroLight()
                // The picture stays behind the living figure, whose view covers it as soon as it is really there. So the page is never empty.
                if !typeSize.isAccessibilitySize { standing.entering(1) }
                if let trainer { FigureView().opacity(trainer.isSeen ? 1 : 0.02).allowsHitTesting(false) }
            }
            .animated(.settle, value: trainer?.isSeen)
        }
        .coordinateSpace(.named("hero"))
        .task(id: Watch(trailer: hero.trailer, isWatched: isWatched)) { await watch() }
    }

    private struct Watch: Hashable {
        let trailer: [String]
        let isWatched: Bool
    }

    /// The picture is there at once. When the figure stands ready, it takes the place of the picture and begins to move.
    private func watch() async {
        trainer?.end()
        trainer = nil
        guard isWatched, let library = model.engine?.library else { return }
        let trailer = hero.trailer
        while !FigureStage.isStanding { guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return } }
        let shown = await Task.detached(priority: .utility) { Demonstration(trailer, library: library) }.value
        guard !Task.isCancelled, let shown else { return }
        let new = TodayTrainer(shown)
        new.begin()
        trainer = new
        // Ends when the page is left: this waits until it is told to stop.
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3_600)) }
        new.end()
        if trainer === new { trainer = nil }
    }

    private var title: some View {
        Text(hero.title).role(.poster).lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(hero.spoken)
            .accessibilityAddTraits([.isHeader, .isStaticText])
            .accessibilityIdentifier("today")
    }

    /// The picture of the exercise and the shadow it stands on.
    private var standing: some View {
        GeometryReader { _ in
            ZStack(alignment: .bottom) {
                Circle()
                    .fill(RadialGradient(colors: [ThemeInUse.shared.theme.shadow.color.opacity(0.7), .clear], center: .center, startRadius: 0, endRadius: 110))
                    .frame(width: 220, height: 220).scaleEffect(x: 1, y: 0.1).frame(height: 22)
                PosterFigure(exerciseID: hero.exerciseID, height: max(0, place.height - Spacing.medium), width: place.width).padding(.bottom, Spacing.medium)
            }
            .frame(width: place.width, height: place.height)
            .offset(x: place.minX, y: place.minY)
        }
        .accessibilityHidden(true)
    }

    private var stage: some View {
        GeometryReader { space in
            let size = space.size
            ZStack(alignment: .bottom) {
                title.dynamicTypeSize(...DynamicTypeSize.xLarge).frame(maxHeight: .infinity, alignment: .top).entering()
                // The figure stands under the words and hides none of them.
                let height = max(180, size.height - 96)
                Color.clear
                .frame(width: size.width, height: height)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("hero")) } action: { place = $0 }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { trainer?.window = $0 }
                .onChange(of: trainer == nil, initial: true) { trainer?.window = space.frame(in: .global).divided(atDistance: height, from: .maxYEdge).slice }
                .accessibilityHidden(true)
                // What is being shown, as quiet as a caption. The list beside Start says the same to whoever listens.
                if let trainer, trainer.isSeen, hero.trailer.count > 1 {
                    Text(trainer.name).role(.body).lineLimit(1).minimumScaleFactor(0.7).id(trainer.name).transition(.opacity)
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(.top, 70)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .animated(.settle, value: trainer?.name)
            .contentShape(.rect)
            // A finger that goes sideways turns the trainer. Up and down still moves the page.
            .gesture(SidewaysDrag { trainer?.drag($0) } ended: { trainer?.letGo($0) })
        }
    }
}

/// A finger that goes sideways. One that goes up or down is never taken, so it moves the page as everywhere else.
struct SidewaysDrag: UIGestureRecognizerRepresentable {
    /// Told how many points it went since the last time.
    let moved: (CGFloat) -> Void
    /// Told how far it would still have gone.
    let ended: (CGFloat) -> Void

    init(moved: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat) -> Void) { (self.moved, self.ended) = (moved, ended) }

    typealias Coordinator = Judge
    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.5
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .changed:
            moved(recognizer.translation(in: recognizer.view).x)
            recognizer.setTranslation(.zero, in: recognizer.view)
        case .ended, .cancelled: ended(recognizer.velocity(in: recognizer.view).x * 0.2)
        default: break
        }
    }
}

/// Moves the trainer on Today. It rests as soon as the page is scrolled away.
@MainActor @Observable
final class TodayTrainer: NSObject {
    /// The first pictures are drawn, so the still one can go.
    private(set) var isSeen = false
    /// The exercise that is being shown.
    private(set) var name: String
    /// Where the figure stands on the screen.
    @ObservationIgnored var window = CGRect.zero
    @ObservationIgnored private var shown: Demonstration
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: Double?
    /// How often the figure had come into a view before this page asked for it.
    @ObservationIgnored private var entry = 0

    init(_ shown: Demonstration) {
        (self.shown, name) = (shown, shown.name)
        super.init()
    }

    func begin() {
        FigureStage.shared.backdrop = .today
        entry = FigureStage.shared.entries
        // It is held by the link for as long as that runs.
        link = .running(self, #selector(tick))
    }

    func end() {
        link?.invalidate()
        link = nil
        if FigureStage.shared.backdrop == .today { FigureStage.shared.backdrop = .forge }
    }

    func drag(_ points: CGFloat) { if isSeen { shown.drag(by: Double(points)) } }
    func letGo(_ rest: CGFloat) { if isSeen { shown.letGo(Double(rest)) } }

    @objc private func tick(_ link: CADisplayLink) {
        let seconds = min(0.1, link.timestamp - (last ?? link.timestamp))
        last = link.timestamp
        guard window.width > 1, window.maxY > 60 else { return }
        let stage = FigureStage.shared
        // A figure made anew begins in the forge.
        if stage.backdrop == .forge { stage.backdrop = .today }
        stage.show(shown.shot(after: seconds), in: window.offsetBy(dx: -stage.corner.x, dy: -stage.corner.y), after: seconds)
        if name != shown.name { name = shown.name }
        if !isSeen, stage.isSeen(after: entry) { isSeen = true }
    }
}

/// The light of the theme behind the figure, falling off to the ground at the edges.
private struct HeroLight: View {
    var body: some View {
        GeometryReader { space in
            RadialGradient(
                gradient: Gradient(stops: RoomLight.today(in: ThemeInUse.shared.theme).map(\.stop)), center: UnitPoint(x: 0.5, y: 0.45), startRadius: 0,
                endRadius: max(space.size.width * 0.9, min(space.size.height * 0.56, 460)))
        }
        .accessibilityHidden(true)
    }
}

/// "40 min · 17 exercises · Two dumbbells": short facts, as quiet as they are.
struct FactLine: View {
    let facts: [String]

    var body: some View {
        // A fact is never broken in the middle.
        Text(facts.map { $0.replacingOccurrences(of: " ", with: "\u{A0}") }.joined(separator: " · ")).role(.body)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(facts.joined(separator: ", "))
            .accessibilityAddTraits(.isStaticText)
    }
}

/// The one thing to do on Today.
struct StartButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.step)
            action()
        } label: {
            Text(title)
                .role(.action, .onAction)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 60)
                .padding(.horizontal, Spacing.regular)
                .background(ColorToken.action.color, in: .rect(cornerRadius: 30))
                .shadow(color: ColorToken.action.color.opacity(0.4), radius: Spacing.regular, y: Spacing.small)
        }
        .buttonStyle(PressedStyle())
    }
}

/// Something that wants a word before the work: a question, or a warning.
struct SlimRow: View {
    let symbol: String
    var tint = ColorToken.actionText
    let title: String
    /// Nil when it only says something.
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button {
                HapticPlayer.shared.play(.tap)
                action()
            } label: { row }
                .buttonStyle(PressedStyle())
        } else {
            row.accessibilityElement(children: .combine)
        }
    }

    private var row: some View {
        HStack(spacing: Spacing.medium) {
            Image(systemName: symbol).foregroundStyle(tint.color).accessibilityHidden(true)
            Text(title).role(.bodyStrong).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            if action != nil { Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(tint.color).accessibilityHidden(true) }
        }
        .padding(.horizontal, Spacing.regular)
        .padding(.vertical, Spacing.small)
        .frame(minHeight: Spacing.tapTarget)
        .background(ColorToken.text.color.opacity(0.1), in: .rect(cornerRadius: Spacing.large))
        .contentShape(.rect)
    }
}
