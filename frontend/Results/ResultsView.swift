import SwiftUI

// This folder is the stats area. Keep it self-contained: it depends on
// `TestResult`/`WordRecord`, the app-wide `Theme` and `RoundColors`.

/// The full-screen, Monkeytype-style results page: wpm and accuracy, the
/// speed graph, the detailed stats, the passage as written, and the
/// Restart / New passage actions.
struct ResultsView: View {
    let result: TestResult
    /// How this result compares with earlier ones; nil while unknown or when
    /// it was not recorded.
    var personalBest: PersonalBest?
    var onRestart: () -> Void
    var onNewPassage: () -> Void
    /// Starts the graph scrubbed to this time (snapshot tests, previews).
    var chartSelection: Double? = nil

    private var points: [TimelinePoint] {
        ResultTimeline.points(words: result.words, duration: result.duration)
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ScrollView {
                VStack(spacing: wide ? 32 : 44) {
                    topRow(chartHeight: wide ? 280 : 380)
                    statsRow
                    if !result.words.isEmpty {
                        PassageResultText(words: result.words, maxHeight: wide ? 150 : 260)
                    }
                    actions
                }
                .frame(maxWidth: 1120)
                .padding(.horizontal, 48)
                .padding(.vertical, 36)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    // MARK: Top: wpm, acc, chart

    /// The graph needs word records (empty from older code paths) and at
    /// least two samples; without it wpm and acc sit side by side.
    @ViewBuilder
    private func topRow(chartHeight: CGFloat) -> some View {
        let points = result.words.isEmpty ? [] : points
        if points.count >= 2 {
            HStack(alignment: .top, spacing: 36) {
                VStack(alignment: .leading, spacing: 18) {
                    wpmBlock
                    accStat
                }
                .frame(width: 230, alignment: .leading)

                ResultsChart(points: points, selectedTime: chartSelection)
                    .frame(maxWidth: .infinity)
                    .frame(height: chartHeight)
            }
        } else {
            HStack(alignment: .top, spacing: 80) {
                wpmBlock
                accStat
                Spacer(minLength: 0)
            }
        }
    }

    private var accStat: some View {
        bigStat("acc", "\(Self.percent(result.accuracy))%",
                a11y: "\(Self.percent(result.accuracy)) percent accuracy")
    }

    private var wpmBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            bigStat("wpm", "\(Int(result.wpm.rounded()))", a11y: "\(Int(result.wpm.rounded())) words per minute")
            if let personalBest, personalBest.isNewBest {
                Label("new personal best", systemImage: "crown.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel(personalBest.previousBest.map {
                        "New personal best, previous best \(Int($0.rounded())) words per minute"
                    } ?? "New personal best")
            } else if let best = personalBest?.previousBest {
                Text("best \(Int(best.rounded()))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.secondary.opacity(0.8))
                    .accessibilityLabel("Personal best \(Int(best.rounded())) words per minute")
            }
        }
    }

    private func bigStat(_ label: String, _ value: String, a11y: String) -> some View {
        VStack(alignment: .leading, spacing: -6) {
            Text(label)
                .font(.title2.weight(.medium))
                .foregroundStyle(Theme.secondary)
            Text(value)
                .font(.system(size: 80, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11y)
    }

    // MARK: Stats row

    private var statsRow: some View {
        HStack(alignment: .top, spacing: 0) {
            testTypeStat
            stat("raw", "\(Int(result.rawWPM.rounded()))",
                 a11y: "Raw \(Int(result.rawWPM.rounded())) words per minute")
            stat("words", "\(result.correctWords)/\(result.totalWords)",
                 a11y: "\(result.correctWords) of \(result.totalWords) words correct")
            stat("corrected", "\(result.wordsCorrected)", a11y: "\(result.wordsCorrected) corrected")
            stat("missed", "\(result.missedWords)", a11y: "\(result.missedWords) missed")
            if result.visionLeniencyEnabled {
                stat("assisted", "\(result.assistedWords)", a11y: "\(result.assistedWords) assisted by Vision")
            }
            stat("time", Self.time(result.duration), a11y: "Time \(Self.time(result.duration))")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var modeName: String {
        switch result.mode {
        case .passage: "passage"
        case let .timed(seconds): "\(seconds)s"
        }
    }

    /// Like Monkeytype's "test type": the mode, with the subject under it.
    private var testTypeStat: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("test type")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            Text(modeName)
                .font(.system(.title3, design: .monospaced).weight(.medium))
                .foregroundStyle(Theme.text)
            if let subject = result.passage.subject {
                Text(subject.title.lowercased())
                    .font(.system(.title3, design: .monospaced))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Test type \(modeName)" + (result.passage.subject.map { ", \($0.title)" } ?? ""))
    }

    private func stat(_ label: String, _ value: String, a11y: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            Text(value)
                .font(.system(.title, design: .monospaced).weight(.medium))
                .monospacedDigit()
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(minWidth: 100, alignment: .leading)
        .padding(.trailing, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11y)
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 14) {
            Button("Restart", systemImage: "arrow.counterclockwise", action: onRestart)
                .buttonStyle(.glass)
            Button("New passage", systemImage: "shuffle", action: onNewPassage)
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
        }
        .controlSize(.large)
    }

    // MARK: Formatting

    static func percent(_ accuracy: Double) -> Int { Int((accuracy * 100).rounded()) }

    /// m:ss.t
    static func time(_ t: TimeInterval) -> String {
        let tenths = Int((max(0, t) * 10).rounded())
        return "\(tenths / 600):" + String(format: "%02d", (tenths / 10) % 60) + ".\(tenths % 10)"
    }
}

/// The words of the test as one paragraph, marked like Monkeytype's word
/// history: a red underline for a wrong first attempt (red text too if it
/// stayed wrong), dim with a red underline for a missed word, dim for words
/// never reached. Scrolls when a timed test ran through several passages.
struct PassageResultText: View {
    let words: [WordRecord]
    /// Taller text scrolls.
    var maxHeight: CGFloat

    @State private var contentHeight: CGFloat = 0

    var body: some View {
        ScrollView {
            Text(Self.attributed(words))
                .font(.system(size: 20, design: .monospaced))
                .lineSpacing(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.visible)
        .frame(height: contentHeight == 0 ? nil : min(contentHeight, maxHeight))
        // Fades the bottom edge when the text scrolls, so a cut-off line
        // reads as "more below".
        .mask {
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .black.opacity(contentHeight > maxHeight ? 0 : 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
            }
        }
        .accessibilityLabel("Passage")
        .accessibilityValue(Self.summary(words))
    }

    static func attributed(_ words: [WordRecord]) -> AttributedString {
        var text = AttributedString()
        for (i, w) in words.enumerated() {
            var word = AttributedString(w.word)
            let dim = Theme.secondary.opacity(0.45)
            let redLine = Text.LineStyle(pattern: .solid, color: RoundColors.incorrect)
            switch (w.firstAttempt, w.finalStatus) {
            case (.missed, _):
                word.swiftUI.foregroundColor = dim
                word.swiftUI.underlineStyle = redLine
            case (.incorrect, .incorrect):
                word.swiftUI.foregroundColor = RoundColors.incorrect
                word.swiftUI.underlineStyle = redLine
            case (.incorrect, _):
                word.swiftUI.foregroundColor = Theme.text
                word.swiftUI.underlineStyle = redLine
            case (nil, let status) where status != .correct:
                word.swiftUI.foregroundColor = dim
            default:
                word.swiftUI.foregroundColor = Theme.text
            }
            text += word
            if i < words.count - 1 { text += AttributedString(" ") }
        }
        return text
    }

    static func summary(_ words: [WordRecord]) -> String {
        let wrong = words.filter { $0.firstAttempt == .incorrect }.map(\.word)
        let missed = words.filter { $0.firstAttempt == .missed }.map(\.word)
        var parts: [String] = []
        if !wrong.isEmpty { parts.append("Wrong at first: \(wrong.formatted(.list(type: .and)))") }
        if !missed.isEmpty { parts.append("Missed: \(missed.formatted(.list(type: .and)))") }
        return parts.isEmpty ? "Every word right the first time" : parts.joined(separator: ". ")
    }
}

#if DEBUG
#Preview("Results passage", traits: .landscapeLeft) {
    ResultsView(result: PreviewData.passageResult, personalBest: PersonalBest(isNewBest: true, previousBest: 41),
                onRestart: {}, onNewPassage: {})
        .background(Theme.background)
        .preferredColorScheme(.dark)
}
#Preview("Results timed", traits: .landscapeLeft) {
    ResultsView(result: PreviewData.timedResult, personalBest: PersonalBest(isNewBest: false, previousBest: 72),
                onRestart: {}, onNewPassage: {})
        .background(Theme.background)
        .preferredColorScheme(.dark)
}
#Preview("Results portrait", traits: .portrait) {
    ResultsView(result: PreviewData.timedResult, personalBest: nil, onRestart: {}, onNewPassage: {})
        .background(Theme.background)
        .preferredColorScheme(.dark)
}
#Preview("Results no words", traits: .landscapeLeft) {
    ResultsView(result: PreviewData.result, personalBest: nil, onRestart: {}, onNewPassage: {})
        .background(Theme.background)
        .preferredColorScheme(.dark)
}
#endif
