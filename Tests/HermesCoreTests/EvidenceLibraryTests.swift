import Foundation
import XCTest
@testable import HermesCore

/// WP8: the evidence library stays truthful after the 21 October 2026 merge.
final class EvidenceLibraryTests: XCTestCase {
    let catalog = try! Catalog.bundled()
    var engine: PlanningEngine { PlanningEngine(catalog: catalog) }

    func testEvidenceParsesUniqueCompleteAndUnretracted() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "evidence", withExtension: "json") ?? Bundle.allBundles.lazy.compactMap { $0.url(forResource: "evidence", withExtension: "json") }.first)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        XCTAssertEqual(raw.count, catalog.sources.count)
        XCTAssertGreaterThanOrEqual(catalog.sources.count, 281 + 60)
        XCTAssertEqual(Set(catalog.sources.map(\.id)).count, catalog.sources.count, "duplicate evidence ids")
        for source in catalog.sources {
            XCTAssertFalse(source.title.isEmpty, source.id); XCTAssertFalse(source.citation.isEmpty, source.id)
            XCTAssertTrue(source.url.hasPrefix("https://"), source.id)
            XCTAssertFalse(source.finding.isEmpty, source.id); XCTAssertFalse(source.limitation.isEmpty, source.id)
            XCTAssertFalse(source.reviewed.isEmpty, source.id)
            XCTAssertFalse(source.url.contains("40827942") || source.url.contains("41975640"), "retracted Copenhagen meta-analysis: \(source.id)")
        }
        // Squat University pages and videos are coaching practice, not evidence.
        XCTAssertTrue(catalog.sources.filter { $0.id.hasPrefix("su-") }.allSatisfy { $0.kind == "practice" })
        for id in ["rest-strength-review", "rest-trained-trial", "failure-trained-strength", "rir-drift", "rir-underprediction", "partials-length-meta", "strength-injury-prevention", "warmup-specific", "warmup-load", "deload-survey", "progressive-overload-2026", "glutes-hip-thrust-squat", "per-session-volume", "reps-at-percent", "strength-norms", "interval-4x4", "run-spike-2025", "parq-plus"] {
            XCTAssertNotNil(catalog.sources([id]).first, id)
        }
    }

    func testEveryReferencedSourceResolves() throws {
        let known = Set(catalog.sources.map(\.id))
        var referenced: [(String, String)] = []
        for e in catalog.exercises {
            referenced += e.sourceIDs.map { ("exercise \(e.id)", $0) }
            referenced += (e.technique?.sources ?? []).map { ("technique \(e.id)", $0) }
        }
        for s in catalog.stretches { referenced += (s.sourceIDs + (s.specificSourceIDs ?? [])).map { ("stretch \(s.id)", $0) } }
        let library = try MovementLibrary.bundled()
        for s in library.screens { referenced += s.sources.map { ("screen \(s.id)", $0) } }
        for d in library.drills { referenced += d.sources.map { ("drill \(d.id)", $0) } }
        for t in library.trees { referenced += ((t.sources ?? []) + (t.generalRuleSources ?? []) + t.classes.flatMap(\.sources)).map { ("tree \(t.id)", $0) } }
        referenced += RecoveryRules.all.flatMap { r in r.sourceIDs.map { ("recovery \(r.id)", $0) } }
        referenced += (Intensifier.sourceIDs + StrengthEstimate.sourceIDs + StrengthNorms.sourceIDs + HeartRate.sourceIDs + CardioRules.sourceIDs + CardioProgramming.intervalSourceIDs + LadderEngine.sourceIDs).map { ("rule", $0) }
        referenced += HardTemplate.allCases.flatMap { t in t.sourceIDs.map { ("hard \(t.rawValue)", $0) } }
        referenced += HardTemplate.allCases.flatMap { t in CardioProgramming.hardAdvice(template: t, level: 0, preferences: CardioPreferences(), interference: true).sourceIDs.map { ("hard advice", $0) } }
        referenced += CardioProgramming.longEasyAdvice(preferences: CardioPreferences(), minutes: 50).sourceIDs.map { ("long", $0) }
        // Generated sessions and their explanations, across goals and the bodyweight day.
        for goal in TrainingGoal.allCases {
            var p = UserProfile(); p.adultConfirmed = true; p.experience = .regular; p.goal = goal; p.weekdays = [1, 2, 3, 4, 5, 6, 7]; p.strengthDays = 4; p.bodyweightWeekdays = [6]
            let plan = try engine.makePlan(profile: p, history: [])
            var state = AppState(); state.profile = p; state.plan = plan
            for slot in plan.sessions {
                referenced += slot.session.exercises.flatMap { item in item.sourceIDs.map { ("\(goal) \(slot.session.title)", $0) } }
                referenced += SessionReasoning.explain(slot.session, state: state, catalog: catalog).sourceIDs.map { ("explain \(slot.session.title)", $0) }
            }
            referenced += engine.insights(for: state).flatMap { i in i.sourceIDs.map { ("insight \(i.id)", $0) } }
        }
        let missing = referenced.filter { !known.contains($0.1) }
        XCTAssertTrue(missing.isEmpty, missing.prefix(20).map { "\($0.0) → \($0.1)" }.joined(separator: "\n"))
    }
}
