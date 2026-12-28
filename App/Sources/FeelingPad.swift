import AppLogic
import Core
import SwiftUI

/// How the session felt, in one tap: five bars of iron, from one that sags to one that springs up.
struct FeelingPad: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let session: Session.ID

    var body: some View {
        let value = model.state?.record.sessions.first { $0.id == session }?.feeling
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        Card {
            layout {
                Text("How was the session?").role(.bodyStrong).frame(maxWidth: .infinity, alignment: .leading)
                Text(value?.title ?? "One tap, if you like").role(.small, .textQuiet).contentTransition(.opacity)
            }
            HStack(spacing: Spacing.small) {
                ForEach(Feeling.allCases, id: \.self) { feeling in
                    let isOn = value == feeling
                    Button {
                        HapticPlayer.shared.play(.tap)
                        model.feel(feeling, about: session)
                    } label: {
                        BentBar(bend: Double(feeling.rawValue - 3) / 2)
                            .stroke((isOn ? ColorToken.onAction : .text).color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .frame(width: 32, height: 18)
                            .frame(maxWidth: .infinity, minHeight: Spacing.tapTarget + Spacing.small)
                            .background((isOn ? ColorToken.action : .raised).color, in: .rect(cornerRadius: Radius.small))
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressedStyle())
                    .accessibilityLabel(feeling.title)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .animated(.strike, value: value)
    }
}

/// A bar held in the middle: at -1 its ends hang down, at 0 it is straight, at 1 its ends reach up.
private struct BentBar: Shape {
    let bend: Double

    func path(in rect: CGRect) -> Path {
        Path { path in
            let reach = Double(rect.height) / 2 * bend
            path.move(to: CGPoint(x: rect.minX, y: rect.midY - reach))
            // A curve pulls only halfway to its control point, so its middle lands as far below as the ends are above.
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY - reach), control: CGPoint(x: rect.midX, y: rect.midY + 3 * reach))
        }
    }
}
