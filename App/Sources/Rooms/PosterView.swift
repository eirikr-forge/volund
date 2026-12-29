import AppLogic
import Core
import SwiftUI
import UIKit

/// The pictures of the exercises, read and unpacked away from the screen and kept while they are in use.
@MainActor @Observable
final class PosterShelf {
    static let shared = PosterShelf()
    private var pictures: [String: CGImage] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var asked: Set<String> = []
    private static let most = 48

    static func name(_ exerciseID: String) -> String { Poster.file(exerciseID, SkinInUse.skin) }

    func picture(_ exerciseID: String) -> CGImage? { pictures[Self.name(exerciseID)] }

    func fetch(_ exerciseID: String) async {
        let name = Self.name(exerciseID)
        guard pictures[name] == nil, asked.insert(name).inserted else { return }
        let picture = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let file = Bundle.main.url(forResource: name, withExtension: "webp"), let data = try? Data(contentsOf: file) else { return nil }
            return UIImage(data: data)?.preparingForDisplay()?.cgImage
        }.value
        asked.remove(name)
        guard let picture else { return }
        pictures[name] = picture
        order.append(name)
        if order.count > Self.most { pictures[order.removeFirst()] = nil }
    }
}

/// The figure in one exercise, standing free. It fades in once it has been read, and says nothing itself.
struct PosterFigure: View {
    let exerciseID: String
    /// The room it has. A tall picture takes the height, and one that lies takes the width.
    let height: CGFloat
    let width: CGFloat
    var alignment = Alignment.bottom

    var body: some View {
        let picture = PosterShelf.shared.picture(exerciseID)
        ZStack {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFit().frame(width: width, height: height, alignment: alignment).transition(.opacity)
            }
        }
        .frame(width: width, height: height)
        .animated(.turn, value: picture != nil)
        .task(id: PosterShelf.name(exerciseID)) { await PosterShelf.shared.fetch(exerciseID) }
        .accessibilityHidden(true)
    }
}

extension GradientStop {
    var stop: Gradient.Stop { .init(color: color.color, location: place) }
}

/// The light, the figure in it, and the dark at the foot on which the words stand.
struct PosterGround: View {
    let poster: Poster
    /// The figure stands at the side, and the words beside it.
    var isWide = false
    /// Very large words need the whole poster.
    var isCovered = false

    var body: some View {
        GeometryReader { space in
            let (width, height) = (space.size.width, space.size.height)
            ZStack(alignment: isWide ? .topTrailing : .top) {
                RadialGradient(
                    colors: [poster.light.near.color, poster.light.far.color], center: UnitPoint(x: isWide ? 0.75 : 0.5, y: 0.32), startRadius: 0, endRadius: max(width, height) * 0.8)
                if isWide {
                    PosterFigure(exerciseID: poster.exerciseID, height: height * 1.14, width: width * 0.5, alignment: .top).offset(x: -Spacing.small, y: Spacing.small)
                } else {
                    // The feet go down into the dark: so the body is large, and the words have their place.
                    PosterFigure(exerciseID: poster.exerciseID, height: height * 0.98, width: width * 1.06, alignment: .top)
                        .offset(y: Spacing.small)
                }
                if isCovered {
                    PosterLight.veil.color.opacity(0.86)
                } else {
                    LinearGradient(
                        stops: PosterLight.veilStops.map { .init(color: PosterLight.veil.color.opacity($0.strength), location: $0.place) }, startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: width, height: height, alignment: .top)
        }
        .accessibilityHidden(true)
    }
}

/// A workout as a poster: a tap opens it.
struct PosterTile: View {
    let title: String
    let detail: String
    let poster: Poster
    var height: CGFloat = 196
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: Spacing.huge)
                Text(title).role(.tile).lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.8)
                Text(detail).role(.small)
            }
            .multilineTextAlignment(.leading)
            .padding(Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity, alignment: .bottomLeading)
            .background { PosterGround(poster: poster, isCovered: typeSize > .xxLarge) }
            .clipShape(.rect(cornerRadius: Radius.poster))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(.isButton)
    }
}

/// As wide as the page, for the one thing that goes on for weeks.
struct WidePoster: View {
    let label: String
    let title: String
    let detail: String
    let poster: Poster
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Spacer(minLength: Spacing.huge)
                Text(label.uppercased()).role(.label)
                // So large already that a long word would break before it grew much.
                Text(title).role(.room).lineLimit(2).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                Text(detail).role(.small)
            }
            .multilineTextAlignment(.leading)
            .padding(Spacing.regular)
            .padding(.trailing, typeSize.isAccessibilitySize ? 0 : 96)
            .frame(maxWidth: .infinity, minHeight: 210, maxHeight: .infinity, alignment: .bottomLeading)
            .background { PosterGround(poster: poster, isWide: true, isCovered: typeSize > .xxLarge) }
            .clipShape(.rect(cornerRadius: Radius.poster))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(label). \(detail)")
        .accessibilityAddTraits(.isButton)
    }
}
