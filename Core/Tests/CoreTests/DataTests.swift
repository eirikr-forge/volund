import ContentPolicy
import Foundation
import Testing

@testable import Core

@Suite struct DataTests {
    // MARK: The bundled library

    @Test func everySeedExerciseIsThere() {
        let seeds = """
            tibialis-raise-wall backward-walking slant-board-squat split-squat-heel-elevated split-squat-full step-up-low
            heel-elevated-step-up reverse-nordic-partial nordic-band-assisted wall-sit
            single-leg-balance-eyes-open single-leg-balance-eyes-closed single-leg-balance-cushion banded-eversion banded-inversion
            double-leg-calf-raise single-leg-calf-raise single-leg-calf-raise-slow heel-walk toe-walk
            pogo-hops pogo-hops-single-leg broad-jump box-jump-step-down lateral-bound depth-drop vertical-jump
            dead-bug bird-dog side-plank copenhagen-plank-short hollow-hold pallof-press single-leg-rdl
            ankle-rocks couch-stretch hip-switches jefferson-curl thoracic-rotation sun-salutation
            rope-handle-rhythm rope-side-swings rope-alternate-step rope-basic-bounce rope-boxer-skip rope-high-knees rope-double-unders
            push-up pike-push-up inverted-row pull-up hip-thrust single-leg-glute-bridge squat
            """.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(seeds.filter { Fixture.library[$0] == nil } == [])
        #expect((110...125).contains(Fixture.library.exercises.count))
    }

    @Test func cuesAreShortEnoughToSpeakDuringASet() {
        for exercise in Fixture.library.exercises {
            #expect((2...4).contains(exercise.cues.count), "\(exercise.id)")
            #expect(exercise.cues.allSatisfy { $0.count <= 60 && $0.hasSuffix(".") }, "\(exercise.id)")
            #expect(Set(exercise.cues).count == exercise.cues.count && exercise.faults.count >= 2, "\(exercise.id)")
        }
    }

    @Test func impactTagsMatchTheScaleInTheSpec() {
        // Moderate is hopping, high is jumping for distance or height, dropping and sprinting.
        for id in ["pogo-hops", "pogo-hops-single-leg", "box-jump-step-down", "rope-basic-bounce", "rope-boxer-skip"] {
            #expect(Fixture.library[id]!.loads[.impact] == 2, "\(id)")
        }
        for id in ["depth-drop", "broad-jump", "lateral-bound", "vertical-jump", "rope-double-unders", "rope-high-knees"] {
            #expect(Fixture.library[id]!.loads[.impact] == 3, "\(id)")
        }
        // Whatever leaves the ground is tagged as a landing: nothing in the jump pattern hides an impact of 0
        // unless both feet stay down.
        let grounded: Set = ["jump-prep-squat", "rope-handle-rhythm", "rope-side-swings"]
        for exercise in Fixture.library.exercises where exercise.pattern == .jump {
            #expect((exercise.loads[.impact] == 0) == grounded.contains(exercise.id), "\(exercise.id)")
        }
    }

    @Test func everyTrackHasAStartingPointForEveryInjury() {
        for track in Track.allCases {
            #expect(Fixture.library.exercises.contains { exercise in
                exercise.track == track && exercise.level == 1
                    && Fixture.tables.strictest.allSatisfy { exercise.loads[$0.key] <= $0.value }
            }, "\(track)")
        }
    }

    @Test func everyChainReachesAnExerciseSafeForEveryInjuryAtOnce() {
        for exercise in Fixture.library.exercises {
            let chain = [exercise] + Fixture.library.chainDown(from: exercise)
            #expect(chain.contains { step in Fixture.tables.strictest.allSatisfy { step.loads[$0.key] <= $0.value } }, "\(exercise.id)")
        }
    }

    // MARK: Cap tables and config

    @Test func ankleTableIsExactlyTheSpec() throws {
        let table = try #require(Fixture.tables.table(for: "ankle-lateral-ligament"))
        #expect(table.caps == Fixture.ankleTable)
        #expect(table.basis == .specified)
        #expect(table.gates == [
            .rebuild: [.test(.painFreeWalk, minimum: 1, maximumPain: 0), .calmSessions(count: 3, maximumPain: 2)],
            .reload: [
                .test(.singleLegCalfRaises, minimum: 20, maximumPain: 2), .test(.singleLegBalanceEyesOpen, minimum: 30, maximumPain: 2),
            ],
            .returnToSport: [
                .test(.singleLegCalfRaises, minimum: 25, maximumPain: 2), .test(.singleLegBalanceEyesClosed, minimum: 30, maximumPain: 2),
                .test(.singleLegHops, minimum: 20, maximumPain: 0), .clinicianClearance,
            ],
        ])
    }

    @Test func everyOtherTableIsLabelledATrainingDefault() {
        #expect(Set(Fixture.tables.tables.map(\.group)) == Set(JointGroup.allCases))
        #expect(Fixture.tables.tables.filter { $0.basis == .specified }.map(\.injuryType) == ["ankle-lateral-ligament"])
    }

    @Test func thresholdsAreTheOnesInTheSpec() {
        let config = Fixture.config
        #expect(config.readiness == [
            .init(test: .singleLegCalfRaises, minimum: 25, maximumPain: 2),
            .init(test: .singleLegBalanceEyesClosed, minimum: 30, maximumPain: 2),
        ])
        #expect(config.pain == .init(
            riseThatLowersImpact: 2, morningThatLowersImpact: 4, morningThatSuggestsMobility: 6, calmLevel: 1, calmSessionsToProgress: 3))
        #expect(config.overload.maximumPain == 2 && config.overload.sessionsBeforeIncrease == 2)
        #expect(config.rope.firstWeekContacts == 300 && config.rope.weeklyGrowthPercent == 10)
        #expect(config.rotation.blockDays == 28 && config.rotation.accessoryGapSessions == 3)
        #expect(config.streak == .init(graceDays: 2, windowDays: 14, minimumSessionSeconds: 420, comebackDays: 2, comebackEveryDays: 30))
    }

    @Test(arguments: [
        ("\"weeklyGrowthPercent\": 10", "\"weeklyGrowthPercent\": 11"),
        ("\"morningThatLowersImpact\": 4", "\"morningThatLowersImpact\": 11"),
        ("\"morningThatLowersImpact\": 4", "\"morningThatLowersImpact\": 2"),
        ("\"calmSessionsToProgress\": 3", "\"calmSessionsToProgress\": 0"),
        ("\"transitionSeconds\": 12", "\"transitionSeconds\": 0"),
        ("\"testsValidForDays\": 60", "\"testsValidForDays\": 0"),
        ("\"verticalJump\": 2,", ""),
        ("\"low\": 187, \"aim\": 190", "\"low\": 191, \"aim\": 190"),
    ])
    func aConfigThatDisablesARuleIsRefused(change: (from: String, to: String)) throws {
        let text = String(decoding: try Engine.file("engine-config"), as: UTF8.self)
        let changed = text.replacingOccurrences(of: change.from, with: change.to)
        #expect(changed != text)
        #expect(throws: DataError.self) { try EngineConfig(data: Data(changed.utf8)) }
    }

    @Test func damagedCapTablesAreRefused() throws {
        let good = Fixture.tables.tables
        func refused(_ change: (inout CapTable) -> Void) -> Bool {
            var tables = good
            change(&tables[0])
            return (try? CapTables(tables: tables)) == nil
        }
        #expect(!refused { _ in })
        for phase in Phase.allCases {
            #expect(refused { $0.caps[phase] = nil })
            #expect(refused { $0.caps[phase]![.impact] = nil })
            #expect(refused { $0.caps[phase]![.impact] = 4 })
            #expect(refused { $0.caps[phase]![.impact] = -1 })
            if phase > .protect {
                #expect(refused { $0.gates[phase] = nil })
                #expect(refused { $0.gates[phase] = [] })
                #expect(refused { $0.gates[phase]!.append(.test(.painFreeWalk, minimum: 0, maximumPain: 0)) })
                #expect(refused { $0.gates[phase]!.append(.calmSessions(count: 0, maximumPain: 0)) })
            }
        }
        #expect(refused { $0.caps[.protect]![.impact] = 2 })
        #expect(refused { $0.gates[.returnToSport]!.removeAll { $0 == .clinicianClearance } })
        #expect(refused { $0.injuryType = good[1].injuryType })
        #expect((try? CapTables(tables: [])) == nil)
    }

    // MARK: The validator

    private typealias JSON = [String: Any]

    /// The bundled file, read once.
    nonisolated(unsafe) private static let file: [JSON] = {
        let file = try! JSONSerialization.jsonObject(with: Engine.file("exercises")) as! JSON
        return file["exercises"] as! [JSON]
    }()
    private static let records = file.map(record)

    private static func record(_ json: JSON) -> ExerciseRecord {
        try! JSONDecoder().decode(ExerciseRecord.self, from: JSONSerialization.data(withJSONObject: json))
    }

    /// Every problem found after changing one exercise of the bundled file.
    private func issues(changing id: String, _ change: (inout JSON) -> Void) throws -> [LibraryIssue] {
        let index = Self.file.firstIndex { $0["id"] as? String == id }!
        var json = Self.file[index]
        change(&json)
        var records = Self.records
        records[index] = Self.record(json)
        return try refusal { try ExerciseLibrary(records: records, tables: Fixture.tables, bannedTerms: ContentPolicy.bannedTerms()) }
    }

    /// The same for changes to several exercises, through the whole file as the app reads it.
    private func issues(_ change: (inout [JSON]) -> Void) throws -> [LibraryIssue] {
        var exercises = Self.file
        change(&exercises)
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "exercises": exercises] as JSON)
        return try refusal { try ExerciseLibrary(data: data, tables: Fixture.tables, bannedTerms: ContentPolicy.bannedTerms()) }
    }

    private func refusal(_ load: () throws -> ExerciseLibrary) throws -> [LibraryIssue] {
        do {
            _ = try load()
            return []
        } catch let refused as LibraryRefused {
            #expect(!refused.description.isEmpty)
            return refused.issues
        }
    }

    @Test func theBundledLibraryPasses() throws { #expect(try issues { _ in } == []) }

    @Test(arguments: LoadKind.allCases) func everyMissingLoadTagIsRefused(load: LoadKind) throws {
        for exercise in Fixture.library.exercises {
            let found = try issues(changing: exercise.id) { json in
                var loads = json["loads"] as! JSON
                loads[load.rawValue] = nil
                json["loads"] = loads
            }
            #expect(found.contains(.missingLoad(exercise.id, load: load.rawValue)))
        }
    }

    @Test func badLoadsAreRefused() throws {
        func withLoads(_ change: (inout JSON) -> Void) throws -> [LibraryIssue] {
            try issues(changing: "squat") { json in
                var loads = json["loads"] as! JSON
                change(&loads)
                json["loads"] = loads
            }
        }
        #expect(try withLoads { $0["impact"] = 4 }.contains(.loadOutOfRange("squat", load: "impact", value: 4)))
        #expect(try withLoads { $0["impact"] = -1 }.contains(.loadOutOfRange("squat", load: "impact", value: -1)))
        #expect(try withLoads { $0["impcat"] = 0 }.contains(.unknownLoad("squat", load: "impcat")))
        #expect(try issues(changing: "squat") { $0["loads"] = nil }.count == LoadKind.allCases.count)
    }

    @Test func brokenLinksAreRefused() throws {
        #expect(try issues(changing: "squat") { $0["progressionOf"] = "gone" }
            .contains(.brokenLink("squat", field: "progressionOf", to: "gone")))
        #expect(try issues(changing: "squat") { $0["regressionOf"] = "gone" }
            .contains(.brokenLink("squat", field: "regressionOf", to: "gone")))
        #expect(try issues(changing: "squat") { $0["regressionOf"] = "push-up" }.contains(.unmatchedLink("squat", to: "push-up")))
        #expect(try issues(changing: "box-squat-high") { $0["regressionOf"] = nil }
            .contains(.unmatchedLink("squat", to: "box-squat-high")))
        // Removing any exercise that others link to breaks the library.
        let linked = Set(Fixture.library.exercises.flatMap { [$0.progressionOf, $0.regressionOf].compactMap { $0 } })
        for exercise in Fixture.library.exercises where linked.contains(exercise.id) {
            #expect(try !issues { all in all.removeAll { $0["id"] as? String == exercise.id } }.isEmpty, "\(exercise.id)")
        }
    }

    @Test func loopsAreRefused() throws {
        let found = try issues { all in
            func set(_ id: String, _ easier: String, _ harder: String) {
                let index = all.firstIndex { $0["id"] as? String == id }!
                all[index]["progressionOf"] = easier
                all[index]["regressionOf"] = harder
                all[index]["level"] = 1
            }
            set("dead-bug", "hollow-hold", "hollow-hold")
            set("hollow-hold", "dead-bug", "dead-bug")
        }
        #expect(found.contains(.progressionLoop("dead-bug")) && found.contains(.progressionLoop("hollow-hold")))
        #expect(try !issues(changing: "bird-dog") { $0["progressionOf"] = "bird-dog"; $0["regressionOf"] = "bird-dog" }.isEmpty)
    }

    @Test func cueCountsOutsideTwoToFourAreRefused() throws {
        for count in [0, 1, 5, 6] {
            #expect(try issues(changing: "squat") { $0["cues"] = Array(repeating: "Stand tall.", count: count) }
                == [.cueCount("squat", count: count)])
        }
        for count in 2...4 {
            #expect(try issues(changing: "squat") { $0["cues"] = Array(repeating: "Stand tall.", count: count) } == [])
        }
    }

    @Test func aChainThatCannotStepDownToProtectIsRefused() throws {
        // Every starting exercise, made unsafe for the ankle in protect.
        for root in Fixture.library.exercises where root.progressionOf == nil {
            let found = try issues(changing: root.id) { json in
                var loads = json["loads"] as! JSON
                loads["lateralCutting"] = 1
                json["loads"] = loads
            }
            for table in Fixture.tables.tables where table.caps[.protect]![.lateralCutting] == 0 {
                #expect(found.contains(.noSafeStepDown(root.id, injuryType: table.injuryType)), "\(root.id)")
            }
        }
    }

    @Test func anEasierExerciseMustBeEasier() throws {
        #expect(try issues(changing: "box-squat-high") { $0["level"] = 5 }
            .contains(.easierIsHarder("squat", easier: "box-squat-high")))
        #expect(try issues(changing: "side-plank-knees") { json in
            var loads = json["loads"] as! JSON
            loads["impact"] = 1
            json["loads"] = loads
        }.contains(.easierIsHarder("side-plank", easier: "side-plank-knees")))
    }

    @Test(arguments: ["name", "cues", "faults"]) func bannedNamesAndClaimsAreRefusedWhereverTheyAppear(field: String) throws {
        for term in try ContentPolicy.bannedTerms() {
            let found = try issues(changing: "squat") { json in
                switch field {
                case "name": json[field] = "The \(term.uppercased()) Squat"
                case "cues": json[field] = ["Stand tall.", "Do it like \(term)!"]
                default: json[field] = ["Not \(term.lowercased())"]
                }
            }
            #expect(found.contains(.bannedTerm("squat", term: term)))
        }
    }

    @Test func bannedTermsAreMatchedAsWholeWords() {
        func text(_ text: String, uses term: String) -> Bool {
            LibraryValidator.words(LibraryValidator.words(text), contain: LibraryValidator.words(term))
        }
        #expect(text("knees-over-toes", uses: "Knees Over Toes") && text("Like #KneesOverToes", uses: "Knees Over Toes"))
        #expect(!text("Knees over your second toes.", uses: "Knees Over Toes"))
        #expect(!text("healthy", uses: "heal") && !text("", uses: "heal") && !text("heal", uses: ""))
    }

    @Test func everyRequiredFieldIsRequired() throws {
        for field in ["name", "track", "pattern", "equipment", "level", "unilateral", "tempo", "defaultDose", "cues", "faults", "muscles", "intervalUse"] {
            #expect(try issues(changing: "squat") { $0[field] = nil }.contains(.missingField("squat", field: field)))
        }
        #expect(try issues(changing: "squat") { $0["id"] = nil }.contains { if case .missingID = $0 { true } else { false } })
        #expect(try issues(changing: "squat") { $0["track"] = "legs" }.contains(.badValue("squat", field: "track")))
        #expect(try issues(changing: "squat") { $0["level"] = 6 }.contains(.badValue("squat", field: "level")))
        #expect(try issues(changing: "squat") { $0["equipment"] = [String]() }.contains(.badValue("squat", field: "equipment")))
        #expect(try issues(changing: "squat") { $0["equipment"] = ["none", "band"] }.contains(.badValue("squat", field: "equipment")))
        #expect(try issues(changing: "squat") { $0["equipment"] = ["sofa"] }.contains(.badValue("squat", field: "equipment")))
        #expect(try issues(changing: "bird-dog") { $0["id"] = "Bird Dog" }.contains(.badID("Bird Dog")))
        #expect(try issues { $0.append($0[0]) }.contains { if case .duplicateID = $0 { true } else { false } })
    }

    @Test func ropeLandingsMustBeCountable() throws {
        #expect(try issues(changing: "rope-basic-bounce") { $0["defaultDose"] = ["sets": 2, "amount": 30, "unit": "seconds"] }
            == [.uncountedContacts("rope-basic-bounce")])
    }

    @Test func someExercisesMustWorkForEveryone() throws {
        #expect(try issues(changing: "thoracic-rotation") { $0["equipment"] = ["band"] } == [.noUniversalFallback("mobility")])
        #expect(try issues(changing: "tandem-stance") { $0["equipment"] = ["band"] } == [.noUniversalFallback("balance")])
    }
}
