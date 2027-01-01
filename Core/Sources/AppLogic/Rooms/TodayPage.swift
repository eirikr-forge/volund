import Core
import Foundation

/// What fills the first screen: one picture, a few large words, and one thing to do.
public struct Hero: Hashable, Sendable {
    public enum Mood: Hashable, Sendable { case work, done, rest }

    /// One or two short words, written as large as the screen allows: "Cat feet".
    public let title: String
    /// The same in full, for whoever listens: "Cat feet. Soft landings and strong legs".
    public let spoken: String
    /// One sentence under the picture.
    public let line: String
    public let mood: Mood
    public let exerciseID: String
    /// What the trainer shows, one after the other. It begins with the one on the picture.
    public let trailer: [String]
    /// "40 min", "17 exercises", "Two dumbbells". Empty when there is nothing to be done.
    public let chips: [String]

    /// `day` chooses among the names (`SessionFocus.Part.names`).
    public init(_ home: HomeToday, library: ExerciseLibrary, day: Int) {
        if home.isOpen, let preview = home.preview {
            let focus = SessionFocus.parts(of: preview.session, library: library)
            // On the way back after a pause the line speaks of that, so the title says plainly what today is for.
            let name = home.wayBack == nil ? focus.first?.name(on: day) : focus.first?.poster
            (title, mood) = (name ?? preview.title, .work)
            spoken = "\(title). \(home.headline)"
            line = home.wayBack ?? SessionFocus.sentence(focus)
            exerciseID = Poster.lead(of: preview.session, library: library) ?? "squat"
            let all = Poster.trailer(of: preview.session, library: library)
            trailer = all.isEmpty ? [exerciseID] : all
            chips = preview.size.components(separatedBy: " · ") + preview.tools.prefix(2).map(\.title)
            return
        }
        chips = []
        spoken = home.headline
        if home.isRestDay {
            (title, line, mood) = (home.isGentleDay ? "Gentle day" : "Rest day", home.detail, .rest)
            exerciseID = home.isGentleDay ? "overhead-side-stretch" : "childs-pose"
        } else {
            // Arms up: it is done.
            (title, line, mood, exerciseID) = ("Well done", "Today’s work is done. Rest is part of the training.", .done, "jumping-jack")
        }
        trailer = [exerciseID]
    }
}

/// Everything under the first screen of Today, worked out from the record alone.
public struct TodayPage: Hashable, Sendable {
    /// The part of the body that has rested longest and is ready again.
    public struct Rested: Hashable, Sendable {
        public let area: BodyArea
        /// "Rested since Saturday"
        public let words: String
        public let ready: WaysToTrain.Ready
    }

    public let hero: Hero
    /// Other workouts for today, all of which can start now.
    public let shelf: [WaysToTrain.Ready]
    public let rested: Rested?
    public let word: BodyCard
    public let verse: Verse

    public init(home: HomeToday, ways: WaysToTrain, record: TrainingRecord, today: LocalDay, engine: Engine) {
        hero = Hero(home, library: engine.library, day: today.serial)
        word = BodyCard.words[today.serial.quotientAndRemainder(dividingBy: BodyCard.words.count).remainder]
        verse = Verse.all[today.serial.quotientAndRemainder(dividingBy: Verse.all.count).remainder]
        rested = home.isOpen ? TodayPage.rested(record, today, ways, engine) : nil
        // After the work and on a day of rest the quiet ones come first: more is never asked for.
        let order = home.isOpen
            ? ["Rope", "Quiet at home", "Core", "Bounce", "Loosen up", "Upper body", "Seven minutes"]
            : ["Loosen up", "Quiet at home", "Seven minutes", "Core"]
        let besides = rested?.ready.id
        shelf = Array(order.compactMap { name in ways.ready.first { $0.id == name && $0.id != besides } }.prefix(home.isOpen ? 5 : 3))
    }

    /// A muscle takes about two days to be ready for hard work again.
    static let restDays = 2

    /// Nil before the first session, and while nothing has rested long enough.
    static func rested(_ record: TrainingRecord, _ today: LocalDay, _ ways: WaysToTrain, _ engine: Engine) -> Rested? {
        let doors: [(BodyArea, String)] = [(.lower, "Legs"), (.upper, "Upper body"), (.core, "Core")]
        var last: [BodyArea: LocalDay] = [:]
        for session in record.sessions where (0..<28).contains(today - session.day) {
            var sets: [BodyArea: Double] = [:]
            for (muscle, count) in engine.musclesWorked(in: session) { sets[muscle.area, default: 0] += count }
            // A few sets on the side are no work for a whole part of the body.
            for (area, count) in sets where count >= 4 { last[area] = max(last[area] ?? session.day, session.day) }
        }
        guard !last.isEmpty else { return nil }
        let found = doors.compactMap { area, name -> (wait: Int, rested: Rested)? in
            guard let ready = ways.ready.first(where: { $0.id == name }) else { return nil }
            let wait = last[area].map { today - $0 } ?? 28
            guard wait >= restDays else { return nil }
            return (wait, Rested(area: area, words: wait < 7 ? "Rested since \((today + -wait).weekday.title)" : "Well rested", ready: ready))
        }
        // The first of those that have waited equally long.
        return found.enumerated().max { ($0.element.wait, -$0.offset) < ($1.element.wait, -$1.offset) }?.element.rested
    }

    /// "Tuesday evening"
    public static func moment(_ now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let part = switch calendar.component(.hour, from: now) {
        case 4..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<22: "evening"
        default: "night"
        }
        return "\(LocalDay(now, in: timeZone).weekday.title) \(part)"
    }
}

extension HomeToday {
    /// "1 of 4 done". Once a planned day has passed by, only what was done is counted: "1 done".
    public var score: String {
        let hasPassed = week.contains { $0.value == .planned && $0.key.rawValue < today.rawValue }
        let all = week.values.filter { [.done, .today, .planned].contains($0) }.count
        return hasPassed || all == 0 ? "\(sessionsThisWeek) done" : "\(sessionsThisWeek) of \(all) done"
    }
}
