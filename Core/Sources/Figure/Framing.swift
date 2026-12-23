import Core

/// Where the camera looks so the whole exercise stays in the picture, from the first rep to the last.
public struct Framing: Hashable, Sendable {
    public var centre: Vec
    /// Half the height and width of what has to be seen, in metres.
    public var reach: Double

    public init(_ exerciseID: String, tempo: Tempo) {
        let loop = Motions.loopSeconds(exerciseID, tempo: tempo)
        var low = Vec(repeating: .infinity)
        var high = Vec(repeating: -.infinity)
        let focus = Motions[exerciseID]?.focus
        for index in 0..<24 {
            guard let pose = Motions.stance(exerciseID, tempo: tempo, at: Double(index) / 24 * loop)?.solved() else { continue }
            for part in focus ?? Part.all {
                let frame = pose[part]
                for point in Framing.points(of: part).map({ frame($0) - pose.path }) {
                    low = pointwiseMin(low, point)
                    high = pointwiseMax(high, point)
                }
            }
        }
        guard low.x < high.x else {
            (centre, reach) = (Vec(0, 0.9, 0), 1)
            return
        }
        // The feet and the ground they stand on are always in it.
        low.y = min(low.y, 0)
        centre = (low + high) / 2
        reach = max((high - low).max() / 2 * 1.16, focus == nil ? 0.62 : 0.3)
    }

    private static func points(of part: Part) -> [Vec] {
        switch part {
        case .head: [Vec(0, Body.headUp, 0), Vec(0, 0.1, 0.1), Vec(0, 0.1, -0.1)]
        case .hand: [Vec(0, -Body.hand, 0)]
        case .chest: [Vec(0.2, 0.2, 0), Vec(-0.2, 0.2, 0), Vec(0, 0.2, 0.12), Vec(0, 0.2, -0.12)]
        case .pelvis: [Vec(0, 0, -0.12), Vec(0, 0, 0.1)]
        case .foot: [Vec(0, -Body.ankleHeight, Body.heel)]
        case .toes: [Vec(0, 0, 0.07)]
        default: [.zero]
        }
    }
}
