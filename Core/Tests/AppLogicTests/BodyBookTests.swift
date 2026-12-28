import ContentPolicy
import Core
import Testing

@testable import AppLogic

/// The cards about the body and the words of training.
@Suite struct BodyBookTests {
    private let cards = BodyCard.muscles + BodyCard.joints + BodyCard.words

    @Test func everyMuscleJointAndWordHasItsCard() {
        #expect(BodyCard.muscles.count == Muscle.allCases.count && BodyCard.joints.count == JointGroup.allCases.count)
        #expect(Set(cards.map(\.id)).count == cards.count && Set(cards.map(\.title)).count == cards.count)
        #expect(BodyCard(.shoulders).heading == "Shoulders · deltoid" && BodyCard(TrainingWord.set).heading == "Set")
        #expect(BodyCard(JointGroup.ankle).more?.contains("ATFL") == true)
    }

    /// A card is read in a rest: short sentences, no claims, no words from the list.
    @Test func theTextsAreShortAndPlain() throws {
        let banned = try ContentPolicy.bannedTerms()
        for card in cards {
            let isWord = card.anatomicalName == nil
            #expect((card.more == nil) == isWord, "\(card.title)")
            for text in [card.text, card.more].compactMap(\.self) {
                #expect(text.count <= 260 && text.hasSuffix(".") && !text.contains("  "), "\(card.title): \(text.count)")
                for word in banned { #expect(!text.localizedCaseInsensitiveContains(word), "\(card.title): \(word)") }
            }
            if isWord { #expect(card.text.split(separator: ". ").count == 2, "\(card.title)") }
        }
    }

    /// Every exercise leads to the cards of what it trains, the main ones first.
    @Test func anExerciseLeadsToItsCards() throws {
        for exercise in Setup.engine.library.exercises {
            let cards = try #require(ExerciseCards(exercise.id, library: Setup.engine.library), "\(exercise.id)")
            #expect(cards.cards.first?.topic == (exercise.muscles.primary + exercise.muscles.secondary).first.map { .muscle($0) })
            #expect(Set(cards.cards.map(\.id)).count == cards.cards.count && !cards.line.isEmpty && !cards.line.contains("  "))
        }
        let squat = ExerciseCards("squat", library: Setup.engine.library)
        #expect(squat?.cards.map(\.topic) == [Muscle.quads, .glutes, .hamstrings, .adductors].map { .muscle($0) } && squat?.line == "Quads and glutes")
        #expect(ExerciseCards("nothing", library: Setup.engine.library) == nil)
    }

    @Test func aMuscleKnowsItsExercisesAndItsWeek() throws {
        let record = try #require(Setup.draft().finish(on: Setup.now, timeZone: Setup.utc))
        let today = LocalDay(Setup.now, in: Setup.utc)
        for muscle in Muscle.allCases {
            let training = MuscleTraining(muscle, record: record, today: today, engine: Setup.engine)
            #expect(training.week == "No sets in the last 7 days")
            let home = training.exercises.map(\.isAtHome)
            #expect(home == home.sorted { $0 && !$1 }, "\(muscle)")
            for row in training.exercises { #expect(Setup.engine.library[row.id]?.muscles.primary.contains(muscle) == true) }
        }
        #expect(!MuscleTraining(.quads, record: record, today: today, engine: Setup.engine).exercises.isEmpty)
        // What was done this week is counted, and what was done before it is not.
        var trained = record
        var session = Setup.engine.makeSession(for: record, request: SessionRequest(length: .standard, date: Setup.now, timeZone: Setup.utc, preCheckIn: CheckIn(painByRegion: [:]))).session
        for block in session.blocks.indices {
            for item in session.blocks[block].items.indices { session.blocks[block].items[item].performed = [SetResult(amount: 5, atTempo: true)] }
        }
        trained.sessions = [session]
        let worked = try #require(Setup.engine.musclesWorked(in: session).max { $0.value < $1.value })
        let words = max(1, Int(worked.value.rounded())) == 1 ? "1 set" : "\(Int(worked.value.rounded())) sets"
        #expect(MuscleTraining(worked.key, record: trained, today: today, engine: Setup.engine).week == words + " in the last 7 days")
        #expect(MuscleTraining(worked.key, record: trained, today: today + 7, engine: Setup.engine).week == "No sets in the last 7 days")
        let bare = Muscle.allCases.filter { muscle in !Setup.engine.library.exercises.contains { $0.muscles.primary.contains(muscle) } }
        #expect(bare.isEmpty, "no exercise for \(bare)")
    }
}
