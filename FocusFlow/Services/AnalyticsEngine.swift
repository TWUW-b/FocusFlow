import Foundation

/// 1日の集中サマリ（チャート用）。
struct DailyFocus: Identifiable {
    var id: Date { date }
    let date: Date
    let focusMinutes: Int
    let onTimeCount: Int
    let overCount: Int
}

/// 時間帯別の成績（ピーク集中帯の発見用）。
struct HourlyStat: Identifiable {
    var id: Int { hour }
    let hour: Int
    let sessionCount: Int
    let onTimeRate: Double // 0-1
    let focusMinutes: Int
}

/// 1日の集中スコア推移。
struct DailyScore: Identifiable {
    var id: Date { date }
    let date: Date
    let score: Int
}

/// 期間バケット（日/週/月）ごとの集中スコア。
struct TrendPoint: Identifiable {
    let date: Date          // バケット開始日
    let score: Int
    let hasData: Bool
    var id: Date { date }
}

/// 集中力の総合統計。
struct FocusStats {
    var totalSessions = 0
    var completedSessions = 0
    var onTimeRate = 0.0          // 予定時間内に完了できた割合
    var followThroughRate = 0.0   // 着手したものを中断せず完了した割合
    var estimationAccuracy = 0.0  // 見積り精度(0-1)
    var avgResponseLatency: Double? = nil // 通知→着手の平均秒
    var avgInterruptions = 0.0    // 1セッションあたり平均一時停止回数
    var executionRate = 0.0       // 着手率 = 実行/(実行+延期+見送り)
    var focusScore = 0            // 総合集中スコア 0-100
    var streakDays = 0            // 連続実行日数
    var totalFocusMinutes = 0     // 累積集中時間(分)
    var totalFocusSeconds = 0     // 累積集中時間(秒) — 1分未満も表示できるよう保持
    var peakHour: Int? = nil      // 最も成績の良い時間帯
    var dailyFocus: [DailyFocus] = []
    var hourly: [HourlyStat] = []
    var scoreTrend: [DailyScore] = []

    var hasData: Bool { totalSessions > 0 }
}

/// FocusSession / TaskItem から集中力指標を算出する純粋計算エンジン。
enum AnalyticsEngine {

    /// メインの集計。過去 `days` 日ぶんの日次系列も生成する。
    static func compute(
        sessions: [FocusSession],
        tasks: [TaskItem],
        days: Int = 30,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> FocusStats {
        var stats = FocusStats()
        guard !sessions.isEmpty else { return stats }

        let completed = sessions.filter { $0.outcome == .completed }
        stats.totalSessions = sessions.count
        stats.completedSessions = completed.count

        // 時間内完了率
        if !completed.isEmpty {
            stats.onTimeRate = Double(completed.filter { $0.completedOnTime }.count) / Double(completed.count)
        }

        // 着手→完了の遂行率（中断しなかった割合）
        stats.followThroughRate = Double(completed.count) / Double(sessions.count)

        // 見積り精度: 1 - |予定-実績|/予定 の平均（0未満は0でクリップ）
        let accSamples = completed.compactMap { s -> Double? in
            guard s.plannedSeconds > 0, s.accumulatedSeconds > 0 else { return nil }
            let err = abs(Double(s.accumulatedSeconds - s.plannedSeconds)) / Double(s.plannedSeconds)
            return max(0, 1 - err)
        }
        if !accSamples.isEmpty {
            stats.estimationAccuracy = accSamples.reduce(0, +) / Double(accSamples.count)
        }

        // 反応時間
        let latencies = sessions.compactMap { $0.responseLatencySeconds }.map(Double.init)
        if !latencies.isEmpty {
            stats.avgResponseLatency = latencies.reduce(0, +) / Double(latencies.count)
        }

        // 中断回数
        stats.avgInterruptions = Double(sessions.reduce(0) { $0 + $1.pauseCount }) / Double(sessions.count)

        // 着手率 vs 先延ばし率（distinct タスク単位で算出。完了済みタスクの過去の延期は数えない）
        let completedTaskIDs = Set(completed.map { $0.taskID })
        let executedTasks = completedTaskIDs.count
        let stalledDeferred = tasks.filter { $0.status == .deferred && !completedTaskIDs.contains($0.id) }.count
        let skippedTasks = tasks.filter { $0.status == .skipped && !completedTaskIDs.contains($0.id) }.count
        let denom = executedTasks + stalledDeferred + skippedTasks
        stats.executionRate = denom > 0 ? Double(executedTasks) / Double(denom) : 0

        // 累積集中時間
        stats.totalFocusSeconds = sessions.reduce(0) { $0 + $1.accumulatedSeconds }
        stats.totalFocusMinutes = stats.totalFocusSeconds / 60

        // 総合集中スコア
        stats.focusScore = focusScore(
            onTime: stats.onTimeRate,
            followThrough: stats.followThroughRate,
            estimation: stats.estimationAccuracy,
            avgInterruptions: stats.avgInterruptions,
            execution: stats.executionRate
        )

        // 連続実行日数
        stats.streakDays = streak(sessions: completed, calendar: calendar, now: now)

        // 日次系列（scoreTrend は見出しスコアと同じ着手率を用いて式を一致させる）
        stats.dailyFocus = dailyFocus(sessions: sessions, days: days, calendar: calendar, now: now)
        stats.scoreTrend = scoreTrend(sessions: sessions, execution: stats.executionRate,
                                      days: days, calendar: calendar, now: now)

        // 時間帯別（標本が少ない時間帯をピークにしないよう最低3セッションを要求）
        stats.hourly = hourly(sessions: sessions)
        stats.peakHour = stats.hourly
            .filter { $0.sessionCount >= 3 }
            .max { ($0.onTimeRate, $0.sessionCount) < ($1.onTimeRate, $1.sessionCount) }?
            .hour

        return stats
    }

    /// 1セッション単体の集中スコア(0-100)。完了直後にそのタスクの点数を出すのに使う。
    /// 全体スコアと同じ重み付け式を、そのセッション1件の値だけで評価する。
    static func sessionScore(_ s: FocusSession) -> Int {
        let completed = s.outcome == .completed
        let onTime = (completed && s.completedOnTime) ? 1.0 : 0.0
        let follow = completed ? 1.0 : 0.0
        let execution = completed ? 1.0 : 0.0
        let est: Double = (s.plannedSeconds > 0 && s.accumulatedSeconds > 0)
            ? max(0, 1 - abs(Double(s.accumulatedSeconds - s.plannedSeconds)) / Double(s.plannedSeconds))
            : 0
        return focusScore(onTime: onTime, followThrough: follow, estimation: est,
                          avgInterruptions: Double(s.pauseCount), execution: execution)
    }

    /// 総合集中スコア(0-100)。5要素の重み付け合成。
    static func focusScore(
        onTime: Double,
        followThrough: Double,
        estimation: Double,
        avgInterruptions: Double,
        execution: Double
    ) -> Int {
        let continuity = 1.0 / (1.0 + avgInterruptions) // 中断が少ないほど1に近い
        let raw =
            onTime * 30 +
            followThrough * 20 +
            estimation * 20 +
            continuity * 15 +
            execution * 15
        return Int(max(0, min(100, raw.rounded())))
    }

    // MARK: - 内部系列

    private static func dailyFocus(
        sessions: [FocusSession], days: Int, calendar: Calendar, now: Date
    ) -> [DailyFocus] {
        let today = calendar.startOfDay(for: now)
        var buckets: [Date: (sec: Int, onTime: Int, over: Int)] = [:]
        for s in sessions {
            let day = calendar.startOfDay(for: s.startedAt)
            var b = buckets[day] ?? (0, 0, 0)
            b.sec += s.accumulatedSeconds   // 秒で累積し分換算は最後に一度だけ（切り捨て累積を防ぐ）
            if s.outcome == .completed {
                if s.completedOnTime { b.onTime += 1 } else { b.over += 1 }
            }
            buckets[day] = b
        }
        return (0..<days).reversed().compactMap { offset -> DailyFocus? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let b = buckets[day] ?? (0, 0, 0)
            return DailyFocus(date: day, focusMinutes: b.sec / 60, onTimeCount: b.onTime, overCount: b.over)
        }
    }

    private static func scoreTrend(
        sessions: [FocusSession], execution: Double, days: Int, calendar: Calendar, now: Date
    ) -> [DailyScore] {
        let today = calendar.startOfDay(for: now)
        var byDay: [Date: [FocusSession]] = [:]
        for s in sessions {
            let day = calendar.startOfDay(for: s.startedAt)
            byDay[day, default: []].append(s)
        }
        return (0..<days).reversed().compactMap { offset -> DailyScore? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            guard let daySessions = byDay[day], !daySessions.isEmpty else {
                return DailyScore(date: day, score: 0)
            }
            let completed = daySessions.filter { $0.outcome == .completed }
            let onTime = completed.isEmpty ? 0 : Double(completed.filter { $0.completedOnTime }.count) / Double(completed.count)
            let follow = Double(completed.count) / Double(daySessions.count)
            let accSamples = completed.compactMap { s -> Double? in
                guard s.plannedSeconds > 0, s.accumulatedSeconds > 0 else { return nil }
                return max(0, 1 - abs(Double(s.accumulatedSeconds - s.plannedSeconds)) / Double(s.plannedSeconds))
            }
            let est = accSamples.isEmpty ? 0 : accSamples.reduce(0, +) / Double(accSamples.count)
            let interruptions = Double(daySessions.reduce(0) { $0 + $1.pauseCount }) / Double(daySessions.count)
            let score = focusScore(onTime: onTime, followThrough: follow, estimation: est,
                                   avgInterruptions: interruptions, execution: execution)
            return DailyScore(date: day, score: score)
        }
    }

    /// 日/週/月バケットごとの集中スコア推移。直近 `period.bucketCount` 個を、
    /// 実績のないバケットも 0 で埋めて返す（データが少なくても常にグラフを描けるように）。
    /// 着手率は見出しスコアと式を一致させるため全体値 `execution` を用いる。
    static func trend(
        sessions: [FocusSession],
        execution: Double,
        period: TrendPeriod,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> [TrendPoint] {
        func bucketStart(_ date: Date) -> Date {
            switch period {
            case .day:   return calendar.startOfDay(for: date)
            case .week:  return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
            case .month: return calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
            }
        }
        func advance(_ base: Date, by n: Int) -> Date? {
            switch period {
            case .day:   return calendar.date(byAdding: .day, value: n, to: base)
            case .week:  return calendar.date(byAdding: .weekOfYear, value: n, to: base)
            case .month: return calendar.date(byAdding: .month, value: n, to: base)
            }
        }

        var byBucket: [Date: [FocusSession]] = [:]
        for s in sessions {
            byBucket[bucketStart(s.startedAt), default: []].append(s)
        }

        let current = bucketStart(now)
        return (0..<period.bucketCount).reversed().compactMap { offset -> TrendPoint? in
            guard let start = advance(current, by: -offset) else { return nil }
            guard let group = byBucket[start], !group.isEmpty else {
                return TrendPoint(date: start, score: 0, hasData: false)
            }
            let completed = group.filter { $0.outcome == .completed }
            let onTime = completed.isEmpty ? 0 : Double(completed.filter { $0.completedOnTime }.count) / Double(completed.count)
            let follow = Double(completed.count) / Double(group.count)
            let accSamples = completed.compactMap { s -> Double? in
                guard s.plannedSeconds > 0, s.accumulatedSeconds > 0 else { return nil }
                return max(0, 1 - abs(Double(s.accumulatedSeconds - s.plannedSeconds)) / Double(s.plannedSeconds))
            }
            let est = accSamples.isEmpty ? 0 : accSamples.reduce(0, +) / Double(accSamples.count)
            let interruptions = Double(group.reduce(0) { $0 + $1.pauseCount }) / Double(group.count)
            let score = focusScore(onTime: onTime, followThrough: follow, estimation: est,
                                   avgInterruptions: interruptions, execution: execution)
            return TrendPoint(date: start, score: score, hasData: true)
        }
    }

    private static func hourly(sessions: [FocusSession]) -> [HourlyStat] {
        var byHour: [Int: [FocusSession]] = [:]
        for s in sessions { byHour[s.startHour, default: []].append(s) }
        return (0..<24).map { hour in
            let list = byHour[hour] ?? []
            let completed = list.filter { $0.outcome == .completed }
            let onTimeRate = completed.isEmpty ? 0 : Double(completed.filter { $0.completedOnTime }.count) / Double(completed.count)
            let minutes = list.reduce(0) { $0 + $1.accumulatedSeconds } / 60
            return HourlyStat(hour: hour, sessionCount: list.count, onTimeRate: onTimeRate, focusMinutes: minutes)
        }
    }

    private static func streak(sessions: [FocusSession], calendar: Calendar, now: Date) -> Int {
        guard !sessions.isEmpty else { return 0 }
        let days = Set(sessions.map { calendar.startOfDay(for: $0.startedAt) })
        var count = 0
        var cursor = calendar.startOfDay(for: now)
        // 今日まだ実績がなくても、昨日から連続していれば継続中とみなす。
        if !days.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
            if !days.contains(cursor) { return 0 }
        }
        while days.contains(cursor) {
            count += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return count
    }
}
