import Foundation

public struct ExerciseRationale: Sendable {
    public let purpose: String
    public let doseReason: String
    public let loadManagement: String
    public let comparison: String
    public let specificSourceIDs: [String]
    public let doseSourceIDs: [String]
    public let primaryTargetID: String?
    public var sourceIDs: [String] {
        var seen: Set<String> = []
        return (specificSourceIDs + doseSourceIDs).filter { seen.insert($0).inserted }
    }
}

public extension Exercise {
    var isControlPractice: Bool {
        pattern == "neckControl" || pattern == "breathing" ||
        (loadKind == .bodyweight && ["toeFlexion", "toeExtension", "toeAbduction", "fingerAbduction", "thumbOpposition"].contains(pattern))
    }
    static let compoundPatterns: Set<String> = ["squat", "hinge", "horizontalPress", "inclinePress", "row", "verticalPull", "verticalPress", "dip"]
    /// Multi-joint movement patterns. Single-joint work such as curls or hip thrusts is isolation here.
    var isCompound: Bool { Self.compoundPatterns.contains(pattern) }
    /// Selectorised stacks, plate-loaded machines, cables, Smith machines and assistance machines.
    var isMachineLoaded: Bool { loadKind == .stack || loadKind == .assistance }
    /// Barbell, dumbbell, kettlebell and bodyweight compounds, where technique limits how close to failure is sensible.
    var isFreeWeightCompound: Bool { isCompound && !isMachineLoaded }
    /// Default good reps left on a normal day: about 2 (range 1–3) for free-weight compounds,
    /// about 1 (range 0–2) for machines and isolation. Lighter and maintenance days use 3.
    var targetRepsInReserve: Int { isControlPractice ? 4 : isFreeWeightCompound ? 2 : 1 }
    /// The fewest good reps left at the top of the range that still supports a load increase.
    var progressionReserve: Int { isFreeWeightCompound ? 1 : 0 }
    /// Loaded compounds that take the heavier strength-goal range when they lead a session.
    var supportsHeavyStrengthRange: Bool { heavyStrengthRange ?? (isCompound && pattern != "dip" && loadKind != .bodyweight && loadKind != .added && !isControlPractice) }
    /// The strength top set: 3–5 reps at 1–2 reps in reserve, followed by back-offs.
    static let topSetRange = 3...5
    /// Goal-specific ranges (research-strength §3.3). Strength: lead lifts take a 3–5-rep top set and
    /// isolation work 8–12. Muscle and fat loss: loaded compounds 6–10, isolation keeps its 8–15
    /// (calves and side delts 10–20) range. Fitness & strength keeps the catalogue range.
    func repetitionRange(for goal: TrainingGoal, mainLift: Bool = false) -> ClosedRange<Int> {
        let loadedIsolation = !isCompound && !isControlPractice && loadKind != .bodyweight
        switch goal {
        case .strength:
            if mainLift && supportsHeavyStrengthRange { return Self.topSetRange }
            if loadedIsolation && !["calf", "lateralRaise"].contains(pattern) { return 8...12 }
            return repLow...repHigh
        case .muscle, .fatLoss:
            if isCompound && loadKind != .bodyweight && loadKind != .assistance { return 6...10 }
            return repLow...repHigh
        case .balanced:
            return repLow...repHigh
        }
    }
}

public extension Catalog {
    func rationale(for exercise: Exercise, goal: TrainingGoal = .balanced, mainLift: Bool = false) -> ExerciseRationale {
        let range = exercise.repetitionRange(for: goal, mainLift: mainLift)
        var purpose = Self.movementPurposes[exercise.pattern] ?? "Practise the movement described in the technique guide with a controllable load and range."
        var comparison = "Choose a variation you can perform comfortably with your equipment. Keep its load and setup consistent when comparing progress."
        var specific: [String] = []
        var doseSources = exercise.isControlPractice ? [] : ["acsm", "load-range"]
        var primary: String?
        var dose = "\(range.lowerBound)–\(range.upperBound) repetitions is Hermes' adjustable starting range for this movement. " + (goal == .strength ? (exercise.supportsHeavyStrengthRange ? "Strength goal: when this lift leads the session it takes one top set of 3–5 reps (roughly 80–90 % of a one-rep max) at 1–2 reps in reserve, then back-offs about 12 % lighter; its second weekly exposure is a moderate 6–10 day. In later slots it keeps this wider range." : "Heavier, specific practice supports maximal strength; small assistance movements keep a wider range.") : "Muscle growth can occur across different loads. This range balances manageable loading and repeatable work.") + " Your logs and effort guide progression; it is not calculated from an assumed muscle-fibre type."
        if !exercise.isControlPractice {
            dose += exercise.isFreeWeightCompound
                ? " Aim to finish most sets with about 2 good reps left (1–3 is fine). Free-weight compounds rarely need to go to failure; people misjudge reps left by about one."
                : " Aim to finish sets with about 1 good rep left (0–2); on this machine or isolation movement the last set can reach failure. Training to failure and stopping 1–3 reps short gave similar growth in trials."
            doseSources += ["failure-trained", "rir-accuracy", "rir-drift", "rir-underprediction", "rir-accuracy-bench"]
            if goal == .strength && exercise.supportsHeavyStrengthRange { doseSources.append("prescription-network") }
        }
        var load = "Too little challenge may give limited adaptation. More work than you can recover from can disrupt performance. Compare the same movement, load and effort over several sessions; soreness or a low set count alone cannot establish overwork or weakness."
        if exercise.isControlPractice {
            dose = "\(range.lowerBound)–\(range.upperBound) easy repetitions is a conservative practice amount, not a proven optimum. Stop earlier when control or comfort changes. Do not train this drill to failure or automatically add weight."
            load = "The aim is comfortable movement quality. Forcing the range or accumulating strain changes the task. Pain, tingling or dizziness are reasons to stop and review the symptoms."
        }
        switch exercise.pattern {
        case "horizontalPress", "inclinePress":
            specific = ["bench-angle", "chest-growth"]
            comparison = "For chest pressing, an eight-week flat-versus-incline trial found greater growth at the upper measured chest site with incline pressing, with no clear difference at the other sites. Use an incline when upper-chest emphasis matters; a comfortable flat press remains useful. The trial used barbells in untrained men, so applying it to machines or dumbbells is an informed transfer, not a tested ranking."
            if exercise.id == "push-up" || exercise.id == "bench-press" { specific.append("chest-pushup") }
            if exercise.id == "push-up" {
                comparison = "A small eight-week trial found similar chest and triceps growth from push-ups and load-matched light bench pressing. Pick a push-up difficulty that is challenging and repeatable. It does not prove easy push-ups equal heavy bench practice for maximal strength."
                specific = ["chest-pushup"]
            }
        case "dip":
            specific = ["machines-free-weights"]
            comparison = "Dips combine pressing with elbow extension. Parallel bars, an assisted platform and a seated dip machine are different tasks and use different load conventions. Choose a comfortable available variation; neither the chest-angle trial nor the overhead-extension trial establishes these as equivalent. A dip can replace a chest/triceps press by preference, but bench-specific strength still benefits from bench practice."
        case "horizontalAdduction":
            comparison = "A fly brings the upper arms together with little elbow movement. It can add chest work when more pressing is not comfortable or practical. The bench-angle trial does not compare flys, and this catalogue has no reviewed trial establishing this fly variation as the best chest builder."
        case "elbowFlexion":
            if ["incline-db-curl", "preacher-curl", "db-curl", "barbell-curl", "cable-curl", "machine-curl", "concentration-curl"].contains(exercise.id) {
                specific = ["biceps-position"]
                comparison = "In an eight-week study in young women, incline curls favoured growth at the proximal elbow-flexor site and preacher curls at the distal site; strength gains favoured the curl practised. Choose the position you want to train. This is direct evidence for incline/preacher choices and related evidence only for other curls; it does not isolate a biceps head or establish a universal winner."
            }
        case "shoulderExternalRotation", "shoulderInternalRotation":
            comparison = "Resisted rotation trains active shoulder capacity; passive rotation or a cross-body stretch serves a range goal. Clinical guidance supports active exercise for assessed cuff tendinopathy, but does not validate this exact dose or diagnose a problem from shoulder appearance."
            specific = ["rotator-cuff-guideline"]
        case "kneeExtension":
            comparison = "Knee extensions offer direct knee-extensor work. A small leg-press comparison found greater rectus-femoris growth with extensions; this does not make every squat unnecessary. Start each repetition from deep knee bend: in one trial, training only the final, nearly straight part of the range grew the quadriceps less than full or deep-range work. Training in the stretched part of the range has a small, probably real advantage over the shortened part; there is no proven advantage over full range."
            specific = ["quads", "knee-extension-range", "muscle-length-meta", "partials-length-meta"]
        case "squat":
            comparison = "Squats and leg presses combine knee and hip work. A knee extension is a different option when direct quadriceps work is the priority; a hip thrust shifts the emphasis toward hip extension."
            specific = ["quads", "glutes"]
        case "kneeFlexion":
            comparison = "Curls train knee flexion. One trial favoured seated over prone curls for several hamstring growth outcomes. A hinge trains a different action; the short biceps-femoris head does not cross the hip."
            specific = ["hamstrings"]
        case "hinge", "hipExtension":
            comparison = "Hip-extension exercises train gluteus maximus; hinge variations also load the hip-crossing hamstrings. A curl adds knee-flexion work. The glute review supports several options, without a universal winner."
            specific = ["glutes", "glutes-hip-thrust-squat"]
        case "elbowExtension":
            comparison = "Arm position changes the task. An overhead-versus-neutral cable trial favoured overhead extensions for growth. This is related evidence for other variations, not proof that every overhead exercise is superior."
            specific = ["triceps"]
        case "calf":
            comparison = "A straight knee and bent knee change calf loading. Standing raises produced more gastrocnemius growth than seated raises in a small trial; soleus differences were unclear. This is not a fibre-based rep prescription. Lower into a full, comfortable stretch and pause for about a second at the bottom: calf raises in the stretched part of the range grew the gastrocnemius more than top-half repetitions in one trial. Avoid bouncing or top-half-only repetitions."
            specific = ["calves", "calf-stretch-range", "muscle-length-meta", "partials-length-meta"]
        case "lateralRaise":
            comparison = "Cable and dumbbell lateral raises produced similar side-delt growth in a short trial with matched range. Choose for comfort, access and repeatability; this study does not cover rear delts."
            specific = ["delts"]
        case "rearDelt":
            comparison = "Rear-delt flys and face pulls add posterior-shoulder work alongside rows. This is an anatomical reason for variety, not evidence that a fly corrects posture. A posture review found benefits from some strengthening programmes, but did not isolate this exercise as the cause."
            specific = ["posture-strength-stretch"]
        case "hipAbduction":
            comparison = "Abduction adds outer-hip strength work alongside squats and hinges. A small trial found hip-strength improvements without a clear change in knee alignment. That trial does not rank machines, cables and side-lying variations or prove this exercise fixes posture."
            specific = ["hip-abductor-strength"]
        case "hipAdduction":
            comparison = "Adduction trains bringing the thigh inward. This complements the hip-extension and abduction actions elsewhere in the rotation. The selection uses anatomy and general resistance-training evidence; no reviewed study establishes this exact variation or two-set dose as best for posture."
        case "spinalExtension":
            comparison = "Controlled spinal extension is distinct from a hip hinge with the trunk held steady. A small study of healthy adults found lumbar strength gains with two different loads on a restrained lumbar-extension machine. That apparatus differs from a general back-extension bench or floor lift; it does not establish pain treatment, a best dose or a need to train to failure here."
            specific = ["lumbar-strength"]
        case "neckControl":
            comparison = "A small chin nod practises deep-neck flexor coordination. A gentle forehead press is a different, shared neck-flexion task. Turning or side bending practises movement; these are not interchangeable muscle-growth protocols."
            doseSources = []
            load = "Neck control, neck strength and neck pain are different outcomes. A sore or tight feeling cannot identify which muscle needs strengthening or stretching. Avoid forcing a painful movement."
        case "breathing":
            doseSources = []
            comparison = "This is relaxed breathing practice. It is not a treatment for breathlessness or a resistance-training prescription for the diaphragm."
        default: break
        }
        let footPracticePurposes = [
            "short-foot": "Draw the ball of the foot gently toward the heel while keeping the toes long. This practises active arch control through the plantar intrinsic system; curling the toes would change the task.",
            "toe-towel-curl": "Curl the toes to draw a towel toward you. This trains toe flexion shared by the short foot muscles and the long toe flexors from the lower leg; it does not isolate one muscle under the arch.",
            "toe-spread": "Spread the toes, then return them under control. The spreading action uses the toe abductors while the plantar system coordinates the task. It is not resisted adduction for the muscles that draw toes together.",
            "great-toe-lift": "Lift the big toe while keeping the four smaller toes gently grounded. This practises big-toe extension and independent toe control; plantar muscles also contribute to keeping the rest of the foot steady.",
            "lesser-toe-lift": "Lift the four smaller toes while the big toe stays gently grounded. The lesser-toe extensors lift the digits and the plantar intrinsic system helps coordinate the foot. Keeping the ankle still makes this a different task from an ankle raise.",
            "toe-lift": "Lift the toes while keeping the heel and ball of the foot grounded. This practises toe extension rather than lifting the whole forefoot at the ankle. Long and short toe extensors share the action."
        ]
        if let footPurpose = footPracticePurposes[exercise.id] {
            purpose = footPurpose
            specific = Array(Set(exercise.sourceIDs + ["foot-intrinsic-training"])).sorted()
            comparison = "Arch shortening, toe curling, toe lifting and toe spreading train different actions. Select the action that matches your function goal."
            if specific.contains("foot-intrinsic-activation") {
                comparison += " A short MRI study found shared plantar recruitment during arch and selective-toe drills; this does not establish isolated muscle growth."
            }
            dose += " The foot studies do not establish one best dose. The MRI experiment's repeated testing movements are a test protocol, not a training prescription."
            load = "Keep the heel and forefoot supported and the movement easy to control. Foot-training trials support some strength and balance outcomes, but pooled pain relief was not superior to controls. A painful foot needs its own assessment; adding more repetitions is not a diagnosis or treatment."
        }
        if ["ankleDorsiflexion", "ankleInversion", "ankleEversion"].contains(exercise.pattern) {
            specific = ["foot-ankle-guide"]
            comparison = "Ankle resistance trains active control in the chosen direction. A calf or toe stretch addresses a different range goal. The instruction reference supports movement technique; it does not prove isolated muscle growth or validate this exact dose."
        }
        if exercise.id == "supine-chin-nod" {
            purpose = "A small nod practises coordination of longus colli and longus capitis, deep muscles involved in head and neck control. Keep the head supported rather than turning it into a head lift."
            primary = "longus-colli"
            specific = ["neck-control", "neck-recruitment"]
            dose = "The listed \(range.lowerBound)–\(range.upperBound) repetitions are a cautious practice amount. Studies often used supervised pressure-feedback tasks, so they do not validate this exact app dose. Quality takes priority over extra repetitions."
            load = "Research in people with neck pain describes altered sharing of work between deep and superficial flexors. It does not prove that a muscle you feel is 'underworked' or that this caused your pain. This drill alone does not establish high-load neck strength."
            comparison = "Choose this for gentle nodding coordination. Choose a different assessed programme for a strength, endurance or pain-treatment goal. More tension in sternocleidomastoid is not the aim of this drill."
        }
        return ExerciseRationale(purpose: purpose, doseReason: dose, loadManagement: load, comparison: comparison, specificSourceIDs: specific, doseSourceIDs: doseSources, primaryTargetID: primary)
    }

    private static let movementPurposes: [String: String] = [
        "dip": "Dips use chest and triceps to press through a comfortable shoulder range. Assistance reduces the bodyweight demand; a seated machine adds external resistance.",
        "horizontalPress": "The chest moves the upper arm forward while the triceps straighten the elbow. This develops pressing capacity, with front-deltoid assistance.",
        "inclinePress": "Pressing on an incline changes the direction of the upper arm and the contribution of the chest and front deltoid.",
        "horizontalAdduction": "Bringing the upper arms toward each other loads the chest with less elbow movement than a press.",
        "verticalPress": "The deltoids raise the arms while the triceps extend the elbows. The shoulder blades also need freedom to rotate upward.",
        "shoulderFlexion": "Raising the arm forward loads shoulder flexion, including the anterior deltoid. Presses may already cover much of this action.",
        "lateralRaise": "Raising the upper arm sideways loads the lateral deltoid, an action that differs from pressing forward or pulling backward.",
        "rearDelt": "Moving the upper arm backward or outward loads the posterior shoulder. This complements front-facing presses without diagnosing a posture problem.",
        "row": "Rows combine pulling the upper arm backward with elbow flexion and shoulder-blade movement. The exact emphasis changes with the arm path.",
        "verticalPull": "Pulling the upper arms down uses the lats with elbow-flexor assistance. Grip and range change the task without isolating one muscle.",
        "shoulderExtension": "Drawing the arm downward or backward loads shoulder extension. Keeping elbow movement small changes the role of the arm flexors.",
        "scapularElevation": "Elevating the shoulder blades loads the muscles that produce a shrug. This is different from raising the arms or retracting the shoulder blades.",
        "scapularDepression": "Controlling the shoulder blades downward practises scapular depression, shared by several shoulder-girdle muscles.",
        "scapularRotation": "Controlled upward rotation helps the shoulder blade move as the arm rises. Serratus anterior and trapezius share this task.",
        "scapularProtraction": "Moving the shoulder blades around the rib cage uses serratus anterior. It helps coordinate reaching and pushing.",
        "shoulderExternalRotation": "Turning the upper arm outward loads the external rotators, including infraspinatus and teres minor. It complements pressing but is not a universal injury-prevention fix.",
        "shoulderInternalRotation": "Turning the upper arm inward loads internal rotation, including subscapularis. The rotator cuff also contributes to joint control.",
        "elbowFlexion": "Bending the elbow loads biceps, brachialis and other elbow flexors. Forearm position changes their mechanical roles.",
        "elbowExtension": "Straightening the elbow loads the triceps. Shoulder position matters because the long head also crosses the shoulder.",
        "forearmPronation": "Turning the palm downward practises forearm pronation, useful for controlling tools, grips and changing hand orientation.",
        "forearmSupination": "Turning the palm upward practises forearm supination. Both supinator and biceps can contribute, depending on elbow position and load.",
        "wristFlexion": "Bending the wrist toward the palm loads wrist flexors, which also help position the hand during gripping.",
        "wristExtension": "Lifting the back of the hand loads wrist extensors, important for controlling wrist position while gripping.",
        "wristRadialDeviation": "Moving the hand toward the thumb side practises one direction of wrist control.",
        "wristUlnarDeviation": "Moving the hand toward the little-finger side practises a different direction of wrist control.",
        "fingerFlexion": "Closing the fingers loads gripping actions. Finger tendons and several muscles share the work.",
        "fingerExtension": "Opening the fingers practises the opposite action to gripping and helps control hand opening.",
        "fingerAbduction": "Spreading the fingers practises fine hand control. A single movement does not isolate every small hand muscle.",
        "thumbOpposition": "Moving the thumb toward the fingers practises pinch and grasp coordination. Thumb movements have several distinct muscle roles.",
        "squat": "Knee and hip extension work together to raise the body or move the platform. Quadriceps, glutes and adductors share the task.",
        "hinge": "A hip hinge loads hip extension while the trunk controls position. Hip-crossing hamstrings and glutes contribute.",
        "hipExtension": "Extending the hip loads gluteus maximus and other hip extensors. This supports rising, climbing and forceful hip extension.",
        "kneeFlexion": "Bending the knee loads the hamstrings, including the short biceps-femoris head that a hip hinge cannot train through hip extension.",
        "kneeExtension": "Straightening the knee loads the quadriceps. Rectus femoris also crosses the hip; the vasti do not.",
        "hipAbduction": "Moving the thigh outward uses hip abductors, including gluteus medius and minimus. They also help control the pelvis during single-leg tasks.",
        "hipAdduction": "Moving the thigh inward loads the hip adductors. They contribute to leg positioning; some also assist hip extension.",
        "hipExternalRotation": "Turning the thigh outward practises hip rotation. The deep rotators share control rather than working in isolation.",
        "hipFlexion": "Raising the thigh loads hip flexion, used in stepping and lifting the leg. Pelvis and trunk position influence the task.",
        "calf": "Pushing through the forefoot loads ankle plantarflexion. Gastrocnemius crosses the knee as well as the ankle; soleus crosses the ankle only.",
        "ankleDorsiflexion": "Lifting the forefoot practises ankle dorsiflexion, which helps clear the toes while stepping.",
        "ankleInversion": "Turning the sole inward practises one direction of foot and ankle control, shared by several muscles.",
        "ankleEversion": "Turning the sole outward loads the fibular muscles and practises lateral ankle control.",
        "toeFlexion": "Curling the toes or gently shortening the foot practises foot support and toe control, with different muscles sharing each action.",
        "toeExtension": "Lifting the toes practises toe extension and controlled clearance of the digits.",
        "toeAbduction": "Spreading the toes practises small-foot muscle coordination. It is not a test of arch weakness.",
        "trunk": "The trunk muscles coordinate to hold or move the torso while the limbs work. The goal depends on the particular exercise, not a single 'core' muscle.",
        "trunkFlexion": "Curling the torso loads trunk flexion, including rectus abdominis, through a comfortable range.",
        "spinalExtension": "Spinal extensors help control and extend the trunk. Loading them does not identify the cause of back pain.",
        "neckControl": "Gentle head and neck movement practises control through a comfortable range. Small movements and resisted strength work have different purposes.",
        "breathing": "Easy breathing lets the ribs and diaphragm move without deliberate strain or breath holding."
    ]
}
