import AppLogic
import Core
import SwiftUI

/// The body with the muscles that worked. This is the only place that knows what the body looks like: whoever shows one gives a heat
/// for each muscle and nothing else.
struct MuscleMapView: View {
    /// 0 to 1 for each muscle.
    let heat: [Muscle: Double]
    var faces = MuscleMap.Face.allCases
    private static let plates = BodyFigure().plates

    var body: some View {
        HStack(spacing: Spacing.medium) { ForEach(faces, id: \.self) { body(from: $0) } }
            // Whoever shows it says it in words.
            .accessibilityHidden(true)
    }

    private func body(from face: MuscleMap.Face) -> some View {
        // Made before the drawing starts: SwiftUI may draw on a thread of its own, where the theme cannot be asked.
        let (metal, ground, edge, amber) = (ColorToken.raised.color, ColorToken.surface.color, ColorToken.edge.color, ColorToken.effort.color)
        let (plates, patches) = (Self.plates, MuscleMap.patches(face).map { (heat[$0.muscle] ?? 0, $0.outline) })
        return Canvas { @Sendable context, size in
            let rect = CGRect(origin: .zero, size: size)
            // As small as on a tile, every line that says nothing is left out.
            let isSmall = size.height < 140
            for plate in plates {
                let outline = Path(plate.outline, closed: true, from: BodyFigure.size, in: rect)
                context.fill(outline, with: .color(metal))
                context.stroke(outline, with: .color(edge), lineWidth: isSmall ? 0.4 : 0.75)
            }
            for (warmth, points) in patches {
                let patch = Path(points, closed: true, from: BodyFigure.size, in: rect)
                if warmth > 0 { context.fill(patch, with: .color(amber.opacity(0.35 + 0.65 * warmth))) }
                if !isSmall { context.stroke(patch, with: .color(warmth > 0 ? edge : ground), lineWidth: 0.75) }
            }
        }
        .aspectRatio(BodyFigure.size.width / BodyFigure.size.height, contentMode: .fit)
    }
}
