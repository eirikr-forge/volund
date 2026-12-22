import Foundation
import Testing

@testable import Core

@Suite struct EligibilityTests {
    private func limits(_ regions: [InjuryRegion], ready: Bool = true, reductions: [Joint: Int] = [:]) -> Limits {
        Limits(
            injuries: InjuryProfile(regions: regions), tables: Fixture.tables, isReadyForHighImpact: ready,
            impactReductions: reductions)
    }

    private func exercise(_ loads: [LoadKind: Int]) -> Exercise {
        Exercise(
            id: "made-up", name: "Made up", track: .strength, pattern: .squat, equipment: [.none], level: 1, unilateral: false,
            tempo: Tempo(eccentric: 1, pauseBottom: 0, concentric: 1, pauseTop: 0), defaultDose: Dose(sets: 1, amount: 1, unit: .reps),
            cues: [], faults: [], loads: JointLoads(LoadKind.allCases.reduce(into: loads) { $0[$1] = $0[$1] ?? 0 })!,
            progressionOf: nil, regressionOf: nil, media: MediaRef())
    }

    /// Every exercise, every joint, every phase, every load: blocked by exactly the loads above the cap.
    @Test func everyCapBlocksEveryExerciseAboveIt() {
        var checked = 0
        for joint in Joint.allCases {
            for phase in Phase.allCases {
                let caps = joint.group == .ankle
                    ? Fixture.ankleTable[phase]! : Fixture.tables.tables.first { $0.group == joint.group }!.caps[phase]!
                let limits = limits([Fixture.region(joint, phase)])
                for exercise in Fixture.library.exercises {
                    let blocked = Set(limits.blockers(for: exercise).compactMap { blocker -> LoadKind? in
                        guard case .overLimit(let limit, let load) = blocker else { return nil }
                        must(limit.joint == joint && limit.origin == .phase && load > limit.value)
                        return limit.load
                    })
                    for load in LoadKind.allCases {
                        let shouldBlock = caps[load].map { exercise.loads[load] > $0 } ?? false
                        must(blocked.contains(load) == shouldBlock, "\(exercise.id) \(joint) \(phase) \(load)")
                        checked += 1
                    }
                    must(limits.allows(exercise) == blocked.isEmpty)
                }
            }
        }
        #expect(checked == 9 * 4 * Fixture.library.exercises.count * 9)
    }

    /// The same with made-up exercises, so no load value is missed because the library happens not to use it.
    @Test func everyLoadValueIsJudgedOnItsOwn() {
        for joint in Joint.allCases {
            for phase in Phase.allCases {
                let region = Fixture.region(joint, phase)
                let caps = Fixture.tables.table(for: region.injuryType)!.caps[phase]!
                for load in LoadKind.allCases {
                    for value in LoadKind.scale {
                        must(limits([region]).allows(exercise([load: value])) == (value <= caps[load] ?? 3), "\(joint) \(phase) \(load) \(value)")
                    }
                }
            }
        }
    }

    /// Every pair of joints in every pair of phases: an exercise must satisfy both.
    @Test(arguments: Phase.allCases, Phase.allCases)
    func severalInjuriesAllCount(first: Phase, second: Phase) {
        for a in Joint.allCases {
            for b in Joint.allCases where a != b {
                let regions = [Fixture.region(a, first), Fixture.region(b, second)]
                let limits = limits(regions)
                for exercise in Fixture.library.exercises {
                    must(limits.allows(exercise) == Fixture.isSafe(exercise, regions, ready: true))
                }
            }
        }
    }

    @Test func anInjuryBlocksBothSidesAlike() {
        for phase in Phase.allCases {
            let pairs: [(Joint, Joint)] = [
                (.leftAnkle, .rightAnkle), (.leftKnee, .rightKnee), (.leftHip, .rightHip), (.leftShoulder, .rightShoulder),
            ]
            for (left, right) in pairs {
                for exercise in Fixture.library.exercises {
                    must(limits([Fixture.region(left, phase)]).allows(exercise) == limits([Fixture.region(right, phase)]).allows(exercise))
                }
            }
        }
    }

    /// Every phase, load and personal limit: it can tighten, never loosen.
    @Test func aPersonalLimitOnlyTightens() {
        for joint in Joint.allCases {
            for phase in Phase.allCases {
                for load in LoadKind.allCases {
                    for value in -1...5 {
                        var region = Fixture.region(joint, phase)
                        region.setUserCap(value, for: load)
                        let phaseCap = Fixture.tables.phaseCaps(for: region)[load] ?? 3
                        let effective = min(phaseCap, max(0, min(3, value)))
                        for amount in LoadKind.scale {
                            must(limits([region]).allows(exercise([load: amount])) == (amount <= effective))
                        }
                    }
                }
            }
        }
    }

    @Test func highImpactNeedsTheReadinessTestsForEveryone() {
        for mix in Fixture.injuryMixes {
            for exercise in Fixture.library.exercises where exercise.loads[.impact] == 3 {
                let notReady = limits(mix, ready: false)
                must(!notReady.allows(exercise))
                must(notReady.blockers(for: exercise).contains(.readiness))
            }
        }
    }

    /// An injury type the app does not know, or one that belongs to another joint, must never open anything.
    @Test func anUnknownInjuryGetsTheStrictestCaps() {
        for phase in Phase.allCases {
            let damaged: [(Joint, String)] = [(.leftAnkle, "typo"), (.leftKnee, "ankle-lateral-ligament"), (.lowerBack, "")]
            for (joint, type) in damaged {
                let region = InjuryRegion(joint: joint, injuryType: type, phase: phase, phaseStarted: Fixture.start)
                for exercise in Fixture.library.exercises {
                    let expected = Fixture.tables.tables.allSatisfy { table in
                        table.caps[.protect]!.allSatisfy { exercise.loads[$0.key] <= $0.value }
                    }
                    must(limits([region]).allows(exercise) == expected, "\(exercise.id)")
                }
                must(Fixture.engine.gates.status(of: region, tests: [], sessions: [], now: Fixture.start)?.isOpen != true)
            }
        }
    }

    @Test func painLowersImpactFromWhateverAppliesToday() {
        for ready in [true, false] {
            for phase in Phase.allCases {
                for steps in 0...4 {
                    let cap = Fixture.ankleTable[phase]![.impact]!
                    let open = ready ? 3 : 2
                    let expected = steps == 0 ? min(cap, open) : max(0, min(cap, open) - steps)
                    let limits = limits([Fixture.region(.leftAnkle, phase)], ready: ready, reductions: [.leftAnkle: steps])
                    for impact in LoadKind.scale { must(limits.allows(exercise([.impact: impact])) == (impact <= expected)) }
                }
            }
            // A joint with no injury is protected too.
            let limits = limits([], ready: ready, reductions: [.rightKnee: 1])
            must(limits.allows(exercise([.impact: ready ? 2 : 1])))
            must(!limits.allows(exercise([.impact: ready ? 3 : 2])))
        }
    }

    @Test func aTagOutsideTheScaleOrMissingCannotExist() {
        must(JointLoads([:]) == nil)
        must(JointLoads(Dictionary(uniqueKeysWithValues: LoadKind.allCases.map { ($0, 4) })) == nil)
        must(JointLoads(Dictionary(uniqueKeysWithValues: LoadKind.allCases.dropLast().map { ($0, 0) })) == nil)
    }
}

@Suite struct SubstitutionTests {
    private func substitution(_ regions: [InjuryRegion], _ equipment: Set<Equipment>, level: Int) -> Substitution {
        let record = Fixture.record(regions, equipment: equipment, level: level)
        let adaptation = Fixture.engine.adaptation(for: record)
        let limits = Fixture.engine.limits(for: record, now: Fixture.start)
        return Substitution(
            library: Fixture.library,
            availability: Availability(record: record, limits: limits, adaptation: adaptation, library: Fixture.library, config: Fixture.config))
    }

    /// Every exercise, injury mix and set of equipment: the answer is an exercise that is safe and possible, found in
    /// the order the rules ask for, or a clear "none available".
    @Test(arguments: [1, 3, 5]) func aSwapIsAlwaysAllowedOrClearlyNone(level: Int) {
        for regions in Fixture.injuryMixes {
            for equipment in [[], Set(Equipment.allCases), [.band, .step], [.rope, .pullUpBar]] as [Set<Equipment>] {
                let substitution = substitution(regions, equipment, level: level)
                func usable(_ e: Exercise) -> Bool {
                    // Whatever lands is earned step by step, whichever track it is in.
                    let isFree = e.level <= (e.track == .bounce || e.track == .rope || e.loads[.impact] > 0 ? min(level, 2) : level)
                    return Fixture.isSafe(e, regions, ready: false) && isFree
                        && e.equipment.allSatisfy { equipment.contains($0) || $0 == .none || $0 == .wall }
                }
                for exercise in Fixture.library.exercises {
                    switch substitution.resolve(exercise) {
                    case .asPlanned(let same):
                        must(same == exercise && usable(exercise))
                    case .swapped(let other, let swap):
                        must(!usable(exercise) && usable(other) && other.id != exercise.id)
                        must(swap.from == exercise.id && swap.to == other.id && swap.reason.text.hasPrefix("Swapped: "))
                        if let rung = Fixture.library.chainDown(from: exercise).first(where: usable) {
                            must(other == rung)
                        } else {
                            must(other.pattern == exercise.pattern && other.track == exercise.track)
                            let closest = Fixture.library.exercises
                                .filter { $0.pattern == exercise.pattern && $0.track == exercise.track && usable($0) }
                                .map { abs($0.level - exercise.level) }.min()
                            must(abs(other.level - exercise.level) == closest)
                        }
                    case .noneAvailable(let reason):
                        must(!usable(exercise) && !Fixture.library.chainDown(from: exercise).contains(where: usable))
                        must(!Fixture.library.exercises.contains {
                            $0.pattern == exercise.pattern && $0.track == exercise.track && usable($0)
                        })
                        must(reason.text.contains(exercise.name))
                    }
                }
            }
        }
    }

    @Test func theReasonReadsLikeTheSpec() throws {
        let substitution = substitution([Fixture.region(.leftAnkle, .rebuild)], Set(Equipment.allCases), level: 3)
        let pogo = try #require(Fixture.library["pogo-hops"])
        let result = substitution.resolve(pogo)
        must(result.exercise?.id == "snap-down")
        must(result.swap?.reason.text == "Swapped: landing load too high for your left ankle this phase")
    }

    @Test func aTakenExerciseIsNotOfferedAgain() throws {
        let substitution = substitution([Fixture.region(.leftAnkle, .rebuild)], Set(Equipment.allCases), level: 3)
        let pogo = try #require(Fixture.library["pogo-hops"])
        must(substitution.resolve(pogo, avoiding: ["snap-down"]).exercise?.id == "jump-prep-squat")
        must(substitution.resolve(pogo, avoiding: ["snap-down", "jump-prep-squat"]).exercise == nil)
    }

    @Test func theSwapButtonOffersAllowedExercisesOnly() {
        for regions in Fixture.injuryMixes {
            let record = Fixture.record(regions, equipment: [.step], level: 3)
            let session = Fixture.engine.makeSession(for: record, request: Fixture.request(.standard, checkIn: Fixture.checkIn(regions, 0))).session
            for item in session.items {
                for option in Fixture.engine.alternatives(to: item.exerciseID, in: session, for: record, now: Fixture.start) {
                    must(Fixture.isSafe(option, regions, ready: false))
                    must(!session.items.contains { $0.exerciseID == option.id })
                    must(Set(option.equipment).isSubset(of: [.step, .none, .wall]))
                }
            }
        }
    }
}
