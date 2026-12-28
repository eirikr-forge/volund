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
    }

    public var name: String
    public var shape: Shape
    public var frame: Frame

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

    public var mirrored: Prop {
        var mirrored = self
        mirrored.frame = frame.mirrored
        return mirrored
    }
}
