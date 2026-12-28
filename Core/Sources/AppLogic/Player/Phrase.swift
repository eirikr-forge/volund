import Core
import Foundation

/// Every sentence the coach can say, made in one place. `Coach` says nothing that is not made here, and `all` is worked out from the
/// same code, so the recordings can cover everything.
///
/// A sentence is always whole, and only one thing in it changes: a name, or a number. So a few hundred of them are enough for every
/// exercise, dose, side and interval.
public enum Phrase {
    public static let go = "Go."
    public static let farewell = "That was the last one. Well done."
    static let rest = "Rest."
    static let ready = "Get set."
    static let lastRep = "Last one."
    static let lastSet = "Last set."
    static let lastRound = "Last round."
    static let halfway = "Halfway."
    static let tenSeconds = "10 seconds."
    static let eachSide = "Each side."
    /// For a number so high that nobody recorded it.
    static let nextSet = "Next set."
    static let nextRound = "Next round."

    // MARK: Sentences with one thing that changes

    static func first(_ exercise: Exercise) -> String { "First: \(name(exercise))." }
    static func next(_ exercise: Exercise) -> String { "Next: \(name(exercise))." }

    /// Most names are said as they are written, without the brackets.
    static func name(_ exercise: Exercise) -> String {
        spokenNames[exercise.id] ?? exercise.name.replacingOccurrences(of: " (", with: ", ").replacingOccurrences(of: ")", with: "")
    }

    /// Names nobody would say the way they are written.
    static let spokenNames = [
        "hip-switches": "Ninety-Ninety Hip Switches",
        "dumbbell-rdl": "Dumbbell Hinge",
        "dumbbells-rdl": "Two-Dumbbell Hinge",
        "single-leg-rdl": "Single-Leg Hinge, Bodyweight",
    ]

    static func switched(to side: Side) -> String { "Switch. \(side == .right ? "Right" : "Left") side." }

    /// "Set 2 of 4." With many sets the total only makes the sentence long, and it stands on the screen.
    static func set(_ number: Int, of total: Int) -> String {
        number >= total ? lastSet : total <= mostNamed ? "Set \(number) of \(total)." : number <= mostCounted ? "Set \(number)." : nextSet
    }

    static func round(_ number: Int, of total: Int) -> String {
        number >= total && total > 1 ? lastRound : total <= mostNamed ? "Round \(number) of \(total)." : number <= mostCounted ? "Round \(number)." : nextRound
    }

    /// Nil when there are too many to be told apart by a number.
    static func station(_ number: Int, of total: Int) -> String? { total <= mostNamed ? "Station \(number) of \(total)." : nil }

    /// "On from rep 4."
    static func goOn(from rep: Int) -> String { (2...mostReps).contains(rep) ? "On from rep \(rep)." : ready }

    /// The number of a rep. Over a hundred, only the round ones are said: more would only be noise.
    static func count(_ rep: Int) -> String? { counts.contains(rep) ? "\(rep)" : nil }

    /// "10 reps." An amount between two that are said is said as the closest one: "About 60 landings." The screen shows it exactly.
    static func dose(_ amount: Int, _ unit: Dose.Unit) -> String {
        let steps = said(unit)
        guard let closest = steps.min(by: { (abs($0 - amount), $1) < (abs($1 - amount), $0) }) else { return ready }
        return (closest == amount ? "" : "About ") + words(closest, unit) + "."
    }

    private static func words(_ amount: Int, _ unit: Dose.Unit) -> String {
        switch unit {
        case .reps: "\(amount) \(amount == 1 ? "rep" : "reps")"
        case .seconds: amount >= 120 && amount % 60 == 0 ? "\(amount / 60) minutes" : "\(amount) \(amount == 1 ? "second" : "seconds")"
        case .footContacts: "\(amount) \(amount == 1 ? "landing" : "landings")"
        }
    }

    // MARK: How far the numbers go

    private static let mostNamed = 10
    private static let mostCounted = 30
    private static let mostReps = 30
    private static let highNumbers = [120, 150, 200, 250, 300, 400, 500, 600, 700, 800, 900, 1_000, 1_500, 2_000, 2_500, 3_000]
    private static let counts = Set(1...100).union(highNumbers)

    /// The amounts that are said, in order. Close together where one more or less can be felt.
    private static func said(_ unit: Dose.Unit) -> [Int] {
        switch unit {
        case .reps: Array(1...30) + stride(from: 35, through: 100, by: 5)
        case .seconds: Array(stride(from: 5, through: 90, by: 5)) + stride(from: 120, through: 600, by: 60)
        case .footContacts: Array(1...30) + stride(from: 35, through: 100, by: 5) + highNumbers
        }
    }

    // MARK: All of them

    /// Every line there is, each once, the ones that are said most first.
    public static func all(_ library: ExerciseLibrary) -> [String] {
        var lines = [go, rest, ready, lastRep, lastSet, lastRound, halfway, tenSeconds, eachSide, nextSet, nextRound, farewell]
        lines += counts.sorted().compactMap(count)
        lines += Side.allCases.map(switched)
        for total in 2...mostNamed + 1 {
            // One more than is named stands for every longer session.
            for number in 1...(total > mostNamed ? mostCounted : total) {
                let sum = total > mostNamed ? mostCounted + 1 : total
                if number > 1 { lines.append(set(number, of: sum)) }
                lines.append(round(number, of: sum))
                if let station = station(number, of: sum) { lines.append(station) }
            }
        }
        lines.append(round(1, of: 1))
        lines += (2...mostReps).map(goOn)
        for unit in Dose.Unit.allCases {
            let steps = said(unit)
            lines += steps.map { dose($0, unit) }
            // Between two steps that are further apart than one.
            for (one, next) in zip(steps, steps.dropFirst()) where next - one > 1 { lines += [dose(one + 1, unit), dose(next - 1, unit)] }
        }
        for exercise in library.exercises { lines += [first(exercise), next(exercise)] + exercise.cues }
        lines += Verse.all.map(\.text)
        var known: Set<String> = []
        return lines.filter { known.insert($0).inserted }
    }

    // MARK: Recordings

    /// The name of a line's recording, without its ending. It follows from the words alone, so a line that is changed asks for a new
    /// recording and never plays an old one.
    public static func key(_ line: String) -> String {
        // A verse is long and never changes, so it is called by its place.
        if let verse = Verse.all.first(where: { $0.text == line }) { return "verse-\(verse.id)" }
        let plain = line.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? Character($0) : "-" }
        return String(plain).split(separator: "-").joined(separator: "-")
    }

    /// What the speaker reads for a line: every number in words, so it is never read digit by digit.
    public static func read(_ line: String) -> String {
        var (text, digits) = ("", "")
        for character in line + " " {
            if character.isNumber { digits.append(character) } else {
                if let number = Int(digits) { text += words(number) }
                digits = ""
                text.append(character)
            }
        }
        text.removeLast()
        // Capitals would be read letter by letter.
        text = text.replacingOccurrences(of: "LORD", with: "Lord")
        if Int(line) != nil { text += "." }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The list as a file, one line each: the name of the recording, a tab, and the words. Where they are read aloud in another way
    /// than they are written, that follows after another tab.
    public static func file(_ library: ExerciseLibrary) -> String {
        all(library).map { "\(key($0))\t\($0)" + (read($0) == $0 ? "" : "\t\(read($0))") + "\n" }.joined()
    }

    /// "one hundred fifty"
    static func words(_ number: Int) -> String {
        let small = [
            "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen",
            "seventeen", "eighteen", "nineteen",
        ]
        let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        switch number {
        case ..<20: return small[max(0, number)]
        case ..<100: return tens[number / 10] + (number % 10 > 0 ? "-" + small[number % 10] : "")
        case ..<1_000: return small[number / 100] + " hundred" + (number % 100 > 0 ? " " + words(number % 100) : "")
        default: return words(number / 1_000) + " thousand" + (number % 1_000 > 0 ? " " + words(number % 1_000) : "")
        }
    }
}
