/// Which core exercises are done in turn, one set of each. The muscles of one rest while the other works, so the
/// same muscles rest longer and the session stays as short.
struct CorePairs {
    let library: ExerciseLibrary
    let clock: SessionClock

    /// The core in the order it is done: pairs side by side, and the work for calves and shins last, so nobody stands on one
    /// leg with tired feet.
    func arranged(_ items: [WorkItem]) -> [WorkItem] {
        guard items.count > 1 else { return items.map(alone) }
        let exercises = items.map { library[$0.exerciseID] }
        var worth = [Int](repeating: 0, count: items.count * items.count)
        for a in items.indices {
            for b in items.indices where b > a {
                guard let one = exercises[a], let other = exercises[b], CorePairs.suit(one, other) else { continue }
                worth[a * items.count + b] = CorePairs.worth(items[a].slot, items[b].slot)
            }
        }
        let partners = CorePairs.best(worth, count: items.count)

        var groups: [(isFeet: Bool, items: [WorkItem])] = []
        for index in items.indices {
            guard let partner = partners[index] else {
                groups.append((exercises[index].map(CorePairs.tiresFeet) ?? false, [alone(items[index])]))
                continue
            }
            guard index < partner else { continue }
            let isFeet = [index, partner].contains { exercises[$0].map(CorePairs.tiresFeet) ?? false }
            groups.append((isFeet, together(items[index], items[partner], number: groups.count + 1)))
        }
        return (groups.filter { !$0.isFeet } + groups.filter(\.isFeet)).flatMap(\.items)
    }

    /// The rest between the two, long enough for the muscles of either.
    func change(_ a: WorkItem, _ b: WorkItem) -> Double {
        guard let one = library[a.exerciseID], let other = library[b.exerciseID], CorePairs.sharesNoMuscle(one, other) else {
            // Only after the user swapped one of them: then the other brings no rest.
            return clock.sameMuscleRest
        }
        let shorter = min(
            clock.setSeconds(a.dose, tempo: a.tempo, sides: a.sides), clock.setSeconds(b.dose, tempo: b.tempo, sides: b.sides))
        return max(clock.shortestChange, ((clock.sameMuscleRest - shorter) / 2).rounded(.up))
    }

    /// Puts the rests right after something in the block has changed. An exercise that lost its partner stands alone.
    func settle(_ block: inout Block) {
        for index in block.items.indices {
            guard let pairing = block.items[index].pairing else { continue }
            if let partner = block.items.indices.first(where: { $0 != index && block.items[$0].pairing?.number == pairing.number }) {
                block.items[index].restSeconds = change(block.items[index], block.items[partner])
            } else {
                block.items[index] = alone(block.items[index])
            }
        }
    }

    private func alone(_ item: WorkItem) -> WorkItem {
        var item = item
        item.pairing = nil
        item.restSeconds = clock.coreRest
        return item
    }

    private func together(_ a: WorkItem, _ b: WorkItem, number: Int) -> [WorkItem] {
        let rest = change(a, b)
        return [a, b].map { item in
            var item = item
            item.pairing = Pairing(number: number, restAlone: clock.sameMuscleRest)
            item.restSeconds = rest
            return item
        }
    }

    // MARK: Who suits whom

    static func sharesNoMuscle(_ a: Exercise, _ b: Exercise) -> Bool { !a.muscles.primary.contains(where: b.muscles.primary.contains) }

    /// Neither may tire what the other needs: its main muscles, the grip, the lower back, or steady feet.
    static func suit(_ a: Exercise, _ b: Exercise) -> Bool {
        func both(_ muscle: Muscle) -> Bool { a.muscles.contains(muscle) && b.muscles.contains(muscle) }
        guard sharesNoMuscle(a, b), !a.hasLandings, !b.hasLandings, !both(.forearms), !both(.lowerBack) else { return false }
        return !(standsOnOneLeg(a) && tiresFeet(b)) && !(standsOnOneLeg(b) && tiresFeet(a))
    }

    static func tiresFeet(_ exercise: Exercise) -> Bool { exercise.muscles.primary.contains { $0 == .calves || $0 == .shins } }

    /// Out in the room, without a wall: lunges and the one-legged hinge. Calf raises have the wall.
    static func standsOnOneLeg(_ exercise: Exercise) -> Bool {
        exercise.unilateral && !exercise.equipment.contains(.wall)
            && (exercise.pattern == .lunge || exercise.pattern == .hinge && exercise.loads[.ankleDorsiflexionDepth] > 0)
    }

    /// Any pair is better than none, and some are the classic ones.
    private static func worth(_ a: CoreSlot?, _ b: CoreSlot?) -> Int {
        switch (a, b) {
        case (.squat, .push), (.push, .squat), (.hinge, .pull), (.pull, .hinge), (.shin, .calf), (.calf, .shin): 10
        case (.squat, .pull), (.pull, .squat), (.hinge, .push), (.push, .hinge): 9
        case (.kneeLunge, .push), (.push, .kneeLunge), (.kneeLunge, .pull), (.pull, .kneeLunge): 8
        default: 7
        }
    }

    /// The best way to pair them all. The best for every group of them is worked out once, from the smallest to the whole.
    private static func best(_ worth: [Int], count: Int) -> [Int?] {
        var value = [Int](repeating: 0, count: 1 << count)
        var choice = [Int](repeating: -1, count: 1 << count)
        for group in 1..<(1 << count) {
            let first = group.trailingZeroBitCount
            let rest = group & (group - 1)
            (value[group], choice[group]) = (value[rest], -1)
            for other in (first + 1)..<max(count, first + 1) where rest >> other & 1 == 1 && worth[first * count + other] > 0 {
                let sum = worth[first * count + other] + value[rest & ~(1 << other)]
                if sum > value[group] { (value[group], choice[group]) = (sum, other) }
            }
        }
        var partners = [Int?](repeating: nil, count: count)
        var group = (1 << count) - 1
        while group != 0 {
            let first = group.trailingZeroBitCount
            group &= group - 1
            guard choice[group | 1 << first] >= 0 else { continue }
            let other = choice[group | 1 << first]
            (partners[first], partners[other]) = (other, first)
            group &= ~(1 << other)
        }
        return partners
    }
}

extension Muscles {
    func contains(_ muscle: Muscle) -> Bool { primary.contains(muscle) || secondary.contains(muscle) }
}
