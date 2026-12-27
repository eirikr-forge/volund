import Core
import Figure
import Foundation

/// Where an exercise stands in a session.
public struct ItemPlace: Codable, Hashable, Comparable, Sendable {
    public var block: Int
    public var item: Int

    public init(block: Int, item: Int) { (self.block, self.item) = (block, item) }

    public static func < (a: ItemPlace, b: ItemPlace) -> Bool { (a.block, a.item) < (b.block, b.item) }
}

/// One stretch of a session with one thing to do.
public struct SessionStep: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Before the first exercise.
        case getReady
        /// Into the next exercise.
        case transition
        case work
        /// From the left side to the right.
        case sideSwitch
        /// Between two sets, or between two stations of a round.
        case rest
        /// Between two rounds of intervals.
        case roundRest

        public var isWork: Bool { self == .work }
    }

    public var kind: Kind
    /// The exercise it is about. For every kind of rest, the one that comes next.
    public var place: ItemPlace
    /// Counted from 0. For a rest, the set that comes next.
    public var set: Int
    /// The side worked, or for a rest the side that comes next. Nil for exercises that use both sides at once.
    public var side: Side?
    public var seconds: Double

    public init(kind: Kind, place: ItemPlace, set: Int = 0, side: Side? = nil, seconds: Double) {
        (self.kind, self.place, self.set, self.side, self.seconds) = (kind, place, set, side, seconds)
    }
}

/// Lays a session out in time, second for second as the generator planned it.
public enum SessionScript {
    /// Before the first exercise. It is not part of the planned time: the user is still putting the phone down.
    public static let getReadySeconds = 10.0

    /// - Parameter start: where to begin. The first step is then the way into that exercise.
    public static func steps(for session: Session, clock: SessionClock, from start: (place: ItemPlace, set: Int)? = nil) -> [SessionStep] {
        var steps: [SessionStep] = []
        /// Rests that follow each other are one rest for the user, and what comes next is all that matters.
        func rest(_ kind: SessionStep.Kind, _ place: ItemPlace, set: Int, seconds: Double) {
            let side: Side? = session.blocks[place.block].items[place.item].sides == 2 ? .left : nil
            var step = SessionStep(kind: kind, place: place, set: set, side: side, seconds: seconds)
            if let last = steps.last, !last.kind.isWork {
                step.seconds += last.seconds
                steps.removeLast()
            }
            steps.append(step)
        }

        let places = session.blocks.indices.flatMap { block in
            session.blocks[block].items.indices.map { ItemPlace(block: block, item: $0) }
        }.filter { start == nil || $0 >= start!.place }

        for (index, place) in places.enumerated() {
            let block = session.blocks[place.block]
            let item = block.items[place.item]
            let firstSet = place == start?.place ? start!.set : 0
            let isFirst = index == 0

            if let timing = block.interval {
                if isFirst || (place.item == 0 && timing.round == 1) {
                    rest(isFirst && start == nil ? .getReady : .transition, place, set: 0, seconds: isFirst && start == nil ? getReadySeconds : clock.transitionSeconds)
                }
                steps.append(SessionStep(kind: .work, place: place, seconds: Double(timing.workSeconds)))
                // The rest belongs to whatever comes next. After the last station of all there is nothing to rest for.
                guard index + 1 < places.count else { continue }
                let next = places[index + 1]
                let endsRound = next.block != place.block
                rest(endsRound ? .roundRest : .rest, next, set: 0, seconds: Double(timing.restSeconds + (endsRound ? timing.restAfter : 0)))
                continue
            }

            guard item.dose.sets > firstSet else { continue }
            rest(isFirst && start == nil ? .getReady : .transition, place, set: firstSet, seconds: isFirst && start == nil ? getReadySeconds : clock.transitionSeconds)
            let sides: [Side?] = item.sides == 2 ? [.left, .right] : [nil]
            // A speed test lasts its 30 seconds. The longest run lasts until a miss, or until today's landings are used up.
            let oneSide = block.kind == .ropeTest && session.door == .ropeTest(kind: .speed)
                ? RopeRun.speedSeconds : Double(item.dose.amount) * (item.dose.unit == .seconds ? 1 : item.tempo.secondsPerRep)
            for set in firstSet..<item.dose.sets {
                if set > firstSet { rest(.rest, place, set: set, seconds: item.restSeconds) }
                for (number, side) in sides.enumerated() {
                    if number > 0 { steps.append(SessionStep(kind: .sideSwitch, place: place, set: set, side: side, seconds: clock.sideSwitchSeconds)) }
                    steps.append(SessionStep(kind: .work, place: place, set: set, side: side, seconds: oneSide))
                }
            }
        }
        return steps
    }
}
