import Core
import Foundation

/// The one thing to remember of a session. It is chosen by what means most: better than last time, then something new, then the
/// hardest exercise. Warm-up, mobility and drills are named only when there was nothing else.
struct Deed {
    private let today: [Work]
    /// The sessions before it, newest first.
    private let before: [[Work]]

    /// What was done of one exercise in one session.
    private struct Work {
        let exercise: Exercise
        let rank: Int
        let dose: Dose
        let sides: Int
        /// Each set that was done. The same exercise can be counted in another way elsewhere in the session; that part is left out.
        var sets: [Int]
        var best: Int { sets.max() ?? 0 }
        var name: String { PlayerWords.parts(of: exercise.name).title }
        var eachSide: String { sides == 2 ? " on each side" : "" }
    }

    init(_ session: Session, history: [Session], library: ExerciseLibrary) {
        today = Deed.works(in: session, library)
        before = history.filter { $0.id != session.id && $0.date <= session.date }.sorted { $0.date > $1.date }.map { Deed.works(in: $0, library) }
    }

    private static func works(in session: Session, _ library: ExerciseLibrary) -> [Work] {
        var works: [Work] = []
        for block in session.blocks {
            for item in block.items {
                let sets = item.performed.map(\.amount).filter { $0 > 0 }
                guard !sets.isEmpty, let exercise = library[item.exerciseID] else { continue }
                let rank = rank(of: exercise, in: block.kind)
                if let place = works.firstIndex(where: { $0.exercise.id == exercise.id && $0.rank == rank }) {
                    if works[place].dose.unit == item.dose.unit { works[place].sets += sets }
                } else {
                    works.append(Work(exercise: exercise, rank: rank, dose: item.dose, sides: item.sides, sets: sets))
                }
            }
        }
        return works
    }

    /// 0 is what makes the body stronger, 1 is balance, stamina and rope, 2 is what prepares for the work.
    private static func rank(of exercise: Exercise, in block: Block.Kind) -> Int {
        if block == .warmUp || block == .mobility { return 2 }
        return switch exercise.track {
        case .strength, .knees, .bounce: 0
        case .coreBalance, .conditioning: 1
        // The easiest rope exercises are drills for the hands.
        case .rope: exercise.level > 1 ? 1 : 2
        case .mobility: 2
        }
    }

    /// The strongest first: by kind, then by level, then by the number of sets, then as they came.
    private func hardest(_ works: [Work]) -> Work? {
        works.enumerated().min { a, b in
            (a.element.rank, -a.element.exercise.level, -a.element.sets.count, a.offset) < (b.element.rank, -b.element.exercise.level, -b.element.sets.count, b.offset)
        }?.element
    }

    /// Nil when nothing was done.
    var words: String? {
        let better = today.filter { $0.rank < 2 && gain(of: $0) != nil }
        if let work = hardest(better), let gain = gain(of: work) { return "\(work.name): \(gain) than last time" }
        // On the first day everything is new, so that says nothing.
        let new = today.filter { work in work.rank == 0 && !before.isEmpty && !before.joined().contains { $0.exercise.id == work.exercise.id } }
        // By its full name: an easier form of it may well have been done before.
        if let work = hardest(new) { return "For the first time: \(work.exercise.name), \(Deed.amount(work.sets.reduce(0, +), work.dose.unit))\(work.eachSide)" }
        return hardest(today).map { "\(Deed.amount($0.sets.reduce(0, +), $0.dose.unit)) of \($0.name)\($0.eachSide)" }
    }

    /// "10 reps a set, 2 more", or "3 sets, 1 more" when each set was as good as last time.
    private func gain(of work: Work) -> String? {
        guard let last = before.lazy.compactMap({ $0.first { $0.exercise.id == work.exercise.id && $0.rank < 2 } }).first, last.dose.unit == work.dose.unit else { return nil }
        if work.best > last.best { return "\(Deed.amount(work.best, work.dose.unit)) in a set, \(work.best - last.best) more" }
        if work.best == last.best, work.sets.count > last.sets.count, work.sets.reduce(0, +) > last.sets.reduce(0, +) {
            return "\(work.sets.count) sets, \(work.sets.count - last.sets.count) more"
        }
        return nil
    }

    private static func amount(_ amount: Int, _ unit: Dose.Unit) -> String {
        func count(_ number: Int, _ unit: String) -> String { "\(number) \(unit)" + (number == 1 ? "" : "s") }
        switch unit {
        case .reps: return count(amount, "rep")
        case .footContacts: return count(amount, "landing")
        case .seconds:
            if amount < 120 { return count(amount, "second") }
            return count(amount / 60, "minute") + (amount % 60 == 0 ? "" : " " + count(amount % 60, "second"))
        }
    }
}
