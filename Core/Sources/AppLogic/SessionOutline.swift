import Core
import Foundation

/// A session in words, ready for a screen.
public struct SessionOutline: Hashable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public var id: Int
        public var exerciseID: String
        public var name: String
        /// "3 × 10 each side"
        public var dose: String
        /// The same for VoiceOver: "3 sets of 10 reps on each side"
        public var spokenDose: String
        /// "3 s down, 1 s hold, 1 s up"
        public var tempo: String
        /// "In turn with Push-Up". Nil when it is done by itself.
        public var partner: String?
        /// What it replaces and why. Nil when nothing was swapped.
        public var swap: String?
        public var reasons: [String]
        /// Every joint load above 0, for the debug screen.
        public var loads: [String]
    }

    public struct Part: Hashable, Identifiable, Sendable {
        public var id: Int
        public var title: String
        public var minutes: String
        public var rows: [Row]
    }

    public var minutes: String
    public var parts: [Part]
    public var notes: [String]
    /// What the user's injuries limit today: "landing load at most 1 for your left ankle".
    public var limits: [String]

    public init(_ made: GeneratedSession, engine: Engine) {
        let session = made.session
        minutes = SessionOutline.clock(engine.clock.seconds(session.blocks))
        notes = [made.advice?.text].compactMap { $0 } + made.notes.map(\.text)
        limits = (session.limits?.caps ?? []).map { cap in
            let load = cap.load.phrase
            return "\(load.prefix(1).uppercased() + load.dropFirst()) at most \(cap.value) for your \(cap.joint.phrase)"
        }
        var number = 0
        parts = session.blocks.enumerated().map { index, block in
            Part(
                id: index, title: SessionOutline.title(of: block, engine.library), minutes: SessionOutline.clock(engine.clock.seconds(block)),
                rows: block.items.indices.map { index in
                    number += 1
                    let partner = block.items.indices.first { block.isPair(index, $0) }
                    return SessionOutline.row(
                        number, block.items[index], partner: partner.flatMap { engine.library[block.items[$0].exerciseID]?.name }, engine: engine)
                })
        }
    }

    private static func row(_ number: Int, _ item: WorkItem, partner: String?, engine: Engine) -> Row {
        let exercise = engine.library[item.exerciseID]
        let dose = dose(of: item)
        return Row(
            id: number, exerciseID: item.exerciseID, name: exercise?.name ?? item.exerciseID, dose: dose.short, spokenDose: dose.spoken,
            tempo: item.dose.unit == .reps ? tempo(item.tempo) : "",
            partner: partner.map { "In turn with \($0)" },
            swap: item.swap.map { "Instead of \(engine.library[$0.from]?.name ?? $0.from). \($0.reason.text)" },
            reasons: item.reasons.filter { $0 != item.swap?.reason }.map(\.text),
            loads: LoadKind.allCases.compactMap { kind in
                guard let load = exercise?.loads[kind], load > 0 else { return nil }
                return "\(kind.phrase) \(load)"
            })
    }

    /// "3 × 10 each side", and the same for VoiceOver.
    static func dose(of item: WorkItem) -> (short: String, spoken: String) {
        let (sets, amount) = (item.dose.sets, item.dose.amount)
        let bothSides = item.sides == 2
        let (unit, spokenUnit) = switch item.dose.unit {
        case .reps: ("", amount == 1 ? " rep" : " reps")
        case .seconds: (" s", amount == 1 ? " second" : " seconds")
        case .footContacts: (" landings", " landings")
        }
        return (
            (sets == 1 ? "" : "\(sets) × ") + "\(amount)\(unit)" + (bothSides ? " each side" : ""),
            (sets == 1 ? "" : "\(sets) sets of ") + "\(amount)\(spokenUnit)" + (bothSides ? " on each side" : ""))
    }

    static func title(of block: Block, _ library: ExerciseLibrary) -> String {
        if let round = block.interval { return "\(round.format.title), round \(round.round) of \(round.rounds)" }
        return switch block.kind {
        case .warmUp: "Warm-up"
        case .spring: SessionFocus.springs(block.items, library).words
        case .core: "Main work"
        case .accessory: "Extra work"
        case .filler: "To finish"
        case .balance: "Balance"
        case .mobility: "Mobility"
        case .intervals: "Intervals"
        case .program: "Your program"
        case .own: "Your workout"
        case .ropeTest: "Rope test"
        }
    }

    static func tempo(_ tempo: Tempo) -> String {
        func seconds(_ value: Double) -> String {
            // A space that never breaks: "1" and "s" stay on the same line.
            value == value.rounded() ? "\(Int(value))\u{A0}s" : "\((value * 10).rounded() / 10)\u{A0}s"
        }
        return [(tempo.eccentric, "down"), (tempo.pauseBottom, "hold"), (tempo.concentric, "up"), (tempo.pauseTop, "hold")]
            .filter { $0.0 > 0 }.map { "\(seconds($0.0)) \($0.1)" }.joined(separator: ", ")
    }

    /// "24:30"
    static func clock(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds).rounded())
        return "\(whole / 60):\(whole % 60 < 10 ? "0" : "")\(whole % 60)"
    }
}

/// The session the debug screen shows: 25 minutes, left ankle in rebuild, with a small home set.
public enum DebugSession {
    public static func make(engine: Engine, now: Date, timeZone: TimeZone, seed: UInt64 = 1) -> GeneratedSession {
        let day = LocalDay(now, in: timeZone)
        var injuries = InjuryProfile()
        let type = engine.tables.tables.first { $0.group == .ankle }?.injuryType ?? ""
        injuries.add(InjuryRegion(joint: .leftAnkle, injuryType: type, label: "Example", startingPhase: .rebuild, on: now))
        let record = TrainingRecord(
            profile: UserProfile(
                goals: [.strength, .bounce], equipment: [.dumbbell, .band, .rope], injuries: injuries,
                schedule: TrainingSchedule(from: day, days: Set(Weekday.allCases))))
        let request = SessionRequest(
            length: .standard, date: now, timeZone: timeZone, preCheckIn: CheckIn(painByRegion: [.leftAnkle: 0]), seed: seed)
        return engine.makeSession(for: record, request: request)
    }
}
