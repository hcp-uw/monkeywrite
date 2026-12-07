import SwiftUI
import XCTest
@testable import MonkeyWrite

/// Renders the results page with the preview fixtures to PNGs (in
/// NSTemporaryDirectory()/ResultsShots, path printed as RESULTS_SHOT) for a
/// visual check. Asserts only that rendering works.
@MainActor
final class ResultsSnapshotTests: XCTestCase {
    private static let landscape = CGSize(width: 1376, height: 1032)
    private static let portrait = CGSize(width: 1032, height: 1376)

    private var shotsFolder: URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ResultsShots", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func shoot(_ result: TestResult, best: PersonalBest?, size: CGSize,
                       selection: Double? = nil, _ name: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let root = ZStack {
            Theme.background.ignoresSafeArea()
            ResultsView(result: result, personalBest: best, onRestart: {}, onNewPassage: {}, chartSelection: selection)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        try? await Task.sleep(for: .seconds(0.6))
        window.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = shotsFolder.appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: url)
        print("RESULTS_SHOT \(url.path)")
        window.isHidden = true
    }

    func testRenderResults() async throws {
        let newBest = PersonalBest(isNewBest: true, previousBest: 41)
        let notBest = PersonalBest(isNewBest: false, previousBest: 72)
        try await shoot(PreviewData.passageResult, best: newBest, size: Self.landscape, "results-passage-landscape")
        try await shoot(PreviewData.passageResult, best: newBest, size: Self.portrait, "results-passage-portrait")
        try await shoot(PreviewData.timedResult, best: notBest, size: Self.landscape, selection: 22,
                         "results-timed-landscape")
        try await shoot(PreviewData.timedResult, best: notBest, size: Self.portrait, "results-timed-portrait")
        try await shoot(PreviewData.result, best: nil, size: Self.landscape, "results-no-words-landscape")
    }
}
