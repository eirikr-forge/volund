import Foundation

/// The quiet stretches after a session, or on a gentle day. There is nothing to decide: what worked is stretched, the hips and
/// the calves first when their turn has come, and the same set never comes twice in a row.
struct Stretching {
    /// The stretches take about four minutes. A minute of slow breathing follows them.
    static let sidedCount = 3
    /// Of what takes the place of the last stretch when a deep knee is too much.
    static let easyReps = 6
    /// The hips and the calves carry the jump, and sitting shortens them.
    static let firstWhenDue: Set<Muscle> = [.calves, .hipFlexors, .glutes]

    let library: ExerciseLibrary
    let clock: SessionClock
    let availability: Availability
    let record: TrainingRecord

    func items(after session: Session?, random: inout SeededRandom) -> [WorkItem] {
        let allowed = library.exercises.filter { $0.isStretch && availability.allows($0) }
        let last = Set(record.lastStretches ?? [])
        let work = session?.musclesWorked(library: library) ?? [:]
        let scores = allowed.reduce(into: [String: Double]()) { scores, stretch in
            var score = stretch.muscles.primary.reduce(0) { $0 + work[$1, default: 0] } + stretch.muscles.secondary.reduce(0) { $0 + work[$1, default: 0] } / 2
            if !last.contains(stretch.id), !Stretching.firstWhenDue.isDisjoint(with: stretch.muscles.primary) { score += 6 }
            if last.contains(stretch.id) { score -= 3 }
            scores[stretch.id] = score
        }
        let sided = random.shuffled(allowed.filter { $0.sides == 2 }).enumerated()
            .sorted { (scores[$0.element.id]!, $1.offset) > (scores[$1.element.id]!, $0.offset) }.map(\.element)
        var chosen = Array(sided.prefix(Stretching.sidedCount))
        // It ends on the floor with both sides at once, ready for the slow breathing.
        // Where a deep knee is too much today, something easy on the floor takes its place.
        let closing = allowed.first { $0.sides == 1 }
            ?? library.exercises.first { $0.track == .mobility && $0.sides == 1 && $0.level == 1 && $0.equipment == [.none] && availability.allows($0) }
        if last == Set((chosen + [closing].compactMap { $0 }).map(\.id)), sided.count > Stretching.sidedCount {
            chosen[Stretching.sidedCount - 1] = sided[Stretching.sidedCount]
        }
        guard chosen.count == Stretching.sidedCount else { return [] }
        // From standing down to the floor, in the order of the library, so nobody gets up and down again.
        let order = Dictionary(uniqueKeysWithValues: library.exercises.enumerated().map { ($0.element.id, $0.offset) })
        return (chosen.sorted { order[$0.id]! < order[$1.id]! } + [closing].compactMap { $0 }).map(item)
    }

    private func item(_ exercise: Exercise) -> WorkItem {
        WorkItem(
            exerciseID: exercise.id, track: exercise.track,
            dose: Dose(sets: 1, amount: exercise.isStretch ? exercise.defaultDose.amount : min(exercise.defaultDose.amount, Stretching.easyReps), unit: exercise.defaultDose.unit),
            tempo: exercise.tempo, sides: exercise.sides, restSeconds: 0, slot: nil, isFullDose: true, swap: nil, reasons: [], performed: [])
    }
}

extension Engine {
    /// Four quiet stretches for what worked, or for a gentle day when there was no session. They come as a small session of their own, so
    /// the player can run them, but they are never kept as one. Nil when today's limits leave too little.
    public func stretches(for record: TrainingRecord, after session: Session?, day: LocalDay, now: Date, id: UUID = UUID()) -> Session? {
        var random = SeededRandom(seed: UInt64(bitPattern: Int64(day.serial)) &+ 7)
        let checkIn = session?.postCheckIn ?? session?.preCheckIn
        let availability = availability(state(for: record, today: checkIn, day: day, now: now), record: record)
        let items = Stretching(library: library, clock: clock, availability: availability, record: record).items(after: session, random: &random)
        guard !items.isEmpty else { return nil }
        let blocks = [Block(kind: .mobility, items: items)]
        return Session(
            id: id, date: now, day: day, length: .minimum, style: .mobilityOnly, blocks: blocks, preCheckIn: checkIn ?? CheckIn(painByRegion: [:]),
            plannedSeconds: clock.seconds(blocks), limits: availability.limits)
    }
}
