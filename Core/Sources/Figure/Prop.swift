import Core

/// Something the figure uses. It has the same name for the whole exercise, so a screen can keep one object for it.
public struct Prop: Hashable, Sendable {
    public enum Shape: Hashable, Sendable {
        /// Width, height, depth. Its place is the middle of its floor side.
        case box(Vec)
        case cushion(Vec)
        /// A slope that is highest at the back. Its place is the middle of its low edge, and the way down runs along +z.
        case wedge(width: Double, depth: Double, height: Double)
        /// It stands behind or in front of the figure; its place is at the floor.
        case wall
        /// Its bar runs along x.
        case dumbbell
        /// A board on the floor with two handles that far from its middle, each turned out from the line of the body by so many degrees.
        case pushUpBoard(half: Double, turn: Double)
        /// The handle of a rope, along z. Its place is its middle.
        case handle
        /// A round bar along x.
        case bar(Double)
        /// A stretched band from its place along +z, that long.
        case band(Double)
        /// A rope turned round a line along x between two hands that far apart. Its lowest point hangs `depth` below that line.
        case rope(width: Double, depth: Double)
        /// A flat band from its place along +z, that long. Its flat side looks along y.
        case strap(Double, width: Double)
        /// A flat band that lies on the skin round one part of the body. Its frame is that part's own.
        case loop(Girth, arc: ClosedRange<Double>?)
    }

    public var name: String
    public var shape: Shape
    public var frame: Frame
    /// Whose it is, when it is made to measure. Without it both use the same.
    public var build: Skin.Build?

    init(_ name: String, _ shape: Shape, _ place: Vec, _ rotation: Rotation = .none) {
        (self.name, self.shape, frame) = (name, shape, Frame(place, rotation))
    }

    /// A band pulled tight between two points.
    static func band(_ name: String, from a: Vec, to b: Vec) -> Prop {
        let way = b - a
        let along = way.unit(or: .ahead)
        let above = (abs(along.y) < 0.95 ? Vec.up : Vec.ahead).square(to: along).unit()
        return Prop(name, .band(way.length), a, Rotation(y: above, z: along))
    }

    /// A band with a handle, as hands hold it: a bar through the fist, a strap from each end of it past the hand, and the band from where they meet.
    /// So nothing goes through the hand but the bar. `half` is from the middle of the bar to its end, `ahead` leads the straps in front of a
    /// forearm that lies along them.
    static func band(_ name: String, heldAt grip: Vec, along: Vec, half: Double, to post: Vec, meet: Double = 0.20, ahead: Double = 0) -> [Prop] {
        let (across, join) = (along.unit(), grip + (post - grip).unit(or: .ahead) * meet + Vec(0, 0, ahead))
        let ends = [grip + across * (half - 0.008), grip - across * (half - 0.008)]
        let above = (abs(across.z) < 0.95 ? Vec.ahead : .up).square(to: across).unit()
        return [
            .band(name, from: join, to: post), .band(name + " strap", from: ends[0], to: join), .band(name + " lower strap", from: ends[1], to: join),
            Prop(name + " handle", .bar(half * 2), grip, Rotation(y: above, z: across.cross(above))),
        ]
    }

    public var mirrored: Prop {
        var mirrored = self
        mirrored.frame = frame.mirrored
        if case .loop(let girth, let arc) = shape { mirrored.shape = .loop(girth.mirrored, arc: arc.map { (180 - $0.upperBound)...(180 - $0.lowerBound) }) }
        return mirrored
    }
}
