import Foundation

/// タスクの状態遷移。通知発火 → 分岐 → 作業中 → 完了/延期/削除 を表す。
enum TaskStatus: String, Codable, CaseIterable {
    case pending      // 登録済み・通知待ち
    case notified     // 通知が発火し、ユーザーの判断待ち
    case inProgress   // 「やる」を選択し作業中（表タイマー稼働）
    case paused       // 一時停止
    case done         // 完了
    case deferred     // 延期（スヌーズ）
    case skipped      // やらなかった（記録は残す）

    var label: String {
        switch self {
        case .pending: return "予定"
        case .notified: return "判断待ち"
        case .inProgress: return "作業中"
        case .paused: return "一時停止"
        case .done: return "完了"
        case .deferred: return "延期"
        case .skipped: return "見送り"
        }
    }

    var symbolName: String {
        switch self {
        case .pending: return "clock"
        case .notified: return "bell.badge"
        case .inProgress: return "play.circle.fill"
        case .paused: return "pause.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .deferred: return "arrow.uturn.forward.circle"
        case .skipped: return "xmark.circle"
        }
    }
}

/// スケジュール指定方法。①何時間後（相対） or ②日時指定（絶対）。
enum ScheduleMode: String, Codable, CaseIterable, Identifiable {
    case offset    // 何時間・何分後
    case absolute  // 日時を指定

    var id: String { rawValue }

    var label: String {
        switch self {
        case .offset: return "何分後"
        case .absolute: return "日時指定"
        }
    }

    /// 用途の呼称（タイマー / スケジュール）。導線アイコンとセットで使う。
    var title: String {
        switch self {
        case .offset: return "タイマー"
        case .absolute: return "スケジュール"
        }
    }

    var systemImage: String {
        switch self {
        case .offset: return "timer"
        case .absolute: return "calendar"
        }
    }

    /// 用途の説明（この方式が向いている場面）。
    var purpose: String {
        switch self {
        case .offset: return "今日のタスクを直前に登録"
        case .absolute: return "明日以降の予定を前もって設定"
        }
    }
}

/// 分析のトレンド集計期間。
enum TrendPeriod: String, CaseIterable, Identifiable {
    case day, week, month

    var id: String { rawValue }

    var label: String {
        switch self {
        case .day: return "日次"
        case .week: return "週次"
        case .month: return "月次"
        }
    }

    /// 表示するバケット数（直近何期間ぶんを見せるか）。
    var bucketCount: Int {
        switch self {
        case .day: return 14
        case .week: return 8
        case .month: return 6
        }
    }
}

/// スコア推移グラフの表示形式（棒 / 折れ線）。
enum ScoreChartStyle: String, CaseIterable, Identifiable {
    case bar, line

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .bar:  return "chart.bar.fill"
        case .line: return "chart.xyaxis.line"
        }
    }

    var label: String {
        switch self {
        case .bar:  return "棒グラフ"
        case .line: return "折れ線"
        }
    }
}

/// 作業セッションの結末。
enum SessionOutcome: String, Codable {
    case completed   // 完了まで到達
    case abandoned   // 中断

    var label: String {
        switch self {
        case .completed: return "完了"
        case .abandoned: return "中断"
        }
    }
}

/// 通知アクション（ロック画面のクイックアクション / アプリ内分岐 共通）。
enum NotificationActionType: String {
    case start   // 今やる
    case snooze  // 延期
    case dismiss // やらない/削除
    case open    // 通知タップ（分岐シートを開く）
}

enum NotificationConstants {
    static let categoryId = "FOCUS_TASK"
    static let actionStart = "ACTION_START"
    static let actionSnooze = "ACTION_SNOOZE"
    static let actionDismiss = "ACTION_DISMISS"
    /// バンドルした通知サウンドのファイル名（Resources/alarm.wav）。
    static let soundFileName = "alarm.wav"
    /// userInfo に載せるタスクID のキー。
    static let taskIDKey = "taskID"
}
