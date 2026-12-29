import AppLogic
import Core
import SwiftUI

/// The five rooms of the app and the bar that leads to them. The bar is Apple's own, so it looks and moves as on every iPhone.
struct RoomsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: Binding { model.room ?? .today } set: { model.enter($0) }) {
            Tab(Room.today.title, systemImage: Room.today.symbol, value: Room.today) { HomeView().modifier(Covered()) }
            Tab(Room.train.title, systemImage: Room.train.symbol, value: Room.train) { TrainRoom().modifier(Covered()) }
            Tab(Room.body.title, systemImage: Room.body.symbol, value: Room.body) { BodyRoom().modifier(Covered()) }
            Tab(Room.progress.title, systemImage: Room.progress.symbol, value: Room.progress) { ProgressScreen().modifier(Covered()) }
            Tab(Room.calm.title, systemImage: Room.calm.symbol, value: Room.calm) { CalmDoor().modifier(Covered()) }
        }
        // The other rooms are worked out while the user looks at this one, so each of them opens at once.
        .task(id: model.state?.record) { await model.getReady() }
        // The figure is built once everything here has come to rest.
        .task(id: phase) {
            guard phase == .active, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            await model.getReady()
            await FigureStage.buildEarly()
        }
    }
}

/// While a page lies over the room, VoiceOver finds only that page. Said inside each room, because Apple's bar does not hand it on.
private struct Covered: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View { content.accessibilityHidden(model.isRoomCovered) }
}

/// The frame of a room: its name, and what is in it.
struct RoomPage<Content: View, Ground: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @ViewBuilder var ground: Ground

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.regular) {
                RoomTitle(title: title)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.regular)
            .padding(.bottom, Spacing.large)
        }
        .scrollBounceBehavior(.always)
        .modifier(ClockShade())
        .background { ground.ignoresSafeArea().accessibilityHidden(true) }
    }
}

/// Keeps the clock readable: once a page has moved, what runs under it sinks into the ground.
struct ClockShade: ViewModifier {
    /// Of the bar with the clock, for a page that begins under it.
    var height: CGFloat = 0
    @State private var isMoved = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 12 } action: { _, now in isMoved = now }
            .overlay(alignment: .top) {
                Color.clear.frame(height: height + Spacing.medium)
                    .background {
                        let ground = ColorToken.ground.color
                        LinearGradient(stops: [.init(color: ground, location: 0), .init(color: ground.opacity(0.96), location: 0.7), .init(color: ground.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea(edges: .top)
                    }
                    .opacity(isMoved ? 1 : 0)
                    .animated(.turn, value: isMoved)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

struct RoomTitle: View {
    let title: String

    var body: some View {
        Text(title).role(.room).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
    }
}

/// A heading between the parts of a room.
struct RoomHeading: View {
    let title: String

    var body: some View { Text(title).role(.heading).padding(.top, Spacing.small).accessibilityAddTraits(.isHeader) }
}

/// Short answers in one line that moves sideways. The chosen one is the lightest thing in it, and has a mark.
struct FilterLine<Item: Hashable & Identifiable>: View {
    let all: [Item]
    let chosen: Item
    let title: (Item) -> String
    let choose: (Item) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Spacing.small) {
                ForEach(all) { item in
                    let isOn = item == chosen
                    Button {
                        HapticPlayer.shared.play(.tap)
                        choose(item)
                    } label: {
                        HStack(spacing: Spacing.tight) {
                            if isOn { Image(systemName: "checkmark").font(TypeRole.small.font) }
                            Text(title(item)).font(TypeRole.bodyStrong.font)
                        }
                        .foregroundStyle((isOn ? ColorToken.ground : .text).color)
                        .padding(.horizontal, Spacing.regular)
                        .frame(minHeight: Spacing.tapTarget)
                        .background((isOn ? ColorToken.text : .raised).color, in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityLabel(title(item))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, Spacing.regular)
        }
        .scrollIndicators(.hidden)
        // From edge to edge, so it is seen that it goes on.
        .padding(.horizontal, -Spacing.regular)
        .animated(.strike, value: chosen)
    }
}

/// A round button in a room that is a picture.
struct RoundButton: View {
    let symbol: String
    let name: String
    var size = Spacing.tapTarget
    let action: () -> Void

    var body: some View {
        Button {
            HapticPlayer.shared.play(.tap)
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(ColorToken.text.color)
                .frame(width: size, height: size)
                .background(ColorToken.text.color.opacity(0.13), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressedStyle())
        .accessibilityLabel(name)
    }
}
