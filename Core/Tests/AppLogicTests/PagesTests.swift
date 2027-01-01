import Figure
import Foundation
import Testing

@testable import AppLogic
@testable import Core

/// The pages of 0.9: the trainer who shows today's exercise, the body that remembers, and the pictures in the lists.
@Suite struct PagesTests {
    private let engine = Setup.engine
    private var today: LocalDay { LocalDay(Setup.now, in: Setup.utc) }

    private func session(_ record: TrainingRecord, daysAgo: Int, _ exercise: String, sets: Int = 5) -> Session {
        var session = Runs.session(record)
        var item = session.items[0]
        (item.exerciseID, item.dose) = (exercise, Dose(sets: sets, amount: 10, unit: .reps))
        item.performed = Array(repeating: SetResult(amount: 10, atTempo: true), count: sets)
        session.blocks = [Block(kind: .core, items: [item])]
        (session.id, session.postCheckIn, session.nextMorningCheckIn) = (UUID(), session.preCheckIn, session.preCheckIn)
        (session.day, session.date, session.completedFully) = (today + -daysAgo, Setup.now - Double(daysAgo) * 86_400, true)
        return session
    }

    /// Whatever today is for, the trainer can show it, and stays in the picture while showing it.
    @Test func everyExerciseCanBeShown() throws {
        for id in ["squat", "childs-pose", "overhead-side-stretch", "backward-walking", "rope-basic-bounce", "lateral-bound", "dumbbells-row", "push-up"] {
            var shown = try #require(Demonstration([id], library: engine.library), "\(id)")
            var moved = 0.0
            let first = shown.shot(after: 0)
            for _ in 0..<240 {
                let shot = shown.shot(after: 1.0 / 30)
                #expect(Part.all.allSatisfy { shot.pose[$0].isUsable }, "\(id)")
                #expect(shot.centre.x == first.centre.x && shot.width == first.width && shot.height > 0)
                moved = max(moved, abs(shot.pose[.chest].place.y - first.pose[.chest].place.y) + abs(shot.pose[.chest].place.x - first.pose[.chest].place.x))
            }
            #expect(moved > 0.001, "\(id) stands still")
        }
        #expect(Demonstration(["nothing"], library: engine.library) == nil)
    }

    /// The whole session is played without a cut: from one picture to the next no part of the body jumps, and it comes round to the first again.
    @Test func theSessionIsPlayedWithoutACut() throws {
        let record = Runs.healthy
        let home = HomeToday(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine)
        let session = try #require(home.preview?.session)
        let trailer = Poster.trailer(of: session, library: engine.library)
        #expect(trailer.first == Poster.lead(of: session, library: engine.library) && (1...5).contains(trailer.count) && Set(trailer).count == trailer.count)
        #expect(trailer.allSatisfy { id in session.items.contains { $0.exerciseID == id } })
        var shown = try #require(Demonstration(["squat", "push-up", "dumbbells-row", "side-plank"], library: engine.library))
        #expect(shown.count == 4)
        let first = shown.name
        var names = [first]
        var last = shown.shot(after: 0)
        for _ in 0..<(60 * 50) {
            let shot = shown.shot(after: 1.0 / 60)
            for part in Part.all {
                #expect(shot.pose[part].isUsable)
                let way = shot.pose[part].place - last.pose[part].place
                #expect((way.x * way.x + way.y * way.y + way.z * way.z).squareRoot() < 0.09, "\(shown.name), \(part)")
            }
            #expect(shot.props.allSatisfy { (0...1).contains($0.opacity) })
            if names.last != shown.name { names.append(shown.name) }
            last = shot
        }
        #expect(names.count > 4 && Set(names).count == 4 && names[4] == first, "\(names)")
    }

    /// Lying down and standing up are quicker than the eye, and still no head and no foot leaves the picture on the way.
    @Test func theTrainerStaysInThePicture() throws {
        for pair in [["squat", "push-up"], ["push-up", "pull-up"], ["glute-bridge", "lateral-bound"], ["side-plank", "band-row"]] {
            var shown = try #require(Demonstration(pair, library: engine.library))
            for _ in 0..<(60 * 20) {
                let shot = shown.shot(after: 1.0 / 60)
                let lens = Lens(angle: shot.angle)
                let reach = max(shot.width, shot.height)
                for part in Part.all {
                    let seen = lens.see(shot.pose[part].place, centre: shot.centre, reach: reach)
                    #expect(abs(seen.y) < reach && abs(seen.x) < reach, "\(pair), \(part)")
                }
            }
        }
    }

    /// A finger turns the trainer, and the next exercise begins from its best side again.
    @Test func theTrainerCanBeTurned() throws {
        var shown = try #require(Demonstration(["squat", "push-up"], library: engine.library))
        let before = shown.shot(after: 1.0 / 60).angle
        shown.drag(by: 200)
        #expect(abs(shown.shot(after: 1.0 / 60).angle - before) > 60)
        for _ in 0..<(60 * 9) { _ = shown.shot(after: 1.0 / 60) }
        let best = try #require(Motions["push-up"]?.view.angle)
        #expect(abs((shown.shot(after: 0).angle - best).remainder(dividingBy: 360)) < 2 || shown.name != engine.library["push-up"]?.name)
    }

    @Test func theBodyCoolsFromDayToDay() {
        #expect(Warmth.left.first == 1 && zip(Warmth.left, Warmth.left.dropFirst()).allSatisfy { $0 > $1 } && Warmth.left.count == 7)
        var last = 2.0
        for days in 0..<9 {
            var record = Runs.healthy
            record.sessions = [session(record, daysAgo: days, "squat")]
            let warm = Warmth.heat(for: record, today: today, engine: engine)[.quads] ?? 0
            #expect(warm < last || (warm == 0 && last == 0), "after \(days) days")
            #expect((warm > 0) == (days < 7))
            last = warm
        }
    }

    @Test func everyBestHasAPicture() {
        var record = Runs.healthy
        record.sessions = [session(record, daysAgo: 9, "squat", sets: 2), session(record, daysAgo: 6, "push-up", sets: 2), session(record, daysAgo: 1, "push-up")]
        record.tests.append(TestResult(kind: .verticalJump, value: 41, pain: 0, date: Setup.now - 9 * 86_400))
        let bests = HistoryPage(record: record, now: Setup.now, timeZone: Setup.utc, engine: engine).bests
        #expect(!bests.isEmpty && bests.allSatisfy { engine.library[$0.exerciseID] != nil })
    }

    @Test func everyLockedExerciseHasAPicture() {
        let page = ProgressPage(record: Runs.record([Setup.injury(.leftAnkle, .protect)]), now: Setup.now, timeZone: Setup.utc, engine: engine)
        #expect(!page.locks.isEmpty)
        for group in page.locks { #expect(group.exerciseIDs.map { engine.library[$0]?.name } == group.exercises.map(Optional.some)) }
    }

    /// Words stand over what is left of the fire as well.
    @Test func wordsCanBeReadOverTheEmbers() {
        for theme in Theme.allCases {
            let stops = RoomLight.ember(in: theme)
            for stop in stops {
                #expect(ColorToken.text.color(.dark, in: theme).contrast(with: stop.color) >= 4.5)
                #expect(ColorToken.textQuiet.color(.dark, in: theme).contrast(with: stop.color) >= 4.5)
            }
            #expect(stops[0].color.contrast(with: stops[3].color) > 1.15 && stops[3].color == ColorToken.ground.color(.dark, in: theme))
        }
        #expect(PosterLight.figureEnds <= PosterLight.wordsBegin + 0.03)
    }
}
