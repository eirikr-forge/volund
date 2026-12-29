import Core

/// One card of the page that explains the body and the words of training.
public struct BodyCard: Hashable, Identifiable, Sendable {
    public enum Topic: Hashable, Sendable {
        case muscle(Muscle), joint(JointGroup), word(TrainingWord)
    }

    public let topic: Topic
    public let title: String
    /// The name in an anatomy book. Nil for a word of training.
    public let anatomicalName: String?
    /// What it is and what it does.
    public let text: String
    /// A small way to feel it work, or what keeps a joint stable. Nil for a word of training.
    public let more: String?
    /// Its first sentence.
    public var brief: String { text.range(of: ". ").map { String(text[..<$0.lowerBound]) + "." } ?? text }

    public var id: Topic { topic }
    public var heading: String { [title, anatomicalName].compactMap(\.self).joined(separator: " · ") }
}

public enum TrainingWord: String, CaseIterable, Sendable {
    case repetition, set, tempo, isometric, eccentric, concentric, rangeOfMotion, progressiveOverload, deload, plyometric, warmUp, interval
}

extension BodyCard {
    public init(_ muscle: Muscle) {
        let (name, text, feel): (String, String, String) = switch muscle {
        case .chest: (
            "pectoralis major",
            "A broad fan from the collarbone and breastbone to the upper arm. It brings the arm forward and across the body, as in a push-up.",
            "Press your palms together in front of you and feel the front of your chest harden.")
        case .back: (
            "latissimus dorsi, trapezius and rhomboids",
            "The widest muscles of the upper body. They pull the arm down and back, and draw the shoulder blades together.",
            "Pull your elbows back and squeeze your shoulder blades towards each other.")
        case .shoulders: (
            "deltoid",
            "The cap over the shoulder, in three parts. The front lifts the arm forward, the middle lifts it to the side, and the rear takes it back.",
            "Rest a hand on the cap and lift that arm slowly to the side.")
        case .biceps: (
            "biceps brachii",
            "It lies on the front of the upper arm. It bends the elbow and turns the palm up.",
            "Bend your elbow, then turn your palm up and down. The muscle rises as the palm turns up.")
        case .triceps: (
            "triceps brachii",
            "Three heads on the back of the upper arm. Together they straighten the elbow, which finishes every push.",
            "Straighten your arm fully and touch the back of it.")
        case .forearms: (
            "flexors and extensors of the wrist and fingers",
            "Many slim muscles between elbow and hand. They close and open the fingers, and hold the wrist steady.",
            "Make a fist and watch the inside of your forearm.")
        case .abs: (
            "rectus abdominis",
            "It runs from the ribs to the front of the pelvis. It curls the trunk forward, and keeps the back from arching in a plank.",
            "Lie on your back and lift only your head. The front of your belly tightens.")
        case .obliques: (
            "external and internal obliques",
            "Two layers on each side of the belly, their fibres running at a slant. They turn the trunk and bend it to the side, and resist both.",
            "Put your hands on your waist and cough gently.")
        case .lowerBack: (
            "erector spinae",
            "Long columns on both sides of the spine. They straighten the back and hold it steady while you bend and lift.",
            "Put your fingers beside your spine and lean forward a little from the hips.")
        case .hipFlexors: (
            "iliopsoas",
            "Deep muscles from the lower spine and pelvis to the thigh bone. They lift the knee towards the chest.",
            "Sit tall and lift one knee without leaning back.")
        case .glutes: (
            "gluteus maximus, medius and minimus",
            "The largest one drives the hip straight, when you stand up, climb or jump. The two on the side keep the pelvis level on one leg.",
            "Stand up from a chair and squeeze at the top.")
        case .quads: (
            "quadriceps femoris",
            "Four muscles on the front of the thigh that straighten the knee. They also brake it when you land or walk downstairs.",
            "Sit, straighten one knee and touch the thigh just above it.")
        case .hamstrings: (
            "biceps femoris, semitendinosus and semimembranosus",
            "Three muscles on the back of the thigh. They bend the knee and help to straighten the hip.",
            "Sit and pull your heel back against the leg of the chair.")
        case .adductors: (
            "adductor group",
            "Several muscles on the inside of the thigh. They draw the leg inward and steady the hip when you step.",
            "Sit and press a cushion between your knees.")
        case .calves: (
            "gastrocnemius and soleus",
            "Two muscles that share the Achilles tendon. They lift the heel and push you off the ground, the last part of every jump.",
            "Rise onto your toes with straight knees, then with bent ones. Bending the knees leaves more of the work to the deeper soleus.")
        case .shins: (
            "tibialis anterior",
            "It runs down the front of the lower leg. It lifts the front of the foot, so the toes clear the ground when you walk.",
            "Keep your heel down and lift your toes.")
        }
        self.init(topic: .muscle(muscle), title: muscle.title, anatomicalName: name, text: text, more: feel)
    }

    public init(_ joint: JointGroup) {
        let (title, name, text, stable): (String, String, String, String) = switch joint {
        case .ankle: (
            "Ankle", "talocrural and subtalar joints",
            "The upper joint points the foot down and pulls it up. The one below it tilts the sole inward and outward.",
            "Three ligaments hold the outer side. The front one, the ATFL (anterior talofibular ligament), is the one most often hurt when the foot rolls inward. The muscles along the outer lower leg help to stop that roll.")
        case .knee: (
            "Knee", "tibiofemoral and patellofemoral joints",
            "It bends and straightens, and turns a little when it is bent. The kneecap gives the front of the thigh a better lever.",
            "Two ligaments cross inside it and one runs along each side. Two rings of cartilage spread the load, and the thigh muscles share the work.")
        case .hip: (
            "Hip", "acetabulofemoral joint",
            "A ball in a deep socket. The leg can swing forward, back and to the side, and it can turn.",
            "The deep socket and strong ligaments hold it, with the muscles of the seat around it.")
        case .lowerBack: (
            // The whole spine: the figure shows it in one piece.
            "Spine", "vertebral column",
            "A column of bones with discs between most of them. It bends, straightens, leans and turns, a little at every level.",
            "Ligaments, discs and the muscles of the back and belly hold it together. They work as a team when you brace.")
        case .shoulder: (
            "Shoulder", "glenohumeral joint",
            "A ball on a shallow socket. It moves more freely than any other large joint, and the shoulder blade moves with it.",
            "Four small muscles, the rotator cuff, keep the ball centred while the larger ones move the arm.")
        }
        self.init(topic: .joint(joint), title: title, anatomicalName: name, text: text, more: stable)
    }

    public init(_ word: TrainingWord) {
        let (title, text): (String, String) = switch word {
        case .repetition: ("Repetition", "One full movement, there and back. Ten push-ups are ten repetitions.")
        case .set: ("Set", "A number of repetitions, or a hold, without a pause. Then comes a rest, and the next set.")
        case .tempo: ("Tempo", "How fast each part of a repetition goes. A slower way down makes the same exercise harder without any extra weight.")
        case .isometric: ("Isometric", "The muscle works while nothing moves, as in a plank. It builds strength mostly near the position you hold.")
        case .eccentric: ("Eccentric", "The muscle works while it gets longer, as on the way down in a squat. It can carry more this way than on the way up, and new work of this kind often leaves you sore.")
        case .concentric: ("Concentric", "The muscle works while it gets shorter, as on the way up in a squat. This is the part that lifts.")
        case .rangeOfMotion: ("Range of motion", "How far a joint moves in an exercise. Use as much of it as you can control without pain.")
        case .progressiveOverload: ("Progressive overload", "The work grows a little as you get stronger: more repetitions, a slower tempo, a harder exercise or more weight. Without it the body has no reason to change.")
        case .deload: ("Lighter week", "A week with less work, also called a deload. It lets tiredness fade before the next block begins.")
        case .plyometric: ("Plyometric", "A quick stretch of a muscle followed at once by a push, as in a jump right after a landing. It trains the spring in your legs.")
        case .warmUp: ("Warm-up", "Easy movement before the real work. It warms the muscles and readies the joints for what comes next.")
        case .interval: ("Interval", "A stretch of hard work with an easy one after it, several times over. It trains the heart and lungs in little time.")
        }
        self.init(topic: .word(word), title: title, anatomicalName: nil, text: text, more: nil)
    }

    public static let muscles = Muscle.allCases.map { BodyCard($0) }
    public static let joints = JointGroup.allCases.map { BodyCard($0) }
    public static let words = TrainingWord.allCases.map { BodyCard($0) }
}
