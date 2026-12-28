/// How long things take. The generator plans with it and the player must run to it.
public struct SessionClock: Sendable {
    let config: EngineConfig.Clock

    /// The move into an exercise, and the change from one side to the other.
    public var transitionSeconds: Double { config.transitionSeconds }
    public var sideSwitchSeconds: Double { config.sideSwitchSeconds }
    var coreRest: Double { config.coreRest }
    var sameMuscleRest: Double { config.sameMuscleRest }
    var shortestChange: Double { config.shortestChange }

    /// Work in one set, both sides included, with the time to change sides.
    public func setSeconds(_ dose: Dose, tempo: Tempo, sides: Int) -> Double {
        let perUnit = dose.unit == .seconds ? 1 : tempo.secondsPerRep
        return Double(dose.amount) * perUnit * Double(sides) + Double(sides - 1) * config.sideSwitchSeconds
    }

    /// One exercise by itself, from its first rep to its last, rests between sets included. The move to the next exercise is
    /// its rest after the last set.
    public func seconds(_ item: WorkItem) -> Double {
        Double(item.dose.sets) * setSeconds(item.dose, tempo: item.tempo, sides: item.sides)
            + Double(max(0, item.dose.sets - 1)) * item.restSeconds
    }

    /// Exercises plus the transition into each one. Rounds of intervals run on without transitions, so only the first
    /// one has a transition into it.
    public func seconds(_ block: Block) -> Double {
        if let timing = block.interval {
            return timing.seconds(stations: block.items.count) + (timing.round == 1 ? config.transitionSeconds : 0)
        }
        guard block.items.contains(where: { $0.pairing != nil }) else {
            return block.items.reduce(0) { $0 + seconds($1) + config.transitionSeconds }
        }
        var last: Int?
        return block.setOrder.reduce(0) { sum, place in
            defer { last = place.item }
            let item = block.items[place.item]
            return sum + pause(into: place.item, after: last, in: block).seconds + setSeconds(item.dose, tempo: item.tempo, sides: item.sides)
        }
    }

    /// What comes before a set: a rest between the sets of one exercise or of a pair, or the move into something new.
    public func pause(into next: Int, after last: Int?, in block: Block) -> (isRest: Bool, seconds: Double) {
        guard let last else { return (false, config.transitionSeconds) }
        let item = block.items[next]
        if last == next { return (true, item.pairing?.restAlone ?? item.restSeconds) }
        return block.isPair(last, next) ? (true, item.restSeconds) : (false, config.transitionSeconds)
    }

    /// The whole session. The first exercise needs no transition.
    public func seconds(_ blocks: [Block]) -> Double {
        max(0, blocks.reduce(0) { $0 + seconds($1) } - config.transitionSeconds)
    }
}
