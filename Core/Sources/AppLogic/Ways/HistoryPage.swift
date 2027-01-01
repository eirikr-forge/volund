import Core
import Foundation

/// Everything that was ever done, day by day, with the bests and the muscles of the last week. Nothing is locked and nothing ends.
public struct HistoryPage: Hashable, Sendable {
    public struct Entry: Hashable, Identifiable, Sendable {
        public let id: UUID
        /// "Strong legs", or the name of the user's own workout.
        public let title: String
        /// "25 min · 18 sets"
        public let detail: String
    }

    public struct Day: Hashable, Identifiable, Sendable {
        public let day: LocalDay
        public let sessions: [Entry]
        /// "Vertical jump 31 cm"
        public let tests: [String]
        public var id: LocalDay { day }
    }

    public struct Month: Hashable, Identifiable, Sendable {
        /// "December 2026"
        public let title: String
        public let days: [Day]
        public var id: String { title }
        /// "9 sessions"
        public var words: String {
            let (sessions, tests) = days.reduce((0, 0)) { ($0.0 + $1.sessions.count, $0.1 + $1.tests.count) }
            // Before the first session there may be tests.
            if sessions == 0 { return tests == 1 ? "1 test" : "\(tests) tests" }
            return sessions == 1 ? "1 session" : "\(sessions) sessions"
        }
    }

    public struct Best: Hashable, Identifiable, Sendable {
        public let id: String
        public let title: String
        /// "12 reps"
        public let value: String
        /// "4 Dec", and for a harder exercise what it grew from: "4 Dec · from Wall Push-Up"
        public let day: String
        /// For its picture.
        public let exerciseID: String
        /// Today's limits allow it, and nothing speaks against trying.
        public let isOpenToday: Bool
    }

    public let months: [Month]
    public let bests: [Best]
    public let week: MusclesWorked

    public init(record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine, locale: Locale = .current) {
        let today = LocalDay(now, in: timeZone)
        let days = engine.history(for: record, timeZone: timeZone).map { day in
            Day(day: day.day, sessions: day.sessions.map { Entry($0, engine: engine) }, tests: day.tests.map(HistoryPage.words))
        }
        var months: [(title: String, days: [Day])] = []
        for day in days {
            let title = day.day.month(in: locale)
            if months.last?.title == title { months[months.count - 1].days.append(day) } else { months.append((title, [day])) }
        }
        self.months = months.map { Month(title: $0.title, days: $0.days) }

        let request = SessionRequest(length: .standard, date: now, timeZone: timeZone, preCheckIn: CheckIn(painByRegion: [:]))
        let open = Set(engine.recordsToBeat(for: record, request: request, timeZone: timeZone).map(\.kind))
        bests = engine.personalRecords(for: record, timeZone: timeZone).sorted { $0.day > $1.day }.compactMap { best in
            HistoryPage.words(for: best, engine: engine).map { words in
                let day = best.day == today ? "Today" : best.day.short(in: locale)
                let row = Best(id: "\(best.kind)", title: words.title, value: words.value, day: words.from.map { "\(day) · from \($0)" } ?? day, exerciseID: best.exerciseID, isOpenToday: open.contains(best.kind))
                return (rank: HistoryPage.rank(best, engine: engine) + (row.isOpenToday ? 0 : 1), row: row)
            }
        }.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.row)
        week = MusclesWorked(engine.musclesWorked(for: record, today: today))
    }

    static func words(_ test: TestResult) -> String {
        let side = test.side.map { ", \($0.rawValue)" } ?? ""
        let value = BaselineTest(test.kind)?.words(test.value) ?? "\(test.value)"
        return "\(test.kind.title)\(side): \(value)"
    }

    /// The great numbers first, then harder exercises, then strength, and the small warm-ups last. Within each, those that can be
    /// beaten today come first, and then the newest.
    private static func rank(_ best: PersonalRecord, engine: Engine) -> Int {
        switch best.kind {
        case .highestJump, .rope: 0
        case .hardestVersion: 2
        default: engine.library[best.exerciseID]?.track == .mobility ? 6 : 4
        }
    }

    private static func words(for best: PersonalRecord, engine: Engine) -> (title: String, value: String, from: String?)? {
        let name = engine.library[best.exerciseID]?.name ?? best.exerciseID
        let side = engine.library[best.exerciseID]?.unilateral == true ? " each side" : ""
        let number = best.value == best.value.rounded() ? "\(Int(best.value))" : "\((best.value * 10).rounded() / 10)"
        switch best.kind {
        case .mostReps: return (name, (number == "1" ? "1 rep" : "\(number) reps") + side, nil)
        case .longestHold: return (name, "\(number) s" + side, nil)
        case .mostContacts: return (name, "\(number) landings", nil)
        case .highestJump: return ("Highest jump", "\(number) cm", nil)
        case .rope(let kind): return (RopeWords.title(kind), "\(number) jumps", nil)
        case .hardestVersion(let root, let id):
            // Where nobody has moved up yet, the hardest version is only the first one.
            guard root != id, let easiest = engine.library[root]?.name else { return nil }
            return (name, "Moved up", easiest)
        }
    }
}

extension HistoryPage.Entry {
    init(_ session: Session, engine: Engine) {
        let sets = session.items.reduce(0) { $0 + $1.performed.filter { $0.amount > 0 }.count }
        let title = switch session.door {
        case .own(_, let name): name
        case .ropeTest(let kind): RopeWords.title(kind)
        case .today, .chosen: SessionFocus.words(for: session, library: engine.library)
        }
        let minutes = session.elapsedSeconds > 0 ? session.elapsedSeconds : session.completedFully ? session.plannedSeconds : 0
        self.init(id: session.id, title: title, detail: "\(Int((minutes / 60).rounded())) min · " + (sets == 1 ? "1 set" : "\(sets) sets"))
    }
}

/// One session of the past, set by set.
public struct SessionDetail: Hashable, Identifiable, Sendable {
    public struct Row: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        /// "10, 10, 8 reps each side"
        public let done: String
        public let swap: String?
    }

    public let id: UUID
    public let title: String
    /// "Wednesday 23 December · Today's session"
    public let detail: String
    public let rows: [Row]
    /// "Left ankle: 1 before, 0 after, 1 the next morning"
    public let pain: [String]
    public let feeling: String?
    public let muscles: MusclesWorked
    public let ropeCount: RopeCount?
    /// The number of jumps can still be written down or corrected on the day itself.
    public let isToday: Bool

    public init?(_ id: UUID, record: TrainingRecord, now: Date, timeZone: TimeZone, engine: Engine, locale: Locale = .current) {
        guard let session = record.sessions.first(where: { $0.id == id }) else { return nil }
        let entry = HistoryPage.Entry(session, engine: engine)
        self.id = id
        title = entry.title
        let door = switch session.door {
        case .today: "Today’s session"
        case .chosen(let choices): choices.words
        case .own: "Your own workout"
        case .ropeTest: "Rope test"
        }
        let today = LocalDay(now, in: timeZone)
        isToday = session.day == today
        detail = [session.day.words(in: locale, withYear: session.day.civil.year != today.civil.year), entry.detail, door].joined(separator: " · ")
        var rows: [Row] = []
        for item in session.items where item.performed.contains(where: { $0.amount > 0 }) {
            let amounts = item.performed.filter { $0.amount > 0 }.map { "\($0.amount)" }.joined(separator: ", ")
            let unit = item.ropeRun != nil ? "jumps" : item.dose.unit == .seconds ? "s" : item.dose.unit.phrase
            rows.append(Row(
                id: rows.count, name: engine.library[item.exerciseID]?.name ?? item.exerciseID,
                done: item.ropeRun?.jumps == 0 ? "Jumps not written down" : "\(amounts) \(unit)" + (item.sides == 2 ? " each side" : ""),
                swap: item.swap.map { "Instead of \(engine.library[$0.from]?.name ?? $0.from). \($0.reason.text)" }))
        }
        self.rows = rows
        let checks: [(CheckIn?, String)] = [(session.preCheckIn, "before"), (session.postCheckIn, "after"), (session.nextMorningCheckIn, "the next morning")]
        let joints = Set(checks.flatMap { $0.0.map { Array($0.painByRegion.keys) } ?? [] }).sorted()
        pain = joints.map { joint in
            "\(joint.title): " + checks.compactMap { check, when in check?.painByRegion[joint].map { "\($0) \(when)" } }.joined(separator: ", ")
        }
        feeling = session.feeling.map { "It felt \("\($0)")." }
        muscles = MusclesWorked(engine.musclesWorked(in: session), namesRest: false)
        ropeCount = RopeCount(session)
    }
}

extension LocalDay {
    /// "December"
    var monthName: String { Date(timeIntervalSince1970: (Double(serial) + 0.5) * 86_400).formatted(Date.FormatStyle(timeZone: .gmt).month(.wide)) }

    /// "December 2026"
    func month(in locale: Locale) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: .gmt).month(.wide).year()
        return Date(timeIntervalSince1970: (Double(serial) + 0.5) * 86_400).formatted(style)
    }
}

/// The files the user takes along: two tables for a spreadsheet, and a copy the app can bring back.
public enum ExportFiles {
    public struct File: Hashable, Sendable {
        public let name: String
        public let data: Data
    }

    public static func make(for state: AppState, engine: Engine, now: Date, timeZone: TimeZone) throws -> [File] {
        let day = LocalDay(now, in: timeZone)
        return [
            // The name of a copy, so the folder it is saved in can be chosen under "Bring back your training".
            File(name: "Volund \(day).json", data: try BackupFile(record: state.record, settings: state.settings, writtenAt: now).json()),
            File(name: "Volund sessions \(day).csv", data: Data(SpreadsheetExport.sets(state.record, library: engine.library).utf8)),
            File(name: "Volund tests \(day).csv", data: Data(SpreadsheetExport.tests(state.record).utf8)),
        ]
    }
}
