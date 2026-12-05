import Foundation
import XCTest
@testable import HermesCore

final class GuideFormattingTests: XCTestCase {
    private func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    private func restored(_ document: GuideDocument) -> String {
        document.sections.map { section in
            var lines: [String] = []
            if let title = section.title {
                lines.append((section.number.map { $0 + ". " } ?? "") + title + (section.subtitle.map { " — " + $0 } ?? ""))
            }
            lines += section.blocks.map { ($0.label.map { $0 + ": " } ?? "") + $0.text }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
    func testSavedAnswerKeepsAllWordingTargetsAndEvidence() {
        let saved = """
        Current workout · Push

        3 exercises · 1 sets saved · 8 sets remaining. The bench press leads this session.

        Why this order: Prioritise the first movement.
        Evidence: Strength gains favoured earlier exercises; no clear hypertrophy advantage.

        1. Bench press — 3 sets · 44.1 lb per hand · 6–8 reps
        Why it leads: First access to your effort.
        Why this load today: Setup: Flat bench. Leave 2 good reps.
        """
        let document = GuideDocument(saved)
        XCTAssertEqual(normalized(restored(document)), normalized(saved))
        XCTAssertEqual(document.sections.last?.number, "1")
        XCTAssertEqual(document.sections.last?.subtitle, "3 sets · 44.1 lb per hand · 6–8 reps")
        XCTAssertTrue(document.sections[2].blocks[1].isEvidence)
    }
    func testRealCoachAnswerSurvivesFormatting() throws {
        let catalog = try Catalog.bundled()
        let items = ["bench-press", "incline-db", "triceps"].map {
            WorkoutExercise(exerciseID: $0, sets: 3, target: SetTarget(loadKg: 22.5, reps: 8, repsInReserve: 2), reason: "Recorded setup. Reassess before increasing.", sourceIDs: ["acsm"])
        }
        let workout = TrainingSession(title: "Push", exercises: items, minutes: 60, focus: "Upper body")
        var state = AppState(); state.profile = UserProfile()
        state.active = ActiveWorkout(scheduled: ScheduledSession(date: Date(), session: workout), readiness: .normal)
        let message = CoachEngine(planning: PlanningEngine(catalog: catalog)).answer("Why this workout?", state: state)
        let document = GuideDocument(message.answer)
        XCTAssertEqual(normalized(restored(document)), normalized(message.answer))
        XCTAssertEqual(document.sections.filter { $0.number != nil }.count, 3)
        let detail = try XCTUnwrap(SessionReasoning.explain(workout, state: state, catalog: catalog).overview.first { $0.id == "volume" }?.detail)
        let table = try XCTUnwrap(GuideTypography.workSummary(detail))
        XCTAssertEqual(table.tables[0].rows.map(\.value), ["3", "3", "3"])
        XCTAssertTrue(table.tables[1].rows.contains { $0.value.contains("assisting") })
        let reconstructed = table.tables.map { $0.title + " — " + $0.rows.map { $0.label + ": " + $0.value }.joined(separator: "; ") }.joined(separator: ". ") + ". " + table.note
        XCTAssertEqual(reconstructed, detail)
    }
    func testParagraphsNeverDropSafetyCopyOrSpecialCharacters() {
        let text = "Dr. Smith recorded 22.5 kg at 10:30. The reference is https://example.org/study?id=5. Use 2 × 30s comfortable holds, and keep the sequence easy enough to repeat with control. A feeling of tightness does not identify a weak muscle or explain a diagnosis. Stop for pain, numbness or tingling. Do not start working sets while paused. ⚠︎ Review symptoms first."
        let paragraphs = GuideTypography.paragraphs(text)
        XCTAssertGreaterThan(paragraphs.count, 1)
        XCTAssertEqual(normalized(paragraphs.joined(separator: " ")), normalized(text))
        for paragraph in paragraphs { XCTAssertFalse(paragraph.isEmpty) }
    }
    func testUnknownAndLegacyCopyRemainsReadableWithoutInventedStructure() {
        for text in ["A short answer.", "https://example.com: a reference", "22.5 kg is a load, not a heading.", "First paragraph.\r\n\r\nSecond paragraph: A saved note.", "This is a note with <tags> & a colon: preserve it."] {
            XCTAssertEqual(normalized(restored(GuideDocument(text))), normalized(text))
        }
        XCTAssertEqual(GuideDocument("22.5 kg is a load.").sections.first?.title, nil)
        XCTAssertNil(GuideDocument("https://example.com: a reference").sections.first?.blocks.first?.label)
        XCTAssertTrue(GuideDocument(" \n\n ").sections.isEmpty)
    }
    func testIncompleteTablesFallBackWithoutDroppingText() {
        for text in ["Working sets — Bench: 3", "Working sets — unknown. Muscle involvement across saved and remaining work — Chest: 3 direct. Direct and assisting sets stay separate.", "Working sets — Bench: 3. Muscle involvement across saved and remaining work — Chest: . Direct and assisting sets stay separate."] {
            XCTAssertNil(GuideTypography.workSummary(text))
            XCTAssertEqual(normalized(GuideTypography.paragraphs(text).joined(separator: " ")), normalized(text))
        }
    }
    func testPrescriptionFactsKeepUnitsAndRanges() {
        XCTAssertEqual(GuideTypography.facts("3 sets · 44.1 lb per hand · 6–8 reps · 2 good reps left"), ["3 sets", "44.1 lb per hand", "6–8 reps", "2 good reps left"])
    }
    func testExerciseOrderSeparatesRowsWithoutChangingTheReasoning() throws {
        let text = "Chest press → Dumbbell shoulder press → Incline dumbbell press. The first press gets priority. Keep 22.5 kg and 2 good reps left; stop for pain."
        let sequence = try XCTUnwrap(GuideTypography.sequence(text))
        XCTAssertEqual(sequence.movements, ["Chest press", "Dumbbell shoulder press", "Incline dumbbell press"])
        XCTAssertEqual(sequence.movements.joined(separator: " → ") + ". " + sequence.explanation, text)
    }
    func testIncompleteExerciseOrderKeepsItsOriginalText() {
        for text in ["Chest press → Incline press", "Chest press → . Missing movement.", "Why this order. Chest press → Incline press.", "One movement. Keep 22.5 kg."] {
            XCTAssertNil(GuideTypography.sequence(text))
            XCTAssertEqual(normalized(GuideTypography.paragraphs(text).joined(separator: " ")), normalized(text))
        }
    }
    func testSessionOrderIncludesEveryMovementBeyondTheFirstThree() throws {
        let catalog = try Catalog.bundled()
        let ids = ["bench-press", "incline-db", "triceps", "db-curl"]
        let session = TrainingSession(title: "Upper body", exercises: ids.map {
            WorkoutExercise(exerciseID: $0, sets: 2, target: SetTarget(loadKg: nil, reps: 8), reason: "Establish a comfortable load", sourceIDs: [])
        }, minutes: 45, focus: "Upper body")
        let order = try XCTUnwrap(SessionReasoning.explain(session, state: AppState(), catalog: catalog).overview.first { $0.id == "order" })
        XCTAssertEqual(try XCTUnwrap(GuideTypography.sequence(order.detail)).movements, ids.compactMap { catalog.exercise($0)?.name })
    }
}
