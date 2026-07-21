import SwiftUI
import SwiftData

/// 1セッションの詳細＋振り返り編集。評価・フィードバック・改善方針を記入できる。
/// ADR-002: テキストは自由に後編集可、★は瞬間値を保持して改訂を区別、後日編集は印を付ける。
struct SessionDetailView: View {
    @Bindable var session: FocusSession
    @Environment(\.modelContext) private var context

    /// 画面表示時点の内容スナップショット（後日編集の検知用）。
    @State private var snapshot: Snapshot?

    private struct Snapshot: Equatable {
        var rating: Int
        var note: String
        var improve: String
    }

    var body: some View {
        Form {
            Section("結果") {
                LabeledContent("タスク", value: session.taskTitle)
                LabeledContent("開始", value: Format.dateTime.string(from: session.startedAt))
                if let end = session.endedAt {
                    LabeledContent("終了", value: Format.dateTime.string(from: end))
                }
                LabeledContent("予定時間", value: Format.clock(session.plannedSeconds))
                LabeledContent("実作業時間", value: Format.clock(session.accumulatedSeconds))
                LabeledContent("予定との差") {
                    Text((session.overrunSeconds >= 0 ? "+" : "-") + Format.clock(abs(session.overrunSeconds)))
                        .foregroundStyle(session.completedOnTime ? Color.onTimeGreen : Color.overRed)
                }
                LabeledContent("一時停止", value: "\(session.pauseCount)回")
                if let latency = session.responseLatencySeconds {
                    LabeledContent("反応時間", value: Format.clock(latency))
                }
                LabeledContent("判定") {
                    if session.outcome == .abandoned {
                        Text("中断").foregroundStyle(.secondary)
                    } else {
                        Text(session.completedOnTime ? "時間内完了" : "予定超過")
                            .foregroundStyle(session.completedOnTime ? Color.onTimeGreen : Color.overRed)
                    }
                }
                LabeledContent("このタスクのスコア", value: "\(session.sessionScore) / 100")
                if session.wasEditedLater {
                    LabeledContent("振り返り") { LaterEditBadge() }
                }
            }

            Section("自己評価") {
                RatingStars(rating: $session.rating)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                if session.ratingRevised {
                    Text(session.initialRating == 0
                         ? "完了時は未評価 → 後から ★\(session.rating) を記入"
                         : "完了時 ★\(session.initialRating) → ★\(session.rating) に改訂")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("うまくいった点・気づき") {
                TextEditor(text: $session.reflectionNote)
                    .frame(minHeight: 90)
            }

            Section("次への改善・方針") {
                TextEditor(text: $session.improvementNote)
                    .frame(minHeight: 90)
            }
        }
        .navigationTitle("振り返り")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if snapshot == nil {
                snapshot = Snapshot(rating: session.rating,
                                    note: session.reflectionNote,
                                    improve: session.improvementNote)
            }
        }
        .onDisappear {
            let current = Snapshot(rating: session.rating,
                                   note: session.reflectionNote,
                                   improve: session.improvementNote)
            // 記録画面(=完了後)で内容が変わったら「後日追記」として記録する。
            if let base = snapshot, base != current {
                session.lastEditedAt = Date()
            }
            if session.hasReflection && session.reflectedAt == nil {
                session.reflectedAt = Date()
            }
            try? context.save()
        }
    }
}

/// 「後日追記」バッジ。その場の反省と後から追記した反省を区別する（ADR-002）。
struct LaterEditBadge: View {
    var body: some View {
        Text("後日追記")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.focusBlue.opacity(0.15)))
            .foregroundStyle(Color.focusBlue)
    }
}
