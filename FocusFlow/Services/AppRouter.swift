import Foundation
import SwiftUI

/// 通知応答や画面遷移を仲介するアプリ全体のルーター。
/// 通知デリゲート（バックグラウンド文脈）から受け取った意図を @MainActor 上で
/// SwiftUI に橋渡しし、SwiftData の変更はすべて UI 層のライブ ModelContext で行う。
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    /// 選択中のタブ。
    @Published var selectedTab: RootTab = .today

    /// 通知から届いた「このタスクに対する判断」。RootView が監視して処理する。
    @Published var pendingAction: PendingAction?

    /// 現在アクティブな集中セッションのタスクID（表タイマー表示制御）。
    @Published var activeTaskID: UUID?

    /// 分岐シートを表示すべきタスクID。
    @Published var decisionTaskID: UUID?

    /// タスク登録モーダルの提示。値が入るとその方式（タイマー/スケジュール）の
    /// 独立フォームをシート表示する。閉じると nil に戻る。
    @Published var addSheet: ScheduleMode?

    private init() {}

    struct PendingAction: Equatable {
        let taskID: UUID
        let type: NotificationActionType
        /// 同一通知の重複処理を避けるための識別トークン。
        let token: UUID
    }

    /// 通知デリゲートから呼ばれる。必ずメインアクターへ載せてから発行する。
    func enqueue(taskID: UUID, type: NotificationActionType) {
        pendingAction = PendingAction(taskID: taskID, type: type, token: UUID())
    }
}

enum RootTab: Hashable {
    case today, add, records, analytics, settings
}
