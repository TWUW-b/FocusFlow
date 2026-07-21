import Foundation
import SwiftData

/// 1回の集中作業セッション。表タイマー(予定)と裏ストップウォッチ(実績)の結果を保持し、
/// 集中力データの元データになる。
@Model
final class FocusSession {
    @Attribute(.unique) var id: UUID

    /// 分析時の再結合に使うタスクIDのスナップショット。
    var taskID: UUID
    /// タスク名のスナップショット（タスク削除後も記録に残す）。
    var taskTitle: String

    /// 予定所要時間（秒）— 表タイマーの初期値。
    var plannedSeconds: Int
    /// 実際に集中していた累積秒（一時停止を除く）— 裏ストップウォッチの蓄積。
    var accumulatedSeconds: Int

    var startedAt: Date
    var endedAt: Date?

    var pauseCount: Int
    var totalPausedSeconds: Int

    private var outcomeRaw: String
    /// 予定時間内に完了できたか（accumulatedSeconds <= plannedSeconds）。
    var completedOnTime: Bool

    /// 通知発火 → 「やる」着手までの反応時間（秒）。集中の立ち上がりの指標。
    var responseLatencySeconds: Int?
    /// 開始時刻の「時」(0-23)。時間帯別分析用に非正規化して保持。
    var startHour: Int

    // 振り返り（記録画面でユーザーが記入）
    var rating: Int          // 0=未評価, 1-5。改訂され得る現在値。
    /// 完了直後(その場)に付けた自己評価の瞬間値。ADR-002: 後からの改訂で上書きしない。
    var initialRating: Int = 0
    var reflectionNote: String
    var improvementNote: String
    var reflectedAt: Date?    // 最初に振り返りが記入された時刻（その場の反省）。
    /// 完了後に記録画面で振り返りを編集/追記した最終時刻。ADR-002: 後日追記の判定に使う。
    var lastEditedAt: Date? = nil

    @Relationship var task: TaskItem?

    init(
        id: UUID = UUID(),
        taskID: UUID,
        taskTitle: String,
        plannedSeconds: Int,
        startedAt: Date = Date(),
        responseLatencySeconds: Int? = nil
    ) {
        self.id = id
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.plannedSeconds = plannedSeconds
        self.accumulatedSeconds = 0
        self.startedAt = startedAt
        self.endedAt = nil
        self.pauseCount = 0
        self.totalPausedSeconds = 0
        self.outcomeRaw = SessionOutcome.completed.rawValue
        self.completedOnTime = false
        self.responseLatencySeconds = responseLatencySeconds
        self.startHour = Calendar.current.component(.hour, from: startedAt)
        self.rating = 0
        self.initialRating = 0
        self.reflectionNote = ""
        self.improvementNote = ""
        self.reflectedAt = nil
        self.lastEditedAt = nil
    }

    var outcome: SessionOutcome {
        get { SessionOutcome(rawValue: outcomeRaw) ?? .completed }
        set { outcomeRaw = newValue.rawValue }
    }

    /// 予定に対する超過秒（負なら予定内、正なら超過）。
    var overrunSeconds: Int { accumulatedSeconds - plannedSeconds }

    /// 見積り精度: 予定/実績（1.0 に近いほど正確、>1 は早く終わった、<1 は超過）。
    var estimationRatio: Double {
        guard accumulatedSeconds > 0 else { return 0 }
        return Double(plannedSeconds) / Double(accumulatedSeconds)
    }

    var hasReflection: Bool {
        rating > 0 || !reflectionNote.isEmpty || !improvementNote.isEmpty
    }

    /// 自己評価が完了時(その場)の瞬間値から改訂されたか（ADR-002）。
    var ratingRevised: Bool { rating != initialRating }

    /// 完了後に記録画面で振り返りを編集/追記したか（後日追記, ADR-002）。
    var wasEditedLater: Bool { lastEditedAt != nil }

    /// このセッション単体の集中スコア(0-100)。完了直後や記録で提示する。
    var sessionScore: Int { AnalyticsEngine.sessionScore(self) }
}
