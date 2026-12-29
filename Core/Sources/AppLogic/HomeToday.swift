import Core
import Foundation

/// What the home screen says today, worked out from the record alone.
public struct HomeToday: Hashable, Sendable {
    /// How a day's blade looks: rest and planned days are cold steel, today is in the fire, a finished day keeps its heat.
    /// A gentle day is no work: planned it is cold like a rest day, and used it is plain steel with a leaf.
    public enum BladeState: Hashable, Sendable {
        case rest, gentle, eased, planned, today, done
    }

    /// A session as it would be on a day without pain, made by the same rules that make it when it starts.
    public struct Preview: Hashable, Sendable {
        public let day: LocalDay
        public let session: Session
        /// "Strong legs"
        public let title: String
        /// "25 min · 9 exercises"
        public let size: String
        /// The exercises that carry it.
        public let main: [String]
        public let tools: [Equipment]
        /// It has jumps or the rope in it. The figure is barefoot, and so may the user be, but not for these.
        public let wantsShoes: Bool
        /// Why it is gentler than usual, after pain or an unpleasant session. Nil when it is not.
        public let gentler: String?
        /// Every exercise, for the page behind the card.
        public let outline: SessionOutline

        init(_ made: GeneratedSession, engine: Engine) {
            session = made.session
            day = session.day
            title = SessionFocus.words(for: session, library: engine.library)
            let count = Set(session.items.map(\.exerciseID)).count
            size = "\(session.length.minutes) min · " + (count == 1 ? "1 exercise" : "\(count) exercises")
            main = SessionStart.highlights(of: session, library: engine.library)
            tools = SessionStart.tools(for: session, library: engine.library)
            wantsShoes = session.items.contains { engine.library[$0.exerciseID]?.hasLandings == true }
            gentler = made.advice?.text ?? made.notes.first { $0.kind == .adaptation || $0.kind == .feeling }?.text
            outline = SessionOutline(made, engine: engine)
        }

        /// "Have ready: rope, band and shoes for the jumps."
        public var toolWords: String {
            let names = tools.map { $0.title.lowercased() } + (wantsShoes ? ["shoes for the jumps"] : [])
            guard !names.isEmpty else { return "No equipment needed." }
            return "Have ready: " + (names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]) + "."
        }
    }

    public let headline: String
    public let detail: String
    /// Today's session while it is still to be done, and after that the one of the next training day. Nil when no day is planned.
    public let preview: Preview?
    /// Over the card when it is not about today: "Next, on Friday".
    public let previewLabel: String?
    /// On the button that starts a session.
    public let action: String
    /// Today is a training day whose session is still to be done. Only then is starting it the main thing on the screen.
    public let isOpen: Bool
    /// No training is planned today, and none was done.
    public var isRestDay: Bool { [.rest, .gentle, .eased].contains(week[today]) }
    /// Calm has its place on a day without training, and after the work when bedtime is near.
    public let offersCalm: Bool
    /// A quiet time is planned today and still to come.
    public var isGentleDay: Bool { week[today] == .gentle }
    /// While the user is away: "Until Friday 8 January: the band, no jumps".
    public let journey: String?
    /// This week, Monday to Sunday.
    public let week: [Weekday: BladeState]
    let today: Weekday
    /// After a gap: what stays, and the easy way back. Nil when there was no gap, and on a day without training.
    public let wayBack: String?
    public var sessionsThisWeek: Int { week.values.filter { $0 == .done }.count }

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine) {
        let today = LocalDay(now, in: timeZone)
        let schedule = record.profile.schedule
        // The same rule as the streak: finished, or at least 7 minutes of it.
        let trained = Set(record.sessions.filter(engine.countsTowardStreak).map(\.day))
        let monday = today + -(today.weekday.rawValue - 1)
        week = Dictionary(uniqueKeysWithValues: Weekday.allCases.map { weekday in
            let day = monday + (weekday.rawValue - 1)
            let state: BladeState =
                trained.contains(day) ? .done
                : schedule.isTrainingDay(day) ? (day == today ? .today : .planned)
                : record.gentleDays?.contains(day) == true ? .eased
                : schedule.plan(on: day)?.kind == .gentle ? .gentle : .rest
            return (weekday, state)
        })
        self.today = today.weekday
        journey = schedule.journey(on: today)?.words()
        isOpen = week[today.weekday] == .today
        let wait = isOpen ? 0 : (1...7).first { schedule.isTrainingDay(today + $0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        preview = wait.flatMap { calendar.date(byAdding: .day, value: $0, to: now) }.map {
            Preview(SessionStart(for: record, on: LocalDay($0, in: timeZone), engine: engine).make(for: record, engine: engine, now: $0, timeZone: timeZone), engine: engine)
        }
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let isLate = record.profile.rhythm?.isLate((clock.hour ?? 0) * 60 + (clock.minute ?? 0)) == true
        offersCalm = [.rest, .gentle, .eased].contains(week[today.weekday]) || week[today.weekday] == .done && isLate
        previewLabel = isOpen ? nil : wait.map { $0 == 1 ? "Next, tomorrow" : "Next, on \((today + $0).weekday.title)" }
        let back = isOpen ? HomeToday.wayBack(engine.streak(for: record, today: today), today: today) : nil
        wayBack = back
        switch week[today.weekday] {
        case .done:
            headline = "Today’s work is done"
            detail = "Well done. Rest is part of the training."
            action = "Do one more session"
        case .today:
            headline = preview?.title ?? "Training day"
            detail = back ?? "Short on time? Seven minutes already count."
            action = "Start today’s session"
        case .gentle:
            headline = "Gentle day"
            detail = "There is nothing you have to do. A few quiet minutes are enough."
            action = "Train today anyway"
        case .eased:
            headline = "A quiet day, well used"
            detail = "Rest is part of the training."
            action = "Train today anyway"
        default:
            headline = "Rest day"
            detail = "Muscles and tendons get stronger on days like this."
            action = "Train today anyway"
        }
    }

    private static func wayBack(_ streak: StreakStatus, today: LocalDay) -> String? {
        guard streak.current == 0, streak.total > 0 else { return nil }
        let words = StreakWords(streak, today: today)
        return "\(words.title) so far. " + (words.comeback ?? "Seven minutes are an easy way back.")
    }

    /// Under the wing: what the number in its middle counts, or what is ahead while there is nothing to count.
    public var weekInWords: String {
        // A planned day that has passed stays planned, so only the days after today are ahead.
        let ahead = week.filter { $0.value == .planned && $0.key.rawValue > today.rawValue }.count
        return switch sessionsThisWeek {
        case 0 where isOpen: "First session of the week"
        case 0 where ahead == 0: today == .sunday ? "A new week starts tomorrow" : "A new week starts on Monday"
        case 0: ahead == 1 ? "1 training day ahead this week" : "\(ahead) training days ahead this week"
        case 1: "1 day trained this week"
        default: "\(sessionsThisWeek) days trained this week"
        }
    }

    /// The week in one sentence for VoiceOver: the wing itself is a picture.
    public var spokenWeek: String { week(\.title) }
    /// The same to read under large text, where the names do not fit round the wing.
    public var writtenWeek: String { week(\.short) }

    private func week(_ name: KeyPath<Weekday, String>) -> String {
        func days(_ states: Set<BladeState>) -> String {
            Weekday.allCases.filter { states.contains(week[$0] ?? .rest) }.map { $0[keyPath: name] }.joined(separator: ", ")
        }
        let (done, planned, gentle) = (days([.done]), days([.planned, .today]), days([.gentle, .eased]))
        var parts = [done.isEmpty ? "" : "Trained: \(done).", planned.isEmpty ? "" : "Training days: \(planned)."].filter { !$0.isEmpty }
        if parts.isEmpty { parts = ["No training days this week."] }
        return (parts + (gentle.isEmpty ? [] : ["Gentle: \(gentle)."])).joined(separator: " ")
    }
}

/// What a session is for, in a few plain words.
public enum SessionFocus {
    /// The parts of a session, each in the words of three places: in a list, on a poster, and in a sentence.
    public enum Part: Hashable, Sendable {
        case ropeTest, rope, speed, landings, jumps, legs, upper, middle, strength, stamina

        var words: String {
            switch self {
            case .ropeTest: "A rope test"
            case .rope: "Rope"
            case .speed: "Speed"
            case .landings: "Soft landings"
            case .jumps: "Jumps"
            case .legs: "Strong legs"
            case .upper: "A strong upper body"
            case .middle: "A strong middle"
            case .strength: "Strength"
            case .stamina: "Stamina"
            }
        }

        /// So short that it can stand as large as the screen allows.
        public var poster: String {
            switch self {
            case .ropeTest: "Rope test"
            case .speed: "Quick feet"
            case .upper: "Upper body"
            case .middle: "Strong core"
            default: words
            }
        }

        /// Its names from the forge, which take turns, for the large words of Today. The sentence below them says it plainly. Two words at
        /// most, and none longer than eight letters.
        public var names: [String] {
            switch self {
            case .ropeTest: ["Race yourself"]
            case .rope: ["Skylark", "Air light"]
            case .speed: ["Burst", "Hot coals", "Quick fire"]
            case .landings: ["Cat feet", "Feather fall", "Soft steel"]
            case .jumps: ["Take flight", "Spring steel", "Skyward"]
            case .legs: ["Pillars", "Iron roots", "Bedrock"]
            case .upper: ["Wings", "Flex", "Hammer arm"]
            case .middle: ["The keel", "Iron core"]
            case .strength: ["Forged", "Full steel"]
            case .stamina: ["Bellows", "Long burn", "Second wind"]
            }
        }

        public func name(on day: Int) -> String { names[(day % names.count + names.count) % names.count] }

        /// When it is all there is today.
        var alone: String {
            switch self {
            case .ropeTest: "Count your jumps, and race your own best."
            case .rope: "Skipping, light and steady."
            case .speed: "Quick feet that stay close to the floor."
            case .landings: "Come down quietly, and stay in control."
            case .jumps: "Up high, and softly down again."
            case .legs: "Slow and strong, from the hips to the feet."
            case .upper: "Push and pull, for chest, shoulders and back."
            case .middle: "A strong middle holds everything together."
            case .strength: "Strength for the whole body."
            case .stamina: "Short rounds for the heart and the lungs."
            }
        }
    }

    public static func words(for session: Session, library: ExerciseLibrary) -> String {
        let parts = parts(of: session, library: library)
        guard let first = parts.first else { return "Easy movement" }
        if parts == [.strength] { return "Strength for the whole body" }
        return ([first.words] + parts.dropFirst().map { lowered($0.words) }).joined(separator: " and ")
    }

    /// "Soft landings first, then strong legs and stamina."
    public static func sentence(_ parts: [Part]) -> String {
        guard let first = parts.first else { return "Easy movement, and the day still counts." }
        guard parts.count > 1 else { return first.alone }
        return "\(first == .speed ? first.poster : first.words) first, then \(parts.dropFirst().map { lowered($0.words) }.joined(separator: " and "))."
    }

    private static func lowered(_ words: String) -> String { words.prefix(1).lowercased() + words.dropFirst() }

    public static func parts(of session: Session, library: ExerciseLibrary) -> [Part] {
        func items(_ kinds: Set<Block.Kind>) -> [WorkItem] { session.blocks.filter { kinds.contains($0.kind) }.flatMap(\.items) }
        if session.blocks.contains(where: { $0.kind == .ropeTest }) { return [.ropeTest] }
        let spring = items([.spring])
        return [
            spring.isEmpty ? nil : springs(spring, library), strength(items([.core, .accessory, .program, .own]), library),
            session.blocks.contains { $0.interval != nil } ? .stamina : nil,
        ].compactMap { $0 }
    }

    /// Quick work by how hard it lands. It is called jumps only when the feet leave the floor.
    static func springs(_ items: [WorkItem], _ library: ExerciseLibrary) -> Part {
        if items.allSatisfy({ $0.track == .rope }) { return .rope }
        return switch items.compactMap({ library[$0.exerciseID]?.loads[.impact] }).max() ?? 0 {
        case 0: .speed
        case 1: .landings
        default: .jumps
        }
    }

    /// Where most of the sets go. Nil without strength work.
    private static func strength(_ items: [WorkItem], _ library: ExerciseLibrary) -> Part? {
        var sets: [BodyArea: Int] = [:]
        for item in items { if let area = library[item.exerciseID]?.muscles.primary.first?.area { sets[area, default: 0] += item.dose.sets } }
        let all = Double(sets.values.reduce(0, +))
        guard all > 0 else { return nil }
        func share(_ area: BodyArea) -> Double { Double(sets[area] ?? 0) / all }
        if share(.lower) >= 0.6 { return .legs }
        if share(.upper) >= 0.6 { return .upper }
        if share(.core) >= 0.6 { return .middle }
        return .strength
    }
}
