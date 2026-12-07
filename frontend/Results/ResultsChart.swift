import Charts
import SwiftUI

/// Monkeytype-style speed graph: the running wpm (accent) and the rolling
/// raw speed (faint) on the left axis, and red ✕ marks for seconds with
/// errors on a separate errors axis on the right.
///
/// Errors get their own scale (rather than sitting on the wpm line) so the
/// height of a ✕ means something, namely how many words went wrong in that
/// second, and a mark never hides the line where speed and errors coincide.
/// Swift Charts has a single y scale, so error counts are mapped onto the
/// speed scale and the trailing axis is labeled in errors.
struct ResultsChart: View {
    let points: [TimelinePoint]

    @State private var selectedTime: Double?

    /// `selectedTime` starts a scrub (snapshot tests, previews).
    init(points: [TimelinePoint], selectedTime: Double? = nil) {
        self.points = points
        _selectedTime = State(initialValue: selectedTime)
    }

    /// Gridline spacing on the speed axis.
    private var speedStep: Double {
        let peak = points.map { max($0.wpm, $0.raw) }.max() ?? 0
        return peak > 160 ? 50 : peak > 60 ? 25 : 10
    }

    /// Top of the speed axis: a little headroom, rounded up to a gridline so
    /// the top of both axes is labeled.
    private var speedTop: Double {
        let peak = points.map { max($0.wpm, $0.raw) }.max() ?? 0
        return max(speedStep, (peak * 1.05 / speedStep).rounded(.up) * speedStep)
    }

    private var maxErrors: Int { points.map(\.errors).max() ?? 0 }

    /// The errors axis runs to one more than the worst second, so a ✕ never
    /// sits on the top edge.
    private var errorsTop: Double { Double(max(1, maxErrors) + 1) }
    private var errorScale: Double { speedTop / errorsTop }

    private var errorTicks: [Double] {
        let step = max(1, Int(errorsTop) / 4)
        return stride(from: 0, through: Int(errorsTop), by: step).map { Double($0) * errorScale }
    }

    private var selected: TimelinePoint? {
        guard let selectedTime else { return nil }
        return points.min { abs($0.time - selectedTime) < abs($1.time - selectedTime) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            legend
            chart
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points, id: \.time) { p in
                AreaMark(x: .value("Time", p.time), y: .value("wpm", p.wpm))
                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.18), Theme.accent.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
            }
            ForEach(points, id: \.time) { p in
                LineMark(x: .value("Time", p.time), y: .value("Speed", p.raw), series: .value("Series", "raw"))
                    .foregroundStyle(Theme.secondary.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(points, id: \.time) { p in
                LineMark(x: .value("Time", p.time), y: .value("Speed", p.wpm), series: .value("Series", "wpm"))
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            ForEach(points.filter { $0.errors > 0 }, id: \.time) { p in
                PointMark(x: .value("Time", p.time), y: .value("Errors", Double(p.errors) * errorScale))
                    .symbol(.cross)
                    .symbolSize(90)
                    .foregroundStyle(RoundColors.incorrect)
            }
            if let selected {
                RuleMark(x: .value("Time", selected.time))
                    .foregroundStyle(Theme.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        annotation(selected)
                    }
                PointMark(x: .value("Time", selected.time), y: .value("Speed", selected.wpm))
                    .symbolSize(70)
                    .foregroundStyle(Theme.accent)
            }
        }
        .chartXScale(domain: (points.first?.time ?? 0)...(points.last?.time ?? 1))
        .chartYScale(domain: 0...speedTop)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 8)) { value in
                AxisGridLine().foregroundStyle(Theme.secondary.opacity(0.12))
                AxisValueLabel {
                    if let t = value.as(Double.self) { Text("\(Int(t))") }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: Array(stride(from: 0, through: speedTop, by: speedStep))) { _ in
                AxisGridLine().foregroundStyle(Theme.secondary.opacity(0.12))
                AxisValueLabel()
            }
            AxisMarks(position: .trailing, values: errorTicks) { value in
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text("\(Int((v / errorScale).rounded()))").foregroundStyle(RoundColors.incorrect.opacity(0.8))
                    }
                }
            }
        }
        .chartXAxisLabel(position: .bottom, alignment: .center) {
            Text("seconds").font(.caption).foregroundStyle(Theme.secondary.opacity(0.7))
        }
        .chartXSelection(value: $selectedTime)
        .font(.caption.monospacedDigit())
        .foregroundStyle(Theme.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Speed graph")
        .accessibilityValue(Self.summary(points))
    }

    private var legend: some View {
        HStack(spacing: 18) {
            key(Theme.accent, "wpm")
            key(Theme.secondary.opacity(0.55), "raw")
            HStack(spacing: 6) {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(RoundColors.incorrect)
                Text("errors")
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(Theme.secondary)
        .accessibilityHidden(true)
    }

    private func key(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 16, height: 3)
            Text(label)
        }
    }

    private func annotation(_ p: TimelinePoint) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Self.seconds(p.time)).foregroundStyle(Theme.secondary)
            row("wpm", Int(p.wpm.rounded()), Theme.accent)
            row("raw", Int(p.raw.rounded()), Theme.text)
            row("errors", p.errors, p.errors > 0 ? RoundColors.incorrect : Theme.text)
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.surface, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.secondary.opacity(0.2)))
    }

    private func row(_ label: String, _ value: Int, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(Theme.secondary)
            Spacer(minLength: 0)
            Text("\(value)").foregroundStyle(color).fontWeight(.semibold)
        }
        .frame(width: 92)
    }

    /// "12s", or "42.7s" for the final fractional sample.
    static func seconds(_ t: TimeInterval) -> String {
        t.rounded() == t ? "\(Int(t))s" : String(format: "%.1fs", t)
    }

    /// VoiceOver: the shape of the graph in one sentence.
    static func summary(_ points: [TimelinePoint]) -> String {
        guard let first = points.first, let last = points.last else { return "" }
        let peak = points.max { $0.wpm < $1.wpm } ?? last
        let errorTimes = points.filter { $0.errors > 0 }.map { seconds($0.time) }
        var text = "Speed went from \(Int(first.wpm.rounded())) to \(Int(last.wpm.rounded())) words per minute "
            + "over \(seconds(last.time)), peaking at \(Int(peak.wpm.rounded())) at \(seconds(peak.time)). "
            + "Raw speed peaked at \(Int((points.map(\.raw).max() ?? 0).rounded())). "
        text += errorTimes.isEmpty ? "No errors." : "Errors at \(errorTimes.formatted(.list(type: .and)))."
        return text
    }
}
