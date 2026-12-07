import SwiftData
import XCTest
@testable import MonkeyWrite

@MainActor
final class ResultStoreTests: XCTestCase {
    private var container: ModelContainer!
    private var store: ResultStore!

    override func setUp() async throws {
        container = ResultStore.inMemoryContainer()
        store = ResultStore(context: container.mainContext)
    }

    private func result(wpm: Double, mode: TestMode = .oneMinute, subject: PassageSubject? = .biology,
                        correctWords: Int = 20) -> TestResult {
        var r = PreviewData.passageResult
        r.passage = Passage(id: "p", text: "a b", source: "s", subject: subject)
        r.mode = mode
        r.wpm = wpm
        r.correctWords = correctWords
        return r
    }

    func testFirstResultIsNotABest() {
        let outcome = store.record(result(wpm: 40))
        XCTAssertEqual(outcome, PersonalBest(isNewBest: false, previousBest: nil))
        XCTAssertEqual(store.count(), 1)
    }

    func testBetterResultIsABest() {
        store.record(result(wpm: 40))
        XCTAssertEqual(store.record(result(wpm: 38)), PersonalBest(isNewBest: false, previousBest: 40))
        XCTAssertEqual(store.record(result(wpm: 45)), PersonalBest(isNewBest: true, previousBest: 40))
        XCTAssertEqual(store.record(result(wpm: 44)), PersonalBest(isNewBest: false, previousBest: 45))
        XCTAssertEqual(store.count(), 4, "Every result is saved, not just bests")
    }

    func testTieIsNotABest() {
        store.record(result(wpm: 40))
        XCTAssertEqual(store.record(result(wpm: 40)), PersonalBest(isNewBest: false, previousBest: 40))
    }

    func testBucketsAreSeparate() {
        store.record(result(wpm: 60, mode: .oneMinute, subject: .biology))
        // Different mode, different subject, and no subject: each is a first.
        XCTAssertEqual(store.record(result(wpm: 30, mode: .passage, subject: .biology))?.previousBest, nil)
        XCTAssertEqual(store.record(result(wpm: 30, mode: .oneMinute, subject: .history))?.previousBest, nil)
        XCTAssertEqual(store.record(result(wpm: 30, mode: .oneMinute, subject: nil))?.previousBest, nil)
        XCTAssertEqual(store.record(result(wpm: 31, mode: .oneMinute, subject: nil)),
                       PersonalBest(isNewBest: true, previousBest: 30))
        XCTAssertEqual(store.best(mode: .oneMinute, subject: .biology), 60)
        XCTAssertEqual(store.best(mode: .timed(seconds: 30), subject: .biology), nil)
    }

    func testZeroCorrectResultsAreNotSaved() {
        XCTAssertNil(store.record(result(wpm: 0, correctWords: 0)))
        XCTAssertEqual(store.count(), 0)
        // And they don't count as the bucket's first result.
        XCTAssertEqual(store.record(result(wpm: 20))?.isNewBest, false)
    }

    func testSavesTheSummary() throws {
        let r = PreviewData.timedResult
        store.record(r, date: Date(timeIntervalSince1970: 1000))
        let saved = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<SavedResult>()).first)
        XCTAssertEqual(saved.mode, "timed:60")
        XCTAssertEqual(saved.subject, "biology")
        XCTAssertEqual(saved.wpm, r.wpm)
        XCTAssertEqual(saved.rawWPM, r.rawWPM)
        XCTAssertEqual(saved.accuracy, r.accuracy)
        XCTAssertEqual(saved.duration, 60)
        XCTAssertEqual(saved.correctWords, r.correctWords)
        XCTAssertEqual(saved.totalWords, r.totalWords)
        XCTAssertEqual(saved.date, Date(timeIntervalSince1970: 1000))
    }
}
