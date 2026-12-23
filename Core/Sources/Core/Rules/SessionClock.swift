/// How long things take. The generator plans with it and the player must run to it.
public struct SessionClock: Sendable {
    let config: EngineConfig.Clock

    /// The move into an exercise, and the change from one side to the other.
    public var transitionSeconds: Double { config.transitionSeconds }
    public var sideSwitchSeconds: Double { config.sideSwitchSeconds }

    /// Work in one set, both sides included, with the time to change sides.
    public func setSeconds(_ dose: Dose, tempo: Tempo, sides: Int) -> Double {
        let perUnit = dose.unit == .seconds ? 1 : tempo.secondsPerRep
        return Double(dose.amount) * perUnit * Double(sides) + Double(sides - 1) * config.sideSwitchSeconds
    }

    /// One exercise from its first rep to its last, rests between sets included. The move to the next exercise is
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
        return block.items.reduce(0) { $0 + seconds($1) + config.transitionSeconds }
    }

    /// The whole session. The first exercise needs no transition.
    public func seconds(_ blocks: [Block]) -> Double {
        max(0, blocks.reduce(0) { $0 + seconds($1) } - config.transitionSeconds)
    }
}
