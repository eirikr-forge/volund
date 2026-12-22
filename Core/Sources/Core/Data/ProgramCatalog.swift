import Foundation

/// The programs the app offers, read from `programs.json`.
public struct ProgramTemplate: Codable, Hashable, Sendable {
    public var kind: ProgramKind
    public var title: String
    /// The goal in one plain sentence.
    public var promise: String
    /// What is tested at the start and at the end.
    public var measures: [TestKind]
    /// The exercises those tests need. While one is locked, the program stays on the steps that lead to it.
    public var measuredBy: [String]
    public var equipment: [Equipment]
    public var weeks: Int
    /// They take the place of the user's goals while the program runs.
    public var tracks: Set<Track>
    /// Core places that come first in every session.
    public var focus: [CoreSlot]
    /// Preferred core exercises, and for rope the main exercise.
    public var main: [String]
    /// Rotating exercises that come before others.
    public var featured: [String]
}

public struct ProgramCatalog: Hashable, Sendable {
    public let templates: [ProgramTemplate]
    /// Exercises that prepare for each test.
    let stepsToTests: [TestKind: [String]]

    private struct File: Codable {
        var version: Int
        var programs: [ProgramTemplate]
        var stepsToTests: [TestKind: [String]]
    }

    init(data: Data, library: ExerciseLibrary) throws {
        let file = try JSONDecoder().decode(File.self, from: data)
        try self.init(templates: file.programs, stepsToTests: file.stepsToTests, library: library)
    }

    init(templates: [ProgramTemplate], stepsToTests: [TestKind: [String]], library: ExerciseLibrary) throws {
        var problems: [String] = []
        for kind in ProgramKind.allCases where templates.filter({ $0.kind == kind }).count != 1 {
            problems.append("\(kind.rawValue): there must be exactly one")
        }
        for template in templates {
            let name = template.kind.rawValue
            if !(6...12).contains(template.weeks) { problems.append("\(name): takes 6 to 12 weeks") }
            if template.measures.isEmpty || template.measuredBy.isEmpty { problems.append("\(name): needs a finish line that can be measured") }
            if template.title.isEmpty || template.promise.isEmpty { problems.append("\(name): needs a title and a promise") }
        }
        let used = templates.flatMap { $0.measuredBy + $0.main + $0.featured } + stepsToTests.values.flatMap { $0 }
        for id in Set(used).sorted() where library[id] == nil { problems.append("There is no exercise called \(id)") }
        guard problems.isEmpty else { throw DataError.refused(file: "programs.json", problems) }
        self.templates = templates
        self.stepsToTests = stepsToTests
    }

    public subscript(kind: ProgramKind) -> ProgramTemplate { templates.first { $0.kind == kind }! }
}
