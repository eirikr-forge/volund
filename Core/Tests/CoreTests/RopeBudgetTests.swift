import Foundation
import Testing

@testable import Core

@Suite struct RopeBudgetTests {
    private let monday = LocalDay(Fixture.start, in: Fixture.utc)

    private func skipping(_ contacts: Int, day: Int, finished: Bool = true, logged: Bool = true) -> Session {
        let item = WorkItem(
            exerciseID: "rope-alternate-step", track: .rope, dose: Dose(sets: 1, amount: contacts, unit: .footContacts),
            tempo: Tempo(eccentric: 0.25, pauseBottom: 0, concentric: 0.25, pauseTop: 0), sides: 1, restSeconds: 30, slot: nil,
            isFullDose: true, swap: nil, reasons: [], performed: logged ? [SetResult(amount: contacts, atTempo: true)] : [])
        return Session(
            id: UUID(), date: Fixture.date(Double(day)), day: monday + day, length: .short, blocks: [Block(kind: .spring, items: [item])],
            preCheckIn: CheckIn(painByRegion: [:]), completedFully: finished)
    }

    private func budget(_ sessions: [Session], day: Int) -> RopeBudget {
        RopeBudget(sessions: sessions, day: monday + day, config: Fixture.config.rope)
    }

    @Test func theFirstWeekAllows300() {
        #expect(monday.weekday == .monday)
        let empty = budget([], day: 0)
        #expect(empty.allowance == 300 && empty.remaining == 300 && empty.sessionLimit == 150)
        #expect(budget([skipping(100, day: 0), skipping(50, day: 6)], day: 6).remaining == 150)
        #expect(budget([skipping(500, day: 0)], day: 1).remaining == 0)
    }

    @Test func eachWeekMayGrowByATenthOfWhatWasDone() {
        #expect(budget([skipping(300, day: 0)], day: 7).allowance == 330)
        #expect(budget([skipping(300, day: 0), skipping(330, day: 7)], day: 14).allowance == 363)
        // Doing more than allowed earns nothing extra.
        #expect(budget([skipping(900, day: 0)], day: 7).allowance == 330)
        // A light week or a week off goes back to the first-week allowance.
        #expect(budget([skipping(40, day: 0)], day: 7).allowance == 300)
        #expect(budget([skipping(300, day: 0), skipping(330, day: 7)], day: 21).allowance == 300)
    }

    @Test func aWeekEndsOnSunday() {
        #expect(budget([skipping(120, day: 6)], day: 7).used == 0)
        #expect(budget([skipping(120, day: 7)], day: 13).used == 120)
        #expect(budget([skipping(120, day: 9)], day: 8).used == 0)  // a later day is not counted yet
    }

    @Test func whatWasLoggedIsWhatCounts() {
        #expect(budget([skipping(200, day: 0, logged: false)], day: 0).used == 200)
        #expect(budget([skipping(200, day: 0, finished: false, logged: false)], day: 0).used == 0)
        #expect(budget([skipping(200, day: 0, finished: false)], day: 0).used == 200)
    }

    @Test func aDoseIsCutToFitOrLeftOut() {
        let dose = Dose(sets: 2, amount: 50, unit: .footContacts)
        func fit(_ used: Int, planned: Int = 0, sides: Int = 1) -> Dose? {
            budget(used == 0 ? [] : [skipping(used, day: 0)], day: 1)
                .fit(dose, sides: sides, contactsAlreadyPlanned: planned, smallestSet: 20)
        }
        #expect(fit(0) == dose && fit(200) == dose)
        #expect(fit(201)?.sets == 1 && fit(255)?.amount == 40)
        #expect(fit(281) == nil && fit(300) == nil && fit(900) == nil)
        #expect(fit(0, planned: 100)?.sets == 1 && fit(0, planned: 140) == nil)
        for used in 0...320 {
            for sides in 1...2 {
                if let fitted = fit(used, sides: sides) { #expect(fitted.sets * fitted.amount * sides <= max(0, 300 - used)) }
            }
        }
    }

    @Test func twoFootBouncingWaitsForReload() {
        let bounce = Fixture.library["rope-basic-bounce"]!
        for phase in Phase.allCases {
            let limits = Fixture.engine.limits(for: Fixture.record([Fixture.region(.leftAnkle, phase)]), now: Fixture.start)
            #expect(limits.allows(bounce) == (phase >= .reload))
        }
    }
}
