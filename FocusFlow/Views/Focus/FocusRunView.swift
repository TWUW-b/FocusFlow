import SwiftUI
import SwiftData

/// 作業中の表タイマー画面。予定時間のカウントダウンを大きく表示し、
/// 裏で累積している実作業時間（ストップウォッチ）も併記する。
struct FocusRunView: View {
    let onDismiss: () -> Void

    @EnvironmentObject private var focusTimer: FocusTimer
    @Environment(\.modelContext) private var context

    @State private var finishedSession: FocusSession?
    @State private var showAbandonConfirm = false

    var body: some View {
        ZStack {
            backgroundGradient.ignoresSafeArea()
            if let session = finishedSession {
                FinishSummaryView(session: session, onClose: {
                    // その場の自己評価を瞬間値として確定（以後の改訂で上書きしない, ADR-002）。
                    session.initialRating = session.rating
                    session.reflectedAt = session.hasReflection ? Date() : session.reflectedAt
                    try? context.save()
                    onDismiss()
                })
            } else if focusTimer.activeSession != nil {
                runningView
            } else {
                // フォールバック（想定外に activeSession が無い場合）
                VStack {
                    Text("作業セッションがありません").foregroundStyle(.secondary)
                    Button("閉じる", action: onDismiss).buttonStyle(.bordered)
                }
            }
        }
        .alert("作業を中断しますか？", isPresented: $showAbandonConfirm) {
            Button("中断する", role: .destructive) {
                if let s = focusTimer.abandon() { finishedSession = s }
            }
            Button("続ける", role: .cancel) {}
        } message: {
            Text("ここまでの経過は記録に残ります。")
        }
    }

    private var backgroundGradient: LinearGradient {
        let top: Color = focusTimer.isOvertime ? Color.overRed.opacity(0.18) : Color.focusBlue.opacity(0.16)
        return LinearGradient(colors: [top, Color(.systemBackground)],
                              startPoint: .top, endPoint: .center)
    }

    private var runningView: some View {
        VStack(spacing: 28) {
            // タスク名
            VStack(spacing: 6) {
                Text(focusTimer.activeSession?.taskTitle ?? "")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(statusLabel)
                    .font(.subheadline)
                    .foregroundStyle(focusTimer.isOvertime ? Color.overRed : Color.secondary)
            }
            .padding(.top, 40)

            timerRing

            // 裏ストップウォッチ（実作業時間）
            HStack(spacing: 24) {
                metric("実作業時間", Format.clock(focusTimer.elapsedSeconds), .focusBlue)
                metric("予定", Format.minutesLabel((focusTimer.activeSession?.plannedSeconds ?? 0) / 60), .secondary)
                metric("一時停止", "\(focusTimer.activeSession?.pauseCount ?? 0)回", .secondary)
            }

            Spacer()

            controls
        }
        .padding()
    }

    private var timerRing: some View {
        ZStack {
            Circle().stroke(Color(.systemGray5), lineWidth: 16)
            Circle()
                .trim(from: 0, to: focusTimer.progress)
                .stroke(focusTimer.isOvertime ? Color.overRed : Color.focusBlue,
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.3), value: focusTimer.progress)
            VStack(spacing: 4) {
                if focusTimer.isOvertime {
                    Text("予定超過")
                        .font(.caption).foregroundStyle(Color.overRed)
                    Text("+\(Format.clock(focusTimer.overtimeSeconds))")
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.overRed)
                        .monospacedDigit()
                } else {
                    Text("残り")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(Format.clock(focusTimer.remainingSeconds))
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                }
            }
        }
        .frame(width: 260, height: 260)
    }

    private var controls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    focusTimer.isPaused ? focusTimer.resume() : focusTimer.pause()
                } label: {
                    Label(focusTimer.isPaused ? "再開" : "一時停止",
                          systemImage: focusTimer.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    showAbandonConfirm = true
                } label: {
                    Label("中断", systemImage: "xmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(.secondary)
            }

            Button {
                if let s = focusTimer.complete() { finishedSession = s }
            } label: {
                Label("完了！", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.onTimeGreen)
        }
    }

    private var statusLabel: String {
        if focusTimer.isPaused { return "一時停止中" }
        if focusTimer.isOvertime { return "予定時間を超えています" }
        return "集中中"
    }

    private func metric(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).foregroundStyle(tint).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// 完了直後の結果サマリ＋その場で書ける振り返り。
struct FinishSummaryView: View {
    @Bindable var session: FocusSession
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                resultHeader

                RatingStars(rating: $session.rating)

                reflectionField("うまくいった点・気づき", text: $session.reflectionNote,
                                placeholder: "集中できた要因、途中で気が散った原因など")
                reflectionField("次への改善・方針", text: $session.improvementNote,
                                placeholder: "次はどうする？ 見積り時間の調整、環境の工夫など")

                Button {
                    onClose()
                } label: {
                    Text("保存して閉じる").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding()
        }
    }

    private var resultHeader: some View {
        let onTime = session.completedOnTime && session.outcome == .completed
        let abandoned = session.outcome == .abandoned
        return VStack(spacing: 10) {
            Image(systemName: abandoned ? "pause.circle.fill" : (onTime ? "checkmark.seal.fill" : "clock.badge.exclamationmark.fill"))
                .font(.system(size: 56))
                .foregroundStyle(abandoned ? Color.secondary : (onTime ? Color.onTimeGreen : Color.overRed))
            Text(abandoned ? "中断しました" : (onTime ? "予定時間内に完了！" : "完了（予定超過）"))
                .font(.title2.bold())
            Text(session.taskTitle).font(.headline).foregroundStyle(.secondary)

            VStack(spacing: 4) {
                ScoreRing(score: session.sessionScore, size: 96)
                Text("このタスクのスコア").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 6)

            HStack(spacing: 20) {
                summaryMetric("実作業", Format.clock(session.accumulatedSeconds))
                summaryMetric("予定", Format.clock(session.plannedSeconds))
                summaryMetric(session.overrunSeconds >= 0 ? "超過" : "短縮",
                              Format.clock(abs(session.overrunSeconds)))
            }
            .padding(.top, 4)
        }
        .padding(.top, 30)
    }

    private func summaryMetric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func reflectionField(_ title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            ZStack(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder).foregroundStyle(.tertiary).font(.footnote).padding(8)
                }
                TextEditor(text: text)
                    .frame(minHeight: 70)
                    .scrollContentBackground(.hidden)
            }
            .background(RoundedRectangle(cornerRadius: DS.rChip, style: .continuous).fill(Color.dsCard))
        }
    }
}

/// 5段階評価の星。
struct RatingStars: View {
    @Binding var rating: Int
    var body: some View {
        VStack(spacing: 6) {
            Text("集中度の自己評価").font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                ForEach(1...5, id: \.self) { i in
                    Image(systemName: i <= rating ? "star.fill" : "star")
                        .font(.title2)
                        .foregroundStyle(i <= rating ? Color.yellow : Color(.systemGray4))
                        .onTapGesture { rating = i }
                }
            }
        }
    }
}
