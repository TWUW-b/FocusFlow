import Foundation
import SwiftData

/// 登録されたタスク。指定時刻に通知/バイブを発火し、集中作業へ導く。
@Model
final class TaskItem {
    @Attribute(.unique) var id: UUID
    var title: String
    var detail: String
    var createdAt: Date

    /// 通知を発火する時刻（offset モードでも登録時に絶対時刻へ確定して保持）。
    var scheduledAt: Date
    /// 指定方法（相対/絶対）— 表示・再編集用。
    private var scheduleModeRaw: String
    /// offset モードのときの「何分後」値（表示用）。
    var offsetMinutes: Int

    /// 予定所要時間（分）。表タイマーのカウントダウン初期値。
    var plannedMinutes: Int

    var notifyEnabled: Bool
    var hapticEnabled: Bool

    private var statusRaw: String
    var isArchived: Bool
    /// 延期（スヌーズ）した回数。先延ばし傾向の指標。
    var deferCount: Int

    /// このタスクに紐づく作業セッション（再実行/延期後の再着手で複数になり得る）。
    /// タスク削除時もセッション（記録）は残す（taskID/taskTitle をスナップショット保持しているため）。
    @Relationship(deleteRule: .nullify, inverse: \FocusSession.task)
    var sessions: [FocusSession]

    init(
        id: UUID = UUID(),
        title: String,
        detail: String = "",
        scheduledAt: Date,
        scheduleMode: ScheduleMode = .absolute,
        offsetMinutes: Int = 0,
        plannedMinutes: Int = 25,
        notifyEnabled: Bool = true,
        hapticEnabled: Bool = true,
        status: TaskStatus = .pending,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.scheduledAt = scheduledAt
        self.scheduleModeRaw = scheduleMode.rawValue
        self.offsetMinutes = offsetMinutes
        self.plannedMinutes = plannedMinutes
        self.notifyEnabled = notifyEnabled
        self.hapticEnabled = hapticEnabled
        self.statusRaw = status.rawValue
        self.isArchived = false
        self.deferCount = 0
        self.createdAt = createdAt
        self.sessions = []
    }

    var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    var scheduleMode: ScheduleMode {
        get { ScheduleMode(rawValue: scheduleModeRaw) ?? .absolute }
        set { scheduleModeRaw = newValue.rawValue }
    }

    var plannedSeconds: Int { plannedMinutes * 60 }

    /// 通知/スケジュール識別子（UNNotificationRequest.identifier に使用）。
    var notificationIdentifier: String { id.uuidString }

    /// まだ着手前で通知の対象になり得る状態か。
    var isPending: Bool {
        switch status {
        case .pending, .notified, .deferred: return true
        default: return false
        }
    }

    /// 最後に完了したセッション（記録表示用）。
    var lastCompletedSession: FocusSession? {
        sessions
            .filter { $0.outcome == .completed }
            .sorted { ($0.endedAt ?? .distantPast) > ($1.endedAt ?? .distantPast) }
            .first
    }
}
