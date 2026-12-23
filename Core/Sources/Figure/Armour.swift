import Core

/// The plates of the figure. A body of forged steel, built like a well trained person, with every working muscle a plate of its own.
public enum Armour {
    /// The surface of one piece. The right side is the left side in a mirror.
    public static func mesh(_ part: Part, isFist: Bool = false) -> Mesh {
        switch part {
        case .pelvis: Mesh(pelvis)
        case .waist: Mesh(waist)
        case .chest: Mesh(chest)
        case .neck: Mesh(neck)
        case .head: Mesh(head)
        case .upperArm(let side): sided(upperArm, side)
        case .forearm(let side): sided(forearm, side)
        case .hand(let side): sided(isFist ? fist : palm, side)
        case .thigh(let side): sided(thigh, side)
        case .shank(let side): sided(shank, side)
        case .foot(let side): sided(foot, side)
        case .toes(let side): sided(toes, side)
        }
    }

    private static func sided(_ draft: Mesh.Draft, _ side: Side) -> Mesh {
        guard side == .right else { return Mesh(draft) }
        var mirrored = draft.moved(\.mirrored)
        mirrored.faces = mirrored.faces.map { ($0.a, $0.c, $0.b, $0.zone) }
        return Mesh(mirrored)
    }

    /// Degrees away from the front, 0 to 180, whichever side.
    private static func fromFront(_ angle: Double) -> Double { angle > 180 ? 360 - angle : angle }

    // MARK: Trunk

    private static let pelvis: Mesh.Draft = {
        let shell = Shell(
            rings: [
                .init(-0.075, 0.075, 0.05, 0.06, z: -0.005), .init(-0.06, 0.128, 0.078, 0.095, z: -0.004), .init(-0.02, 0.166, 0.098, 0.122, z: -0.004, square: 2.6),
                .init(0.04, 0.160, 0.095, 0.108, square: 2.6), .init(0.10, 0.142, 0.092, 0.088, square: 2.6), .init(0.118, 0.12, 0.075, 0.07),
            ],
            cuts: [40, 100, 180, 260, 320], levels: [0.065],
            zone: { angle, y in
                let away = fromFront(angle)
                if away > 100 { return y < 0.065 ? .muscle(.glutes) : .plate }
                return away > 40 && y < 0.065 ? .muscle(.hipFlexors) : .plate
            })
        return shell.draft(around: 48)
    }()

    private static let waist: Mesh.Draft = {
        let shell = Shell(
            rings: [
                .init(-0.018, 0.115, 0.075, 0.065), .init(0.0, 0.139, 0.092, 0.082, square: 2.5), .init(0.06, 0.134, 0.090, 0.078, square: 2.5),
                .init(0.13, 0.145, 0.098, 0.086, square: 2.5), .init(0.148, 0.12, 0.08, 0.07),
            ],
            cuts: [0, 42, 135, 180, 225, 318], levels: [0.06],
            zone: { angle, y in
                let away = fromFront(angle)
                return away < 42 ? .muscle(.abs) : away < 135 ? .muscle(.obliques) : .muscle(.lowerBack)
            })
        return shell.draft(around: 48)
    }()

    private static let chest: Mesh.Draft = {
        let shell = Shell(
            rings: [
                .init(-0.015, 0.125, 0.085, 0.078), .init(0.0, 0.147, 0.102, 0.090, square: 2.5), .init(0.08, 0.166, 0.118, 0.104, square: 2.6),
                .init(0.17, 0.182, 0.130, 0.116, square: 2.7), .init(0.235, 0.182, 0.118, 0.112, square: 2.7), .init(0.28, 0.150, 0.088, 0.092, square: 2.5),
                .init(0.31, 0.092, 0.06, 0.07), .init(0.322, 0.06, 0.045, 0.055),
            ],
            cuts: [0, 38, 80, 130, 180, 230, 280, 322], levels: [0.10, 0.262],
            zone: { angle, y in
                let away = fromFront(angle)
                if y > 0.262 { return away > 80 ? .muscle(.back) : .plate }
                if away < 80 { return y > 0.10 ? .muscle(.chest) : away < 38 ? .muscle(.abs) : .muscle(.obliques) }
                return away < 130 ? .plate : .muscle(.back)
            })
        return shell.draft(around: 52)
    }()

    private static let neck: Mesh.Draft = Shell(
        rings: [.init(-0.02, 0.058, 0.055, 0.058), .init(0.03, 0.050, 0.050, 0.052), .init(0.09, 0.050, 0.050, 0.052), .init(0.11, 0.04, 0.04, 0.04)],
        zone: { _, _ in .bearing }
    ).draft(around: 24)

    private static let head: Mesh.Draft = Shell(
        rings: [
            .init(-0.018, 0.030, 0.030, 0.026, z: 0.050), .init(-0.010, 0.044, 0.044, 0.050, z: 0.040), .init(0.03, 0.064, 0.070, 0.080, z: 0.022), .init(0.08, 0.075, 0.082, 0.096, z: 0.012, square: 2.3),
            .init(0.14, 0.078, 0.086, 0.100, z: 0.006, square: 2.2), .init(0.19, 0.070, 0.078, 0.090, z: 0.002, square: 2.1), .init(0.22, 0.050, 0.056, 0.064, square: 2.0),
            .init(0.234, 0.026, 0.030, 0.034, square: 2.0), .init(0.238, 0.010, 0.012, 0.012, square: 2.0),
        ],
        cuts: [58, 302], levels: [0.092, 0.118],
        zone: { angle, y in fromFront(angle) < 58 && y > 0.092 && y < 0.118 ? .visor : .plate }
    ).draft(around: 40, along: 0.013)

    // MARK: Arms

    private static let upperArm: Mesh.Draft = {
        let shell = Shell(
            rings: [
                .init(0.052, 0.022, 0.026), .init(0.044, 0.044, 0.048), .init(0.015, 0.062, 0.062, x: 0.003), .init(-0.04, 0.062, 0.062, x: 0.004), .init(-0.10, 0.050, 0.054, 0.052),
                .init(-0.17, 0.047, 0.054, 0.052), .init(-0.24, 0.040, 0.043, 0.043), .init(-0.275, 0.034, 0.036, 0.036), .init(-0.288, 0.022, 0.024, 0.024),
            ],
            cuts: [90, 270], levels: [-0.095],
            zone: { angle, y in y > -0.095 ? .muscle(.shoulders) : fromFront(angle) < 90 ? .muscle(.biceps) : .muscle(.triceps) })
        return shell.draft(around: 32)
    }()

    private static let forearm: Mesh.Draft = {
        var draft = Mesh.Draft.ball(0.041)
        draft.add(Shell(
            rings: [
                .init(-0.018, 0.026, 0.026), .init(-0.03, 0.040, 0.041), .init(-0.075, 0.044, 0.046), .init(-0.15, 0.036, 0.038), .init(-0.22, 0.028, 0.030), .init(-0.243, 0.026, 0.028), .init(-0.25, 0.018, 0.02),
            ],
            levels: [-0.175], zone: { _, y in y > -0.175 ? .muscle(.forearms) : .plate }
        ).draft(around: 28))
        return draft
    }()

    /// The palm faces the body and the thumb points forward.
    private static let palm: Mesh.Draft = {
        var draft = Mesh.Draft.ball(0.027)
        draft.add(Shell(
            rings: [
                .init(-0.182, 0.006, 0.020, 0.024), .init(-0.176, 0.009, 0.030, 0.034), .init(-0.14, 0.012, 0.038, 0.040), .init(-0.10, 0.014, 0.042, 0.042), .init(-0.05, 0.017, 0.040, 0.040), .init(-0.02, 0.018, 0.028, 0.028), .init(-0.012, 0.012, 0.018),
            ], levels: [-0.10]
        ).draft(around: 24, along: 0.014))
        let thumb = Shell(rings: [.init(-0.075, 0.006, 0.006), .init(-0.068, 0.010, 0.011), .init(-0.03, 0.012, 0.013), .init(0.0, 0.012, 0.012), .init(0.006, 0.006, 0.006)]).draft(around: 14, along: 0.014)
        let place = Frame(Vec(-0.004, -0.035, 0.030), Rotation(-38, about: .left))
        draft.add(thumb.moved { place($0) })
        return draft
    }()

    private static let fist: Mesh.Draft = {
        var draft = Mesh.Draft.ball(0.027)
        draft.add(Shell(
            rings: [
                .init(-0.128, 0.018, 0.030, 0.030), .init(-0.120, 0.028, 0.039, 0.039, square: 3), .init(-0.09, 0.031, 0.042, 0.042, square: 3), .init(-0.055, 0.026, 0.040, 0.040, square: 3), .init(-0.02, 0.018, 0.028, 0.028), .init(-0.012, 0.012, 0.018),
            ], levels: [-0.088]
        ).draft(around: 24, along: 0.012))
        return draft
    }()

    // MARK: Legs

    private static let thigh: Mesh.Draft = {
        let shell = Shell(
            rings: [
                .init(0.055, 0.030, 0.034), .init(0.045, 0.058, 0.060), .init(0.0, 0.082, 0.086, 0.090, x: 0.004), .init(-0.07, 0.086, 0.094, 0.090, x: 0.004, square: 2.3), .init(-0.17, 0.080, 0.092, 0.084, x: 0.002, z: 0.003, square: 2.3),
                .init(-0.28, 0.066, 0.076, 0.068, z: 0.003), .init(-0.355, 0.055, 0.060, 0.054), .init(-0.40, 0.045, 0.046, 0.044), .init(-0.415, 0.028, 0.03, 0.03),
            ],
            cuts: [62, 118, 242, 298], levels: [-0.035, -0.33],
            zone: { angle, y in
                if y < -0.33 { return .plate }
                switch angle {
                case ..<62, 298...: return .muscle(.quads)
                case ..<118: return .plate
                case ..<242: return y > -0.035 ? .muscle(.glutes) : .muscle(.hamstrings)
                default: return .muscle(.adductors)
                }
            })
        return shell.draft(around: 40)
    }()

    private static let shank: Mesh.Draft = {
        var draft = Mesh.Draft.ball(0.053)
        draft.add(Shell(
            rings: [
                .init(-0.022, 0.034, 0.036, 0.034), .init(-0.036, 0.050, 0.052, 0.050), .init(-0.10, 0.056, 0.050, 0.068, z: -0.002), .init(-0.16, 0.054, 0.048, 0.066, z: -0.002), .init(-0.24, 0.044, 0.042, 0.050),
                .init(-0.33, 0.034, 0.036, 0.036), .init(-0.385, 0.032, 0.034, 0.034), .init(-0.398, 0.02, 0.022, 0.022),
            ],
            cuts: [12, 72, 112, 248, 300], levels: [-0.29],
            zone: { angle, y in
                guard y > -0.29 else { return .plate }
                return switch angle {
                case 12..<72: .muscle(.shins)
                case 112..<248: .muscle(.calves)
                default: .plate
                }
            }
        ).draft(around: 36))
        // The kneecap, so the way the knee points can always be read.
        let cap = Shell(rings: [.init(-0.034, 0.014, 0.010, 0.010), .init(-0.028, 0.026, 0.016, 0.012), .init(0.0, 0.032, 0.020, 0.012), .init(0.028, 0.026, 0.016, 0.012), .init(0.034, 0.014, 0.010, 0.010)]).draft(around: 20, along: 0.01)
        draft.add(cap.moved { $0 + Vec(0, 0.004, 0.048) })
        return draft
    }()

    /// Along the foot, so it is built standing up and then laid down.
    private static func laid(_ rings: [Shell.Ring], levels: [Double] = [], around: Int = 28) -> Mesh.Draft {
        // In the shell, y runs to the toes and the front looks up.
        Shell(rings: rings, levels: levels).draft(around: around, along: 0.014).moved { Vec(-$0.x, $0.z, $0.y) }
    }

    private static let foot: Mesh.Draft = {
        var draft = Mesh.Draft.ball(0.040)
        draft.add(laid(
            [
                .init(-0.062, 0.018, 0.022, 0.020, z: -0.052, square: 2.6), .init(-0.055, 0.028, 0.034, 0.028, z: -0.052, square: 2.8), .init(-0.02, 0.034, 0.052, 0.030, z: -0.050, square: 2.8), .init(0.03, 0.037, 0.046, 0.030, z: -0.050, square: 2.8),
                .init(0.08, 0.043, 0.026, 0.028, z: -0.052, square: 3), .init(0.122, 0.047, 0.012, 0.026, z: -0.054, square: 3), .init(0.130, 0.045, 0.008, 0.026, z: -0.054, square: 3),
            ], levels: [0.055]))
        return draft
    }()

    private static let toes: Mesh.Draft = laid([
        .init(0.0, 0.045, 0.014, 0.020, z: 0.020, square: 3), .init(0.006, 0.046, 0.014, 0.020, z: 0.020, square: 3), .init(0.045, 0.043, 0.009, 0.016, z: 0.016, square: 2.8), .init(0.064, 0.032, 0.006, 0.012, z: 0.013, square: 2.4), .init(0.070, 0.018, 0.004, 0.008, z: 0.011),
    ])
}
