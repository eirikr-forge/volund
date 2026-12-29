import AppLogic
import Core
import SwiftUI
import UIKit

/// The pictures of the exercises, read, unpacked and given the clothes of the day away from the screen, and kept while they are in use.
@MainActor @Observable
final class PosterShelf {
    static let shared = PosterShelf()
    private var pictures: [String: CGImage] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var asked: Set<String> = []
    private static let most = 48

    /// One picture for each trainer, and one for each of their kits.
    static func name(_ exerciseID: String, _ skin: FigureSkin) -> String { Poster.file(exerciseID, skin) + "@" + ThemeInUse.shared.kit(for: skin).name }

    func picture(_ exerciseID: String, _ skin: FigureSkin) -> CGImage? { pictures[Self.name(exerciseID, skin)] }

    func fetch(_ exerciseID: String, _ skin: FigureSkin) async {
        let (name, file, kit) = (Self.name(exerciseID, skin), Poster.file(exerciseID, skin), ThemeInUse.shared.kit(for: skin))
        guard pictures[name] == nil, asked.insert(name).inserted else { return }
        let picture = await Task.detached(priority: .userInitiated) { PosterShelf.dyed(file, kit) }.value
        asked.remove(name)
        guard let picture else { return }
        pictures[name] = picture
        order.append(name)
        if order.count > Self.most { pictures[order.removeFirst()] = nil }
    }

    private nonisolated static func dyed(_ file: String, _ kit: Kit) -> CGImage? {
        guard var figure = Spots(file) else { return nil }
        if let cloth = Spots(file + Poster.cloth) { Dye.change(&figure.bytes, cloth: cloth.bytes, to: kit) }
        return figure.picture
    }

    /// A picture as plain numbers: four bytes for each spot.
    private struct Spots {
        let width, height: Int
        var bytes: [UInt8]

        init?(_ file: String) {
            guard let url = Bundle.main.url(forResource: file, withExtension: "webp"), let data = try? Data(contentsOf: url), let read = UIImage(data: data)?.cgImage else { return nil }
            (width, height) = (read.width, read.height)
            bytes = Array(repeating: 0, count: width * height * 4)
            guard let sheet = context(&bytes) else { return nil }
            sheet.draw(read, in: CGRect(x: 0, y: 0, width: width, height: height))
        }

        var picture: CGImage? {
            var copy = bytes
            return context(&copy)?.makeImage()
        }

        private func context(_ room: UnsafeMutableRawPointer) -> CGContext? {
            guard let colors = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGContext(
                data: room, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colors, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }
}

/// The figure in one exercise, standing free. It fades in once it has been read, and says nothing itself.
struct PosterFigure: View {
    let exerciseID: String
    /// The room it has. A tall picture takes the height, and one that lies takes the width.
    let height: CGFloat
    let width: CGFloat
    var alignment = Alignment.bottom
    /// Who it is. Without one it is the trainer of the day.
    var skin: FigureSkin?

    var body: some View {
        let skin = skin ?? SkinInUse.skin
        let picture = PosterShelf.shared.picture(exerciseID, skin)
        ZStack {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().scaledToFit().frame(width: width, height: height, alignment: alignment).transition(.opacity)
            }
        }
        .frame(width: width, height: height)
        .animated(.turn, value: picture != nil)
        .task(id: PosterShelf.name(exerciseID, skin)) { await PosterShelf.shared.fetch(exerciseID, skin) }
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
        PosterButton(title: title, value: detail, poster: poster, height: height, action: action) {
            Text(title).role(.tile).lineLimit(typeSize.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.8)
            Text(detail).role(.small)
        }
    }
}

/// As wide as the page, for the one thing that goes on for weeks.
struct WidePoster: View {
    let label: String
    let title: String
    let detail: String
    let poster: Poster
    let action: () -> Void

    var body: some View {
        PosterButton(title: title, value: "\(label). \(detail)", poster: poster, height: 210, isWide: true, action: action) {
            Text(label.uppercased()).role(.label).padding(.bottom, Spacing.tight)
            // So large already that a long word would break before it grew much.
            Text(title).role(.room).lineLimit(2).minimumScaleFactor(0.6).dynamicTypeSize(...DynamicTypeSize.accessibility1).padding(.bottom, Spacing.tight)
            Text(detail).role(.small)
        }
    }
}

/// A picture to press, with its words at the foot.
private struct PosterButton<Words: View>: View {
    let title: String
    let value: String
    let poster: Poster
    let height: CGFloat
    var isWide = false
    let action: () -> Void
    @ViewBuilder let words: Words
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: Spacing.huge)
                words
            }
            .multilineTextAlignment(.leading)
            .padding(isWide ? Spacing.regular : Spacing.medium)
            // The figure stands there.
            .padding(.trailing, isWide && !typeSize.isAccessibilitySize ? 96 : 0)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity, alignment: .bottomLeading)
            .background { PosterGround(poster: poster, isWide: isWide, isCovered: typeSize > .xxLarge) }
            .clipShape(.rect(cornerRadius: Radius.poster))
            .contentShape(.rect)
        }
        .buttonStyle(PressedStyle())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
    }
}
