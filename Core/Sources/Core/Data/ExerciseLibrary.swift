import Foundation

public struct ExerciseLibrary: Sendable {
    /// Sorted by id, so every walk through the library is in the same order.
    public let exercises: [Exercise]
    private let byID: [String: Exercise]

    /// Reads and checks a library. Throws `LibraryRefused` with every problem found.
    public init(data: Data, tables: CapTables, bannedTerms: [String] = []) throws {
        struct File: Decodable {
            var exercises: [ExerciseRecord]
        }
        let records = try JSONDecoder().decode(File.self, from: data).exercises
        try self.init(records: records, tables: tables, bannedTerms: bannedTerms)
    }

    init(records: [ExerciseRecord], tables: CapTables, bannedTerms: [String]) throws {
        let (exercises, issues) = LibraryValidator(tables: tables, bannedTerms: bannedTerms).check(records)
        guard issues.isEmpty else { throw LibraryRefused(issues: issues) }
        self.exercises = exercises.sorted { $0.id < $1.id }
        byID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
    }

    public subscript(id: String) -> Exercise? { byID[id] }

    /// The next rung down.
    public func easier(than exercise: Exercise) -> Exercise? { exercise.progressionOf.flatMap { byID[$0] } }
    /// The next rung up on the main path.
    public func harder(than exercise: Exercise) -> Exercise? { exercise.regressionOf.flatMap { byID[$0] } }

    /// Every easier exercise below this one, nearest first. The validator has ruled out loops.
    public func chainDown(from exercise: Exercise) -> [Exercise] {
        Array(sequence(first: exercise, next: easier(than:)).dropFirst())
    }

    public func chainUp(from exercise: Exercise) -> [Exercise] {
        Array(sequence(first: exercise, next: harder(than:)).dropFirst())
    }
}

public struct LibraryRefused: Error, CustomStringConvertible {
    public let issues: [LibraryIssue]
    public var description: String {
        "The exercise library was refused:\n" + issues.map { "- \($0)" }.joined(separator: "\n")
    }
}
