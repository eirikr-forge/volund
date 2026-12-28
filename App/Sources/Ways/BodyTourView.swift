import AppLogic
import Core
import SwiftUI

/// The figure to turn and to touch: every muscle says its name. The figure itself stands behind this page, as in a session.
struct BodyTourView: View {
    @Environment(AppModel.self) private var model
    @State private var guide: BodyGuide?
    @State private var card: BodyCard?
    /// Where the finger was at the last picture.
    @State private var last: CGFloat?
    let start: Muscle?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    HapticPlayer.shared.play(.tap)
                    model.waysPage = .body
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ColorToken.actionText.color)
                        .frame(width: Spacing.tapTarget, height: Spacing.tapTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(PressedStyle())
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, Spacing.small)
            stage
            words
        }
        // These words are large from the start. Beyond this size they would take the place of the figure.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .sheet(item: $card) { BodyCardSheet(card: $0) }
        .onAppear {
            guard guide == nil else { return }
            let new = BodyGuide(showing: start)
            guide = new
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
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { guide?.window = $0 }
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
            .accessibilityValue(guide?.muscle.map { BodyCard($0).title } ?? "No muscle chosen")
            .accessibilityHint("Goes through the muscles")
            .accessibilityAdjustableAction { way in guide?.step(way == .decrement ? -1 : 1) }
            .accessibilityIdentifier("figure")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            let chosen = guide?.muscle.map { BodyCard($0) }
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(chosen?.title ?? "Touch a muscle").role(.farTitle).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                Text(chosen?.anatomicalName ?? "Turn the figure with a finger.").role(.body, .textQuiet)
                if let muscle = guide?.muscle, let training = model.training(of: muscle, now: .now) { Text(training.week).role(.bodyStrong, .actionText) }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Spacing.medium) {
                arrow("chevron.left", "Muscle before", -1)
                MainButton(title: "Read its card") { card = chosen }.disabled(chosen == nil)
                arrow("chevron.right", "Next muscle", 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.regular)
        .padding(.top, Spacing.medium)
        .padding(.bottom, Spacing.medium)
        .background { Shade(isTop: false) }
        .animated(.settle, value: guide?.muscle)
    }

    private func arrow(_ symbol: String, _ name: String, _ way: Int) -> some View {
        Button { guide?.step(way) } label: {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(ColorToken.actionText.color)
                .frame(width: 56, height: 56)
                .background(ColorToken.raised.color, in: .circle)
                .overlay { Circle().strokeBorder(ColorToken.edge.color, lineWidth: 1) }
                .contentShape(.circle)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}

/// Moves the figure while this page is open.
@MainActor @Observable
final class BodyGuide: NSObject {
    /// The one that is lit.
    private(set) var muscle: Muscle?
    @ObservationIgnored private var tour: BodyTour
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: Double?
    @ObservationIgnored var window = CGRect.zero

    init(showing muscle: Muscle?) {
        tour = BodyTour(SkinInUse.skin, showing: muscle)
        self.muscle = muscle
        super.init()
    }

    func begin() {
        Task { await FigureStage.shared.prepare() }
        // It is held by the link for as long as that runs.
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func end() {
        link?.invalidate()
        link = nil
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

    @objc private func tick(_ link: CADisplayLink) {
        let seconds = min(0.1, link.timestamp - (last ?? link.timestamp))
        last = link.timestamp
        FigureStage.shared.show(tour.shot(after: seconds), in: window, after: seconds)
    }
}
