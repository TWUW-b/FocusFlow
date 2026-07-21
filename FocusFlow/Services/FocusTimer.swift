import Foundation
import SwiftData
import SwiftUI

/// 集中作業の計測エンジン。
/// - 表: 予定時間のカウントダウン（remainingSeconds / overtimeSeconds）
/// - 裏: 実作業時間を秒単位で累積するストップウォッチ（elapsedSeconds → FocusSession.accumulatedSeconds）
/// 経過は壁時計(Date)から算出するため、バックグラウンドに入っても誤差が出ない。
@MainActor
final class FocusTimer: ObservableObject {
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var isRunning = false
    @Published private(set) var isPaused = false
    @Published private(set) var activeSession: FocusSession?

    private var context: ModelContext?
    private var ticker: Timer?
    private var segmentStart: Date?      // 現在稼働中セグメントの開始（壁時計）
    private var baseAccumulated: Int = 0 // このセグメント開始前までの累積秒
    private var pauseStart: Date?
    private var crossedPlanned = false   // 予定到達バイブを一度だけ鳴らすフラグ
    private var fractionalCarry: Double = 0 // pause 毎の小数秒切り捨てを防ぐ繰り越し

    func attach(context: ModelContext) { self.context = context }

    var plannedSeconds: Int { activeSession?.plannedSeconds ?? 0 }
    var remainingSeconds: Int { max(0, plannedSeconds - elapsedSeconds) }
    var overtimeSeconds: Int { max(0, elapsedSeconds - plannedSeconds) }
    var isOvertime: Bool { elapsedSeconds > plannedSeconds }
    /// 予定に対する進捗(0...1、超過時は1)。
    var progress: Double {
        guard plannedSeconds > 0 else { return 0 }
        return min(1.0, Double(elapsedSeconds) / Double(plannedSeconds))
    }

    // MARK: - ライフサイクル

    /// 新規または再開のセッションを開始する。
    func start(session: FocusSession, hapticEnabled: Bool) {
        // 既に別セッションが稼働中なら、それを確定してから開始する（多重開始による孤児化を防ぐ）。
        if let current = activeSession, current.id != session.id {
            _ = abandon()
        }
        activeSession = session
        baseAccumulated = session.accumulatedSeconds
        fractionalCarry = 0
        segmentStart = Date()
        pauseStart = nil
        isRunning = true
        isPaused = false
        crossedPlanned = session.accumulatedSeconds >= session.plannedSeconds
        elapsedSeconds = session.accumulatedSeconds

        session.task?.status = .inProgress
        AppRouter.shared.activeTaskID = session.taskID

        if hapticEnabled { HapticManager.shared.impactStart() }
        NotificationManager.shared.schedulePlannedEnd(
            sessionID: session.id,
            taskTitle: session.taskTitle,
            fireDate: Date().addingTimeInterval(TimeInterval(session.plannedSeconds - session.accumulatedSeconds))
        )
        startTicker()
        save()
    }

    func pause() {
        guard isRunning, let start = segmentStart, let session = activeSession else { return }
        // 小数秒を繰り越して累積する（切り捨てによる過小計上を防ぐ）。
        let raw = fractionalCarry + Date().timeIntervalSince(start)
        let whole = Int(raw)
        baseAccumulated += whole
        fractionalCarry = raw - Double(whole)
        elapsedSeconds = baseAccumulated
        segmentStart = nil
        isRunning = false
        isPaused = true
        session.pauseCount += 1
        session.accumulatedSeconds = elapsedSeconds
        pauseStart = Date()
        stopTicker()
        // 一時停止中は予定到達通知が壁時計でずれて発火するため取り消す。
        NotificationManager.shared.cancelPlannedEnd(sessionID: session.id)
        HapticManager.shared.tick()
        save()
    }

    func resume() {
        guard isPaused, let session = activeSession else { return }
        if let ps = pauseStart {
            session.totalPausedSeconds += Int(Date().timeIntervalSince(ps))
        }
        pauseStart = nil
        segmentStart = Date()
        isRunning = true
        isPaused = false
        // 予定到達通知を「残りの作業秒数」で再スケジュール（壁時計ではなく実作業時間基準）。
        let remaining = plannedSeconds - elapsedSeconds
        if remaining > 0 {
            NotificationManager.shared.schedulePlannedEnd(
                sessionID: session.id,
                taskTitle: session.taskTitle,
                fireDate: Date().addingTimeInterval(TimeInterval(remaining))
            )
        }
        startTicker()
        HapticManager.shared.tick()
    }

    /// 完了。予定内かどうかを確定して保存し、振り返り対象の Session を返す。
    @discardableResult
    func complete() -> FocusSession? {
        guard let session = activeSession else { return nil }
        syncElapsed()
        session.accumulatedSeconds = elapsedSeconds
        session.endedAt = Date()
        session.completedOnTime = elapsedSeconds <= session.plannedSeconds
        session.outcome = .completed
        session.task?.status = .done
        finish(session)
        HapticManager.shared.success()
        return session
    }

    /// 中断。記録は残し、タスクは見送り扱い。
    @discardableResult
    func abandon() -> FocusSession? {
        guard let session = activeSession else { return nil }
        syncElapsed()
        session.accumulatedSeconds = elapsedSeconds
        session.endedAt = Date()
        session.completedOnTime = false
        session.outcome = .abandoned
        session.task?.status = .skipped
        finish(session)
        return session
    }

    private func finish(_ session: FocusSession) {
        NotificationManager.shared.cancelPlannedEnd(sessionID: session.id)
        stopTicker()
        isRunning = false
        isPaused = false
        segmentStart = nil
        AppRouter.shared.activeTaskID = nil
        activeSession = nil
        save()
    }

    // MARK: - バックグラウンド復帰

    /// フォアグラウンド復帰時に壁時計から経過を再計算する。
    func refreshFromClock() {
        guard isRunning else { return }
        syncElapsed()
        startTicker() // background で無効化された可能性があるので張り直す
    }

    /// 未完了セッションが残っていれば復元（アプリ再起動時）。
    func restoreIfNeeded(from session: FocusSession, hapticEnabled: Bool) {
        // 直近の累積から一時停止状態で復元し、ユーザーの再開操作を待つ。
        activeSession = session
        baseAccumulated = session.accumulatedSeconds
        fractionalCarry = 0
        elapsedSeconds = session.accumulatedSeconds
        isRunning = false
        isPaused = true
        segmentStart = nil
        crossedPlanned = session.accumulatedSeconds >= session.plannedSeconds
        // 起動前にスケジュール済みの予定到達通知は壁時計基準で古いため取り消す（再開時に再設定）。
        NotificationManager.shared.cancelPlannedEnd(sessionID: session.id)
        AppRouter.shared.activeTaskID = session.taskID
    }

    // MARK: - 内部

    private func syncElapsed() {
        if isRunning, let start = segmentStart {
            elapsedSeconds = baseAccumulated + Int(fractionalCarry + Date().timeIntervalSince(start))
        } else {
            elapsedSeconds = baseAccumulated
        }
        activeSession?.accumulatedSeconds = elapsedSeconds
        // 予定到達で一度だけバイブ。
        if !crossedPlanned, elapsedSeconds >= plannedSeconds, plannedSeconds > 0 {
            crossedPlanned = true
            HapticManager.shared.alarmBurst()
        }
    }

    private func startTicker() {
        stopTicker()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.onTick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func onTick() {
        syncElapsed()
        // 30秒ごとに永続化（クラッシュ耐性）。
        if elapsedSeconds % 30 == 0 { save() }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func save() {
        try? context?.save()
    }
}
