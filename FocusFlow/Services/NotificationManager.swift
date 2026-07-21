import Foundation
import UserNotifications
import UIKit

/// ローカル通知のスケジューリングと応答処理を担う。
/// 応答はすべて AppRouter（@MainActor）へ橋渡しし、SwiftData の変更は UI 層で行う。
final class NotificationManager: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    @Published var authorizationStatus: UNAuthorizationStatus = .notDetermined

    private let center = UNUserNotificationCenter.current()

    private override init() {
        super.init()
    }

    /// アプリ起動時に呼ぶ: デリゲート設定 + カテゴリ登録。
    func configure() {
        center.delegate = self
        registerCategories()
        refreshAuthorizationStatus()
    }

    /// 通知許可をリクエスト（標準: alert + sound + badge。Critical Alert は使わない）。
    func requestAuthorization() async -> Bool {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            await MainActor.run { self.refreshAuthorizationStatus() }
            return granted
        } catch {
            return false
        }
    }

    func refreshAuthorizationStatus() {
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.authorizationStatus = settings.authorizationStatus
            }
        }
    }

    private func registerCategories() {
        let start = UNNotificationAction(
            identifier: NotificationConstants.actionStart,
            title: "やる（集中開始）",
            options: [.foreground]
        )
        let snooze = UNNotificationAction(
            identifier: NotificationConstants.actionSnooze,
            title: "延期",
            options: [.foreground]
        )
        let dismiss = UNNotificationAction(
            identifier: NotificationConstants.actionDismiss,
            title: "見送り / 削除",
            options: [.foreground, .destructive]
        )
        let category = UNNotificationCategory(
            identifier: NotificationConstants.categoryId,
            actions: [start, snooze, dismiss],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([category])
    }

    // MARK: - スケジューリング（値型のみ受け取り、@Model を跨がない）

    func schedule(taskID: UUID, title: String, body: String, fireDate: Date, useSound: Bool) {
        guard fireDate > Date() else { return } // 過去時刻はスケジュールしない
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body.isEmpty ? "集中して取り組みましょう。" : body
        content.categoryIdentifier = NotificationConstants.categoryId
        content.userInfo = [NotificationConstants.taskIDKey: taskID.uuidString]
        // .active（既定）。集中モードを貫通する .timeSensitive は Time Sensitive
        // Notifications 権限が必要で、無料署名では付与できないため使わない（README 参照）。
        content.interruptionLevel = .active
        if useSound {
            content.sound = UNNotificationSound(
                named: UNNotificationSoundName(rawValue: NotificationConstants.soundFileName)
            )
        } else {
            content.sound = .default
        }

        let comps = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: fireDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(
            identifier: taskID.uuidString, content: content, trigger: trigger
        )
        center.add(request)
    }

    func cancel(taskID: UUID) {
        let id = taskID.uuidString
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }

    // MARK: - 予定時間到達の通知（作業中の裏で発火し、区切りを促す）

    func schedulePlannedEnd(sessionID: UUID, taskTitle: String, fireDate: Date) {
        guard fireDate > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "予定時間に到達"
        content.body = "「\(taskTitle)」の予定時間です。区切りをつけましょう。"
        content.sound = .default
        content.interruptionLevel = .active
        let interval = max(1, fireDate.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: "plannedend-\(sessionID.uuidString)", content: content, trigger: trigger
        )
        center.add(request)
    }

    func cancelPlannedEnd(sessionID: UUID) {
        center.removePendingNotificationRequests(
            withIdentifiers: ["plannedend-\(sessionID.uuidString)"]
        )
    }

    /// 実機で通知・サウンド・バイブを確認するためのテスト通知（5秒後）。
    func sendTestNotification() {
        let content = UNMutableNotificationContent()
        content.title = "テスト通知"
        content.body = "この音とバイブが指定時刻に鳴ります。"
        content.interruptionLevel = .active
        content.sound = UNNotificationSound(
            named: UNNotificationSoundName(rawValue: NotificationConstants.soundFileName)
        )
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(
            identifier: "test-\(UUID().uuidString)", content: content, trigger: trigger
        )
        center.add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// フォアグラウンドでも通知を表示し、サウンド＋バイブを鳴らす。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in HapticManager.shared.alarmBurst() }
        completionHandler([.banner, .list, .sound, .badge])
    }

    /// 通知タップ / アクション選択に応答。
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        guard let idString = userInfo[NotificationConstants.taskIDKey] as? String,
              let taskID = UUID(uuidString: idString) else {
            completionHandler(); return
        }

        let type: NotificationActionType
        switch response.actionIdentifier {
        case NotificationConstants.actionStart: type = .start
        case NotificationConstants.actionSnooze: type = .snooze
        case NotificationConstants.actionDismiss: type = .dismiss
        case UNNotificationDefaultActionIdentifier: type = .open
        case UNNotificationDismissActionIdentifier:
            completionHandler(); return // スワイプ削除は何もしない
        default: type = .open
        }

        Task { @MainActor in
            AppRouter.shared.enqueue(taskID: taskID, type: type)
        }
        completionHandler()
    }
}
