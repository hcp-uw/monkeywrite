import XCTest
@testable import MonkeyWrite

final class ResultTimelineTests: XCTestCase {
    private func word(_ chars: Int, _ first: FirstAttemptOutcome?, at firstTime: TimeInterval?,
                      final status: WordStatus, correctAt: TimeInterval? = nil) -> WordRecord {
        WordRecord(word: String(repeating: "a", count: max(1, chars - 1)), chars: chars, firstAttempt: first,
                   firstAttemptTime: firstTime, finalStatus: status, correctTime: correctAt)
    }

    /// A: right at 2.0. B: wrong at 2.5, fixed at 6.2. C: missed (seen at
    /// 3.5). D: right at 3.5. F: wrong at 7.2, never fixed. E: never reached.
    private var words: [WordRecord] {
        [word(6, .correct, at: 2.0, final: .correct, correctAt: 2.0),
         word(4, .incorrect, at: 2.5, final: .correct, correctAt: 6.2),
         word(5, .missed, at: 3.5, final: .missed),
         word(8, .correct, at: 3.5, final: .correct, correctAt: 3.5),
         word(2, .incorrect, at: 7.2, final: .incorrect),
         word(3, nil, at: nil, final: .pending)]
    }

    private func point(_ points: [TimelinePoint], at t: TimeInterval) throws -> TimelinePoint {
        try XCTUnwrap(points.first { $0.time == t }, "No point at \(t)")
    }

    func testSampleTimes() {
        XCTAssertEqual(ResultTimeline.points(words: words, duration: 7.4).map(\.time), [1, 2, 3, 4, 5, 6, 7, 7.4])
        XCTAssertEqual(ResultTimeline.points(words: words, duration: 3).map(\.time), [1, 2, 3])
        XCTAssertEqual(ResultTimeline.points(words: words, duration: 0.6).map(\.time), [0.6])
    }

    func testEmptyAndZeroDuration() {
        XCTAssertEqual(ResultTimeline.points(words: words, duration: 0), [])
        XCTAssertEqual(ResultTimeline.points(words: words, duration: -3), [])
        let empty = ResultTimeline.points(words: [], duration: 3)
        XCTAssertEqual(empty.count, 3)
        XCTAssertTrue(empty.allSatisfy { $0.wpm == 0 && $0.raw == 0 && $0.errors == 0 })
    }

    func testRunningWPM() throws {
        let points = ResultTimeline.points(words: words, duration: 7.4)
        XCTAssertEqual(try point(points, at: 1).wpm, 0)
        // A (6 chars) at exactly t = 2 counts.
        XCTAssertEqual(try point(points, at: 2).wpm, 6.0 / 5 / (2.0 / 60), accuracy: 1e-9)
        XCTAssertEqual(try point(points, at: 4).wpm, 14.0 / 5 / (4.0 / 60), accuracy: 1e-9)
        // Final: A + B (fixed) + D = 18 chars over 7.4 s.
        XCTAssertEqual(try point(points, at: 7.4).wpm, 18.0 / 5 / (7.4 / 60), accuracy: 1e-9)
    }

    func testFinalWPMMatchesResult() throws {
        for result in [PreviewData.passageResult, PreviewData.timedResult] {
            let last = try XCTUnwrap(ResultTimeline.points(words: result.words, duration: result.duration).last)
            XCTAssertEqual(last.time, result.duration)
            XCTAssertEqual(last.wpm, result.wpm, accuracy: 1e-9)
        }
    }

    func testRawRollingWindow() throws {
        let points = ResultTimeline.points(words: words, duration: 7.4)
        // Before 5 s the window is the elapsed time: A only, over 2 s.
        XCTAssertEqual(try point(points, at: 2).raw, 6.0 / 5 / (2.0 / 60), accuracy: 1e-9)
        // (1, 6]: A, B's first attempt, D. The missed word C never counts.
        XCTAssertEqual(try point(points, at: 6).raw, 18.0 / 5 / (5.0 / 60), accuracy: 1e-9)
        // (2, 7]: A at exactly 2.0 has left the window; B's fix at 6.2 joins.
        XCTAssertEqual(try point(points, at: 7).raw, 16.0 / 5 / (5.0 / 60), accuracy: 1e-9)
        // (2.4, 7.4]: plus F's wrong attempt at 7.2.
        XCTAssertEqual(try point(points, at: 7.4).raw, 18.0 / 5 / (5.0 / 60), accuracy: 1e-9)
    }

    func testCorrectFirstAttemptIsNotCountedTwice() throws {
        let points = ResultTimeline.points(words: [word(10, .correct, at: 0.5, final: .correct, correctAt: 0.5)],
                                           duration: 1)
        XCTAssertEqual(try point(points, at: 1).raw, 10.0 / 5 / (1.0 / 60), accuracy: 1e-9)
    }

    func testErrorsBucketing() {
        let points = ResultTimeline.points(words: words, duration: 7.4)
        // B wrong at 2.5 -> (2, 3]; C missed at 3.5 -> (3, 4]; F at 7.2 ->
        // the final fractional bucket (7, 7.4].
        XCTAssertEqual(points.map(\.errors), [0, 0, 1, 1, 0, 0, 0, 1])
    }

    func testErrorOnSecondBoundary() {
        let words = [word(4, .incorrect, at: 2.0, final: .incorrect),
                     word(4, .missed, at: 2.0, final: .missed),
                     word(4, .incorrect, at: 2.5, final: .incorrect)]
        // Two at exactly 2.0 belong to (1, 2]; the fractional end (2, 2.5].
        XCTAssertEqual(ResultTimeline.points(words: words, duration: 2.5).map(\.errors), [0, 2, 1])
    }
}
