import SwiftUI
import SwiftData
import Charts

struct AnalyticsView: View {
    @Query private var allSessions: [FocusSession]
    @Query private var tasks: [TaskItem]

    @State private var period: TrendPeriod = .day
    @State private var chartStyle: ScoreChartStyle = .bar
    @State private var info: MetricInfo?

    private var sessions: [FocusSession] { allSessions.filter { $0.endedAt != nil } }
    private var stats: FocusStats {
        AnalyticsEngine.compute(sessions: sessions, tasks: tasks, days: 30)
    }

    var body: some View {
        NavigationStack {
            if !stats.hasData {
                ContentUnavailableView {
                    Label("まだ分析できるデータがありません", systemImage: "chart.bar.xaxis")
                } description: {
                    Text("タスクを完了していくと、集中スコアや時間帯別の傾向が見えてきます。")
                }
                .navigationTitle("分析")
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        scoreHeader
                        tiles
                        insights
                        scoreTrendChart
                        onTimeChart
                        hourlyChart
                    }
                    .padding()
                }
                .navigationTitle("分析")
                .sheet(item: $info) { MetricInfoSheet(info: $0, stats: stats) }
            }
        }
    }

    // MARK: - スコアヘッダ

    private var scoreHeader: some View {
        HStack(spacing: 20) {
            VStack(spacing: 6) {
                ScoreRing(score: stats.focusScore, size: 120)
                InfoButton { info = .totalScore }
            }
            VStack(alignment: .leading, spacing: 10) {
                headerStat("🔥 連続実行", "\(stats.streakDays)日")
                Button { info = .focusTotal } label: {
                    headerStat("⏱ 累積集中", Format.focusDuration(seconds: stats.totalFocusSeconds))
                }
                .buttonStyle(.plain)
                if let peak = stats.peakHour {
                    headerStat("🎯 集中しやすい時間帯", "\(peak)時台")
                }
            }
            Spacer()
        }
        .padding()
        .dsCardBackground()
    }

    private func headerStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.headline)
        }
    }

    // MARK: - タイル

    private var tiles: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            StatTile(title: "時間内完了率", value: Format.percent(stats.onTimeRate),
                     caption: "\(stats.completedSessions)件中", symbol: "checkmark.circle", tint: .onTimeGreen,
                     onInfo: { info = .onTimeRate })
            StatTile(title: "見積り精度", value: Format.percent(stats.estimationAccuracy),
                     caption: "予定と実績の一致度", symbol: "scope", tint: .focusBlue,
                     onInfo: { info = .estimation })
            StatTile(title: "着手率", value: Format.percent(stats.executionRate),
                     caption: "延期・見送りを除く", symbol: "figure.walk", tint: .focusBlue,
                     onInfo: { info = .execution })
            StatTile(title: "遂行率", value: Format.percent(stats.followThroughRate),
                     caption: "中断せず完了", symbol: "flag.checkered", tint: .onTimeGreen,
                     onInfo: { info = .followThrough })
            StatTile(title: "平均中断回数", value: String(format: "%.1f回", stats.avgInterruptions),
                     caption: "1セッションあたり", symbol: "pause.circle", tint: .orange,
                     onInfo: { info = .interruptions })
            StatTile(title: "平均反応時間",
                     value: stats.avgResponseLatency.map { Format.clock(Int($0)) } ?? "—",
                     caption: "通知→着手", symbol: "bolt", tint: .focusBlue,
                     onInfo: { info = .responseLatency })
        }
    }

    // MARK: - 自動インサイト

    private var insights: some View {
        let messages = generateInsights()
        return Group {
            if !messages.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("インサイト", systemImage: "lightbulb.fill").font(.headline).foregroundStyle(.orange)
                    ForEach(messages, id: \.self) { msg in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "arrow.right.circle.fill").foregroundStyle(.orange).font(.caption)
                            Text(msg).font(.subheadline)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(RoundedRectangle(cornerRadius: DS.rCard, style: .continuous).fill(Color.orange.opacity(0.10)))
            }
        }
    }

    private func generateInsights() -> [String] {
        var msgs: [String] = []
        if stats.onTimeRate < 0.5 && stats.completedSessions >= 3 {
            msgs.append("時間内完了率が\(Format.percent(stats.onTimeRate))です。予定時間を少し長めに見積もるか、タスクを分割してみましょう。")
        }
        if stats.estimationAccuracy < 0.6 && stats.completedSessions >= 3 {
            msgs.append("見積り精度が低めです。実績時間を参考に、次回の予定時間を調整すると精度が上がります。")
        }
        if stats.avgInterruptions >= 1.5 {
            msgs.append("平均\(String(format: "%.1f", stats.avgInterruptions))回の一時停止があります。通知オフや環境づくりで中断を減らせます。")
        }
        if let peak = stats.peakHour {
            msgs.append("\(peak)時台が最も集中できています。重要なタスクはこの時間帯に配置すると効果的です。")
        }
        if stats.executionRate < 0.6 && stats.completedSessions >= 3 {
            msgs.append("着手率が\(Format.percent(stats.executionRate))です。最初の5分だけやる、と決めると着手しやすくなります。")
        }
        if stats.streakDays >= 3 {
            msgs.append("\(stats.streakDays)日連続で集中できています。この調子を維持しましょう。")
        }
        return msgs
    }

    // MARK: - チャート

    private var activeDays: [DailyFocus] {
        stats.dailyFocus.filter { $0.focusMinutes > 0 || $0.onTimeCount + $0.overCount > 0 }
    }

    private var xUnit: Calendar.Component {
        switch period {
        case .day:   return .day
        case .week:  return .weekOfYear
        case .month: return .month
        }
    }

    private var xLabelFormat: Date.FormatStyle {
        switch period {
        case .day, .week: return .dateTime.month(.defaultDigits).day()
        case .month:      return .dateTime.month()
        }
    }

    private var scoreTrendChart: some View {
        let points = AnalyticsEngine.trend(sessions: sessions, execution: stats.executionRate, period: period)
        let empty = points.allSatisfy { !$0.hasData }
        return chartCard("集中スコアの推移") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Picker("期間", selection: $period) {
                        ForEach(TrendPeriod.allCases) { p in Text(p.label).tag(p) }
                    }
                    .pickerStyle(.segmented)

                    Picker("表示形式", selection: $chartStyle) {
                        ForEach(ScoreChartStyle.allCases) { s in
                            Image(systemName: s.symbol).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }

                Chart(points) { p in
                    if chartStyle == .bar {
                        BarMark(x: .value("期間", p.date, unit: xUnit),
                                y: .value("スコア", p.score))
                            .foregroundStyle(p.hasData ? Color.focusBlue : Color.focusBlue.opacity(0.12))
                            .cornerRadius(3)
                    } else {
                        LineMark(x: .value("期間", p.date),
                                 y: .value("スコア", p.score))
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(Color.focusBlue)
                        PointMark(x: .value("期間", p.date),
                                  y: .value("スコア", p.score))
                            .foregroundStyle(Color.focusBlue)
                            .symbolSize(p.hasData ? 40 : 0)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: xLabelFormat)
                    }
                }
                .frame(height: 180)

                if empty {
                    Text("まだ記録がありません。タスクを完了するとスコアが入ります。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var onTimeChart: some View {
        chartCard("日別の完了（時間内 / 超過）") {
            if !activeDays.isEmpty {
                // 集計期間(14日)の全域をX軸ドメインに固定。1日分でもバーが全幅に広がらず、
                // 軸が日内時刻に細分化されるのを防ぐ（FOCUSF-004）。
                let today = Calendar.current.startOfDay(for: Date())
                let lower = (stats.dailyFocus.first?.date ?? today).addingTimeInterval(-43200)
                let upper = (stats.dailyFocus.last?.date ?? today).addingTimeInterval(43200)
                Chart {
                    ForEach(activeDays) { d in
                        BarMark(x: .value("日", d.date, unit: .day),
                                y: .value("件数", d.onTimeCount))
                            .foregroundStyle(Color.onTimeGreen)
                        BarMark(x: .value("日", d.date, unit: .day),
                                y: .value("件数", d.overCount))
                            .foregroundStyle(Color.overRed)
                    }
                }
                .chartXScale(domain: lower...upper)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 3)) { value in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
                    }
                }
                .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
                .frame(height: 180)
            } else {
                notEnough
            }
        }
    }

    private var hourlyChart: some View {
        let active = stats.hourly.filter { $0.sessionCount > 0 }
        return chartCard("時間帯別の集中（色=時間内完了率）") {
            if !active.isEmpty {
                Chart(active) { h in
                    BarMark(x: .value("時", h.hour), y: .value("回数", h.sessionCount))
                        .foregroundStyle(by: .value("完了率", rateBucket(h.onTimeRate)))
                }
                .chartForegroundStyleScale([
                    "高(80%+)": Color.onTimeGreen,
                    "中(50-80%)": Color.focusBlue,
                    "低(<50%)": Color.overRed
                ])
                .chartXScale(domain: 0...23)
                .frame(height: 180)
            } else {
                notEnough
            }
        }
    }

    private func rateBucket(_ r: Double) -> String {
        switch r {
        case 0.8...: return "高(80%+)"
        case 0.5..<0.8: return "中(50-80%)"
        default: return "低(<50%)"
        }
    }

    private func chartCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .dsCardBackground()
    }

    private var notEnough: some View {
        Text("データが増えると表示されます")
            .font(.footnote).foregroundStyle(.secondary)
            .frame(height: 100).frame(maxWidth: .infinity)
    }
}
