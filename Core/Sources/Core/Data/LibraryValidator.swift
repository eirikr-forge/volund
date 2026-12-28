/// An exercise as written in the JSON file, before anything about it is trusted.
struct ExerciseRecord: Decodable {
    var id: String?
    var name: String?
    var track: String?
    var pattern: String?
    var equipment: [String]?
    var level: Int?
    var unilateral: Bool?
    var tempo: Tempo?
    var defaultDose: Dose?
    var cues: [String]?
    var faults: [String]?
    var loads: [String: Int]?
    var muscles: [String: [String]]?
    var intervalUse: Bool?
    var isStretch: Bool?
    var progressionOf: String?
    var regressionOf: String?
    var media: MediaRef?
}

public enum LibraryIssue: Hashable, Sendable, CustomStringConvertible {
    case missingID(position: Int)
    case badID(String)
    case duplicateID(String)
    case missingField(String, field: String)
    case badValue(String, field: String)
    case missingLoad(String, load: String)
    case unknownLoad(String, load: String)
    case loadOutOfRange(String, load: String, value: Int)
    case cueCount(String, count: Int)
    case brokenLink(String, field: String, to: String)
    /// The two exercises do not name each other, so a step up and a step down would not meet.
    case unmatchedLink(String, to: String)
    case progressionLoop(String)
    /// The "easier" exercise has a higher level or a higher landing load.
    case easierIsHarder(String, easier: String)
    /// Nothing at or below this exercise is allowed in the protect phase of this injury.
    case noSafeStepDown(String, injuryType: String)
    /// Skipping and hopping that the foot-contact budget could not count.
    case uncountedContacts(String)
    /// Marked for intervals, but too hard, too slow or too unsteady to do fast and tired.
    case unfitForIntervals(String)
    case bannedTerm(String, term: String)
    /// No exercise of this kind works for everyone, so some users could be left without a session.
    case noUniversalFallback(String)

    public var description: String {
        switch self {
        case .missingID(let position): "Exercise number \(position + 1) has no id"
        case .badID(let id): "\(id): an id may only use lowercase letters, digits and hyphens"
        case .duplicateID(let id): "\(id): the id is used twice"
        case .missingField(let id, let field): "\(id): \(field) is missing"
        case .badValue(let id, let field): "\(id): \(field) has a value that is not allowed"
        case .missingLoad(let id, let load): "\(id): the load tag \(load) is missing"
        case .unknownLoad(let id, let load): "\(id): there is no load called \(load)"
        case .loadOutOfRange(let id, let load, let value): "\(id): \(load) is \(value), outside 0...3"
        case .cueCount(let id, let count): "\(id): has \(count) cues, needs 2 to 4"
        case .brokenLink(let id, let field, let to): "\(id): \(field) points to \(to), which does not exist"
        case .unmatchedLink(let id, let to): "\(id): its link to \(to) is not matched on the other side"
        case .progressionLoop(let id): "\(id): stepping down leads back to itself"
        case .easierIsHarder(let id, let easier): "\(id): steps down to \(easier), which is not easier"
        case .noSafeStepDown(let id, let type): "\(id): never steps down to anything allowed in the protect phase of \(type)"
        case .uncountedContacts(let id): "\(id): its landings cannot be counted"
        case .unfitForIntervals(let id): "\(id): is marked for intervals but is not simple and stable enough"
        case .bannedTerm(let id, let term): "\(id): uses the banned term \"\(term)\""
        case .noUniversalFallback(let kind): "No \(kind) exercise is free of all loads and equipment"
        }
    }
}

struct LibraryValidator {
    let tables: CapTables
    /// Split into words once: every text of every exercise is compared with every term.
    let bannedTerms: [(text: String, words: [String])]

    init(tables: CapTables, bannedTerms: [String]) {
        self.tables = tables
        self.bannedTerms = bannedTerms.map { ($0, LibraryValidator.words($0)) }
    }

    /// The exercises that could be read, and every problem. Use the exercises only when there are no problems.
    func check(_ records: [ExerciseRecord]) -> ([Exercise], [LibraryIssue]) {
        var issues: [LibraryIssue] = []
        var exercises: [Exercise] = []
        var seen: Set<String> = []

        for (position, record) in records.enumerated() {
            guard let id = record.id, !id.isEmpty else {
                issues.append(.missingID(position: position))
                continue
            }
            if !seen.insert(id).inserted { issues.append(.duplicateID(id)) }
            let before = issues.count
            let exercise = read(record, id: id, issues: &issues)
            issues += bannedTerms(in: record, id: id)
            if let exercise, issues.count == before, !exercises.contains(where: { $0.id == id }) {
                exercises.append(exercise)
            }
        }
        issues += linkIssues(in: records)
        // The graph can only be followed once every exercise and link is sound.
        if issues.isEmpty { issues += graphIssues(in: exercises) }
        // Rope is always dosed in contacts. Anything else that lands needs a pace, so its landings can be worked out.
        issues += exercises.filter {
            $0.hasLandings && $0.defaultDose.unit != .footContacts && ($0.track == .rope || $0.tempo.secondsPerRep <= 0)
        }.map { .uncountedContacts($0.id) }
        return (exercises, issues)
    }

    // MARK: One exercise

    private func read(_ record: ExerciseRecord, id: String, issues: inout [LibraryIssue]) -> Exercise? {
        var found: [LibraryIssue] = []
        func need<T>(_ value: T?, _ field: String) -> T? {
            if value == nil { found.append(.missingField(id, field: field)) }
            return value
        }
        func parse<T: RawRepresentable>(_ text: String?, _ field: String, as type: T.Type) -> T? where T.RawValue == String {
            guard let text = need(text, field) else { return nil }
            guard let value = T(rawValue: text) else {
                found.append(.badValue(id, field: field))
                return nil
            }
            return value
        }
        func require(_ condition: Bool, _ field: String) {
            if !condition { found.append(.badValue(id, field: field)) }
        }

        if !id.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) { found.append(.badID(id)) }

        let name = need(record.name, "name")
        let track = parse(record.track, "track", as: Track.self)
        let pattern = parse(record.pattern, "pattern", as: Pattern.self)
        let level = need(record.level, "level")
        let unilateral = need(record.unilateral, "unilateral")
        let tempo = need(record.tempo, "tempo")
        let dose = need(record.defaultDose, "defaultDose")
        let cues = need(record.cues, "cues")
        let faults = need(record.faults, "faults")
        let equipmentNames = need(record.equipment, "equipment")
        let equipment = equipmentNames?.compactMap(Equipment.init(rawValue:))

        if let name { require(!isBlank(name), "name") }
        if let level { require((1...5).contains(level), "level") }
        if let equipment, let equipmentNames {
            require(!equipment.isEmpty && equipment.count == equipmentNames.count
                        && (equipment == [.none] || !equipment.contains(.none)), "equipment")
        }
        if let cues {
            if !(2...4).contains(cues.count) { found.append(.cueCount(id, count: cues.count)) }
            require(!cues.contains(where: isBlank), "cues")
        }
        if let faults { require(!faults.isEmpty && !faults.contains(where: isBlank), "faults") }
        if let tempo { require(tempo.isUsable, "tempo") }
        if let dose {
            require((1...5).contains(dose.sets) && (1...500).contains(dose.amount), "defaultDose")
            if let tempo, dose.unit != .seconds { require(tempo.secondsPerRep > 0, "tempo") }
        }

        let loads = readLoads(record.loads, id: id, issues: &found)
        let muscles = readMuscles(record.muscles, id: id, issues: &found)
        let intervalUse = need(record.intervalUse, "intervalUse")
        if intervalUse == true, let level, let unilateral, let tempo, let loads {
            let isFit = level <= 3 && !unilateral && tempo.secondsPerRep <= 3 && loads[.impact] <= 2
                && [.ankleInversionRisk, .lateralCutting, .kneeShearLoad, .spinalFlexionLoad].allSatisfy { loads[$0] <= 1 }
            if !isFit { found.append(.unfitForIntervals(id)) }
        }

        issues += found
        guard found.isEmpty, let name, let track, let pattern, let equipment, let level, let unilateral, let tempo, let dose,
            let cues, let faults, let loads, let muscles, let intervalUse
        else { return nil }
        return Exercise(
            id: id, name: name, track: track, pattern: pattern, equipment: equipment, level: level, unilateral: unilateral,
            tempo: tempo, defaultDose: dose, cues: cues, faults: faults, loads: loads, muscles: muscles,
            intervalUse: intervalUse, isStretch: record.isStretch ?? false, progressionOf: record.progressionOf, regressionOf: record.regressionOf, media: record.media ?? MediaRef())
    }

    private func readLoads(_ raw: [String: Int]?, id: String, issues: inout [LibraryIssue]) -> JointLoads? {
        let raw = raw ?? [:]
        var loads: [LoadKind: Int] = [:]
        for name in raw.keys.sorted() where LoadKind(rawValue: name) == nil { issues.append(.unknownLoad(id, load: name)) }
        for kind in LoadKind.allCases {
            guard let value = raw[kind.rawValue] else {
                issues.append(.missingLoad(id, load: kind.rawValue))
                continue
            }
            if !LoadKind.scale.contains(value) { issues.append(.loadOutOfRange(id, load: kind.rawValue, value: value)) }
            loads[kind] = value
        }
        return JointLoads(loads)
    }

    private func readMuscles(_ raw: [String: [String]]?, id: String, issues: inout [LibraryIssue]) -> Muscles? {
        guard let raw, let primaryNames = raw["primary"], let secondaryNames = raw["secondary"] else {
            issues.append(.missingField(id, field: "muscles"))
            return nil
        }
        let primary = primaryNames.compactMap(Muscle.init(rawValue:))
        let secondary = secondaryNames.compactMap(Muscle.init(rawValue:))
        let all = primary + secondary
        guard raw.count == 2, all.count == primaryNames.count + secondaryNames.count, Set(all).count == all.count,
            (1...3).contains(primary.count)
        else {
            issues.append(.badValue(id, field: "muscles"))
            return nil
        }
        return Muscles(primary: primary, secondary: secondary)
    }

    private func isBlank(_ text: String) -> Bool { !text.contains { !$0.isWhitespace } }

    // MARK: Banned terms

    private func bannedTerms(in record: ExerciseRecord, id: String) -> [LibraryIssue] {
        let texts = ([id, record.name ?? ""] + (record.cues ?? []) + (record.faults ?? [])).map(LibraryValidator.words)
        return bannedTerms.filter { term in texts.contains { LibraryValidator.words($0, contain: term.words) } }
            .map { .bannedTerm(id, term: $0.text) }
    }

    static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// Whole words only, ignoring case and punctuation. Terms of several words are also found when run together.
    static func words(_ text: [String], contain term: [String]) -> Bool {
        guard let first = term.first else { return false }
        for start in text.indices where text[start] == first && text[start...].starts(with: term) { return true }
        guard term.count > 1 else { return false }
        let joined = term.joined()
        return text.contains { $0.contains(joined) }
    }

    // MARK: Links

    private func linkIssues(in records: [ExerciseRecord]) -> [LibraryIssue] {
        let byID = Dictionary(records.compactMap { record in record.id.map { ($0, record) } }) { first, _ in first }
        var issues: [LibraryIssue] = []
        for record in records {
            guard let id = record.id else { continue }
            if let easier = record.progressionOf {
                if let target = byID[easier] {
                    // Several exercises may step down to one. That one must still name a main path up.
                    if target.regressionOf == nil { issues.append(.unmatchedLink(id, to: easier)) }
                } else {
                    issues.append(.brokenLink(id, field: "progressionOf", to: easier))
                }
            }
            if let harder = record.regressionOf {
                if let target = byID[harder] {
                    if target.progressionOf != id { issues.append(.unmatchedLink(id, to: harder)) }
                } else {
                    issues.append(.brokenLink(id, field: "regressionOf", to: harder))
                }
            }
        }
        return issues
    }

    private func graphIssues(in exercises: [Exercise]) -> [LibraryIssue] {
        let byID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.id, $0) })
        var issues: [LibraryIssue] = []
        for exercise in exercises {
            var chain = [exercise]
            while let next = chain.last?.progressionOf.flatMap({ byID[$0] }) {
                if chain.contains(where: { $0.id == next.id }) {
                    issues.append(.progressionLoop(exercise.id))
                    break
                }
                chain.append(next)
            }
            if let easier = exercise.progressionOf.flatMap({ byID[$0] }),
                easier.level > exercise.level || easier.loads[.impact] > exercise.loads[.impact] {
                issues.append(.easierIsHarder(exercise.id, easier: easier.id))
            }
            for table in tables.tables {
                let caps = table.caps[.protect]!
                if !chain.contains(where: { step in caps.allSatisfy { step.loads[$0.key] <= $0.value } }) {
                    issues.append(.noSafeStepDown(exercise.id, injuryType: table.injuryType))
                }
            }
        }
        let universal = exercises.filter { $0.loads.isAllZero && Set($0.equipment).isSubset(of: Equipment.alwaysAvailable) }
        if !universal.contains(where: { $0.track == .mobility && !$0.isStretch }) { issues.append(.noUniversalFallback("mobility")) }
        if !universal.contains(where: { $0.pattern == .balance }) { issues.append(.noUniversalFallback("balance")) }
        return issues
    }
}
