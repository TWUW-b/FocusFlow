import SwiftUI

/// スコア・各指標の「どう計算されるか」をユーザーに開示する項目。
/// 分析タブや今日画面の ⓘ から `MetricInfoSheet` で表示する。
enum MetricInfo: String, Identifiable, CaseIterable {
    case totalScore, todayScore, onTimeRate, estimation, execution
    case followThrough, interruptions, responseLatency, focusTotal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .totalScore:      return "集中スコア"
        case .todayScore:      return "今日のスコア"
        case .onTimeRate:      return "時間内完了率"
        case .estimation:      return "見積り精度"
        case .execution:       return "着手率"
        case .followThrough:   return "遂行率"
        case .interruptions:   return "平均中断回数"
        case .responseLatency: return "平均反応時間"
        case .focusTotal:      return "累積集中時間"
        }
    }

    var symbol: String {
        switch self {
        case .totalScore, .todayScore: return "gauge.with.dots.needle.67percent"
        case .onTimeRate:      return "checkmark.circle"
        case .estimation:      return "scope"
        case .execution:       return "figure.walk"
        case .followThrough:   return "flag.checkered"
        case .interruptions:   return "pause.circle"
        case .responseLatency: return "bolt"
        case .focusTotal:      return "clock"
        }
    }

    /// 計算式（読める形）。
    var formula: String {
        switch self {
        case .totalScore, .todayScore:
            return "時間内完了率 × 30 ＋ 遂行率 × 20 ＋ 見積り精度 × 20 ＋ 中断の少なさ × 15 ＋ 着手率 × 15\n（中断の少なさ ＝ 1 ÷ (1 ＋ 平均中断回数)、結果を 0〜100 に丸め）"
        case .onTimeRate:
            return "予定時間内に完了した数 ÷ 完了した数"
        case .estimation:
            return "各完了で max(0, 1 − |実績 − 予定| ÷ 予定) を求め、その平均"
        case .execution:
            return "着手して完了したタスク数 ÷ (完了 ＋ 放置した延期 ＋ 見送り)"
        case .followThrough:
            return "中断せず完了したセッション数 ÷ 全セッション数"
        case .interruptions:
            return "一時停止した回数の合計 ÷ セッション数"
        case .responseLatency:
            return "通知発火 → 「やる」着手までの秒数の平均"
        case .focusTotal:
            return "全セッションの実作業秒の合計（1分未満は秒で表示）"
        }
    }

    /// 平易な説明。
    var detail: String {
        switch self {
        case .totalScore:
            return "5つの指標を重み付けして0〜100に合成した総合点です。時間内に終える・中断せずやりきる・見積りが正確・着手を先延ばししない、ほど高くなります。"
        case .todayScore:
            return "今日のセッションだけで同じ式を計算した、その日の集中度です（着手率は全体値を使用）。まだ実績がない日は0になります。"
        case .onTimeRate:
            return "実作業時間が予定以内だった割合。予定を長めに取る・タスクを分割すると上がります。"
        case .estimation:
            return "予定と実績がどれだけ一致したか。予定より大幅に短い/長いと下がります。実績を次の予定に反映すると精度が上がります。"
        case .execution:
            return "通知が来たタスクを逃げずに実際やった割合。延期や見送りで放置すると下がります。"
        case .followThrough:
            return "一度始めたら中断（破棄）せず最後までやれた割合です。"
        case .interruptions:
            return "1セッションあたり平均何回「一時停止」したか。少ないほど集中が途切れていません。"
        case .responseLatency:
            return "通知が鳴ってから着手するまでの速さ。発火予定より前に始めた場合は計上されず「—」になります。"
        case .focusTotal:
            return "これまでに集中した実作業時間の合計です。"
        }
    }

    /// 現在の値を stats から取り出して文字列化。todayScore は別途渡す。
    func currentValue(_ s: FocusStats, todayScore: Int? = nil) -> String {
        switch self {
        case .totalScore:      return "\(s.focusScore) / 100"
        case .todayScore:      return "\(todayScore ?? s.scoreTrend.last?.score ?? 0) / 100"
        case .onTimeRate:      return Format.percent(s.onTimeRate)
        case .estimation:      return Format.percent(s.estimationAccuracy)
        case .execution:       return Format.percent(s.executionRate)
        case .followThrough:   return Format.percent(s.followThroughRate)
        case .interruptions:   return String(format: "%.1f回", s.avgInterruptions)
        case .responseLatency: return s.avgResponseLatency.map { Format.clock(Int($0)) } ?? "—"
        case .focusTotal:      return Format.focusDuration(seconds: s.totalFocusSeconds)
        }
    }
}

/// 小さな ⓘ ボタン。タップで計算方法シートを開くのに使う。
struct InfoButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("計算方法を見る")
    }
}

/// 指標の「現在値・計算式・説明」を表示するシート。
struct MetricInfoSheet: View {
    let info: MetricInfo
    let stats: FocusStats
    var todayScore: Int? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 10) {
                        Image(systemName: info.symbol)
                            .font(.title2)
                            .foregroundStyle(Color.focusBlue)
                        Text("現在値")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(info.currentValue(stats, todayScore: todayScore))
                            .font(.title2.bold().monospacedDigit())
                    }
                    .padding()
                    .background(RoundedRectangle(cornerRadius: DS.rControl, style: .continuous).fill(Color.dsCard))

                    section("計算式") {
                        Text(info.formula)
                            .font(.callout.monospaced())
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    section("説明") {
                        Text(info.detail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text("すべて端末内のセッション記録だけから計算されます（外部送信なし）。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding()
            }
            .navigationTitle(info.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func section<Content: View>(_ heading: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(heading)
                .font(.caption).textCase(.uppercase)
                .foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
