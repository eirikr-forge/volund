import ContentPolicy
import Foundation
import Testing

@testable import Core

/// Shared by every suite. Rules under test are written out again here on purpose, so a mistake in `Core` cannot
/// also hide in its test.
enum Fixture {
    static let engine = try! Engine.bundled(bannedTerms: ContentPolicy.bannedTerms())
    static let library = engine.library
    static let tables = engine.tables
    static let config = engine.config
    /// A usual week: short on Monday and Thursday, full on Tuesday and Saturday, Friday spare, Sunday gentle.
    static let usualWeek = WeekPlan(
        [
            .monday: DayPlan(.short), .tuesday: DayPlan(.full, .long), .thursday: DayPlan(.short), .saturday: DayPlan(.full, .long),
            .sunday: DayPlan(.gentle),
        ], spare: .friday)
    static let utc = TimeZone(identifier: "UTC")!
    /// Monday 4 January 2027, 08:00 UTC.
    static let start = Date(timeIntervalSince1970: 1_799_049_600)

    static func date(_ days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

    /// The ankle caps, typed in by hand: impact, plantarflexed load, inversion, cutting, dorsiflexion.
    static let ankleTable: [Phase: [LoadKind: Int]] = [
        .protect: [.impact: 0, .anklePlantarflexedLoad: 1, .ankleInversionRisk: 0, .lateralCutting: 0, .ankleDorsiflexionDepth: 2],
        .rebuild: [.impact: 1, .anklePlantarflexedLoad: 2, .ankleInversionRisk: 1, .lateralCutting: 0, .ankleDorsiflexionDepth: 3],
        .reload: [.impact: 2, .anklePlantarflexedLoad: 3, .ankleInversionRisk: 2, .lateralCutting: 1, .ankleDorsiflexionDepth: 3],
        .returnToSport: [.impact: 3, .anklePlantarflexedLoad: 3, .ankleInversionRisk: 3, .lateralCutting: 3, .ankleDorsiflexionDepth: 3],
    ]

    static func region(_ joint: Joint, _ phase: Phase, since: Date = date(-100), cleared: Bool = false) -> InjuryRegion {
        let type = tables.tables.first { $0.group == joint.group }!.injuryType
        return InjuryRegion(joint: joint, injuryType: type, phase: phase, phaseStarted: since, clearedForImpactByClinician: cleared)
    }

    static func record(
        _ regions: [InjuryRegion] = [], equipment: Set<Equipment> = Set(Equipment.allCases), level: Int = 2,
        goals: Set<Track> = [.bounce, .knees], ready: Bool = false
    ) -> TrainingRecord {
        TrainingRecord(
            profile: UserProfile(
                goals: goals, equipment: equipment, startingLevel: level, injuries: InjuryProfile(regions: regions),
                schedule: TrainingSchedule(from: LocalDay(date(-365), in: utc), days: Set(Weekday.allCases))),
            tests: ready ? readinessPasses(on: date(-1)) : [])
    }

    static func readinessPasses(on date: Date) -> [TestResult] {
        Side.allCases.flatMap { side in
            [
                TestResult(kind: .singleLegCalfRaises, side: side, value: 25, pain: 0, date: date),
                TestResult(kind: .singleLegBalanceEyesClosed, side: side, value: 30, pain: 0, date: date),
            ]
        }
    }

    static func checkIn(_ regions: [InjuryRegion], _ pain: Int) -> CheckIn {
        CheckIn(painByRegion: Dictionary(regions.map { ($0.joint, pain) }) { first, _ in first })
    }

    static func request(
        _ length: SessionLength, day: Double = 0, checkIn: CheckIn, seed: UInt64 = 1, style: SessionStyle = .full
    ) -> SessionRequest {
        SessionRequest(length: length, style: style, date: date(day), timeZone: utc, preCheckIn: checkIn, seed: seed, id: UUID())
    }

    /// The session done exactly as asked, with the same pain at every check-in.
    static func done(_ session: Session, pain: Int = 0) -> Session {
        var session = session
        for block in session.blocks.indices {
            for item in session.blocks[block].items.indices {
                let dose = session.blocks[block].items[item].dose
                session.blocks[block].items[item].performed = Array(
                    repeating: SetResult(amount: dose.amount, atTempo: true), count: dose.sets)
            }
        }
        let checkIn = CheckIn(painByRegion: session.preCheckIn.painByRegion.mapValues { _ in pain })
        session.preCheckIn = checkIn
        session.postCheckIn = checkIn
        session.nextMorningCheckIn = checkIn
        session.completedFully = true
        return session
    }

    /// A session with only check-ins, for the pain rules. Nil means the check-in was not done.
    static func painSession(
        day: Double, joint: Joint = .leftAnkle, pre: Int, post: Int?, morning: Int?
    ) -> Session {
        Session(
            id: UUID(), date: date(day), day: LocalDay(date(day), in: utc), length: .standard, blocks: [],
            preCheckIn: CheckIn(painByRegion: [joint: pre]), postCheckIn: post.map { CheckIn(painByRegion: [joint: $0]) },
            nextMorningCheckIn: morning.map { CheckIn(painByRegion: [joint: $0]) }, completedFully: true)
    }

    /// Every combination of the equipment that some exercise needs. One dumbbell and two are one answer, so two of them, with the
    /// push-up board, stand once in the place of one; and the board stands alone.
    static let equipmentSets: [Set<Equipment>] = {
        let used = Set(library.exercises.flatMap(\.equipment)).subtracting(Equipment.alwaysAvailable).subtracting([.dumbbells, .pushUpBoard])
            .sorted { $0.rawValue < $1.rawValue }
        let all = (0..<(1 << used.count)).map { mask in Set(used.indices.filter { mask >> $0 & 1 == 1 }.map { used[$0] }) }
        return all + all.filter { $0.contains(.dumbbell) }.map { $0.subtracting([.dumbbell]).union([.dumbbells, .pushUpBoard]) } + [[.pushUpBoard]]
    }()

    /// No injury, every joint in every phase, every pair of joints in protect, and everything injured at once.
    static let injuryMixes: [[InjuryRegion]] = {
        var mixes: [[InjuryRegion]] = [[]]
        for joint in Joint.allCases { for phase in Phase.allCases { mixes.append([region(joint, phase)]) } }
        for (index, a) in Joint.allCases.enumerated() {
            for b in Joint.allCases[(index + 1)...] { mixes.append([region(a, .protect), region(b, .rebuild)]) }
        }
        for phase in Phase.allCases { mixes.append(Joint.allCases.map { region($0, phase) }) }
        return mixes
    }()

    /// The safety rule, written independently of `Limits`: every load within every region's phase cap, and no
    /// impact 3 without the readiness tests.
    static func isSafe(_ exercise: Exercise, _ regions: [InjuryRegion], ready: Bool) -> Bool {
        for region in regions {
            let caps = region.joint.group == .ankle
                ? ankleTable[region.phase]!
                : tables.table(for: region.injuryType)!.caps[region.phase]!
            for (load, cap) in caps where exercise.loads[load] > cap { return false }
        }
        return ready || exercise.loads[.impact] < 3
    }

    /// The length of a session, worked out from the wording of the rules instead of `SessionClock`.
    static func seconds(_ session: Session) -> Double {
        let parts = session.blocks.filter { !$0.items.isEmpty }.map { onPaper($0.items) }
        return parts.reduce(0) { $0 + $1.seconds } + 12 * Double(max(0, parts.reduce(0) { $0 + $1.starts } - 1))
    }

    /// One set by the clock on the wall: reps at their tempo, both sides, and 5 seconds to change them.
    static func oneSet(_ item: WorkItem) -> Double {
        let unit = item.dose.unit == .seconds
            ? 1 : item.tempo.eccentric + item.tempo.pauseBottom + item.tempo.concentric + item.tempo.pauseTop
        return Double(item.dose.amount) * unit * Double(item.sides) + (item.sides == 2 ? 5 : 0)
    }

    /// A part of a session without its moves into something new, and how many of those there are. The two of a pair take turns
    ///: a rest before every set but the first of them, and the long one when the partner has no set left.
    static func onPaper(_ items: [WorkItem]) -> (starts: Int, seconds: Double) {
        var starts = 0
        var total = 0.0
        for (number, group) in Dictionary(grouping: items.enumerated(), by: { $0.element.pairing?.number ?? -1 - $0.offset }) {
            starts += 1
            let items = group.sorted { $0.offset < $1.offset }.map(\.element)
            total += items.reduce(0) { $0 + oneSet($1) * Double($1.dose.sets) }
            guard number >= 0, items.count == 2 else {
                total += items.reduce(0) { $0 + $1.restSeconds * Double($1.dose.sets - 1) }
                continue
            }
            var left = items.map(\.dose.sets)
            var last: Int?
            while left != [0, 0] {
                let next = last.map { left[1 - $0] > 0 ? 1 - $0 : $0 } ?? 0
                if let last { total += next == last ? items[next].pairing!.restAlone : items[next].restSeconds }
                left[next] -= 1
                last = next
            }
        }
        return (starts, total)
    }
}

extension InjuryRegion {
    var testName: String { "\(joint.rawValue) \(phase.rawValue)" }
}

/// The same as `#expect` for checks inside very large loops. A passing check costs nothing extra, and the label is
/// only written when one fails.
func must(_ condition: Bool, _ label: @autoclosure () -> String = "", at location: SourceLocation = #_sourceLocation) {
    if !condition { Issue.record(Comment(rawValue: "Failed: \(label())"), sourceLocation: location) }
}
