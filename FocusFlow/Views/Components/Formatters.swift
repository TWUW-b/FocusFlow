import Foundation
import SwiftUI

enum Format {
    /// 秒 → "M:SS" または "H:MM:SS"。
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        return String(format: "%d:%02d", m, sec)
    }

    /// 秒 → "M分" / "H時間M分"。
    static func duration(_ seconds: Int) -> String {
        let m = max(0, seconds) / 60
        if m >= 60 { return "\(m / 60)時間\(m % 60)分" }
        return "\(m)分"
    }

    static func minutesLabel(_ minutes: Int) -> String {
        if minutes >= 60 { return "\(minutes / 60)時間\(minutes % 60)分" }
        return "\(minutes)分"
    }

    /// 集中時間の累積表示。1分未満は「秒」で示し、実績があるのに「0分」に見える丸めを防ぐ。
    static func focusDuration(seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 60 { return "\(s)秒" }
        let m = s / 60
        if m < 60 { return "\(m)分" }
        return "\(m / 60)時間\(m % 60)分"
    }

    static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "H:mm"
        return f
    }()

    static let dateTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "M月d日(E) H:mm"
        return f
    }()

    static let dayShort: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "M/d"
        return f
    }()

    static func percent(_ ratio: Double) -> String {
        "\(Int((ratio * 100).rounded()))%"
    }

    /// 着手までの目安。今日は残り時間、明日以降は短い相対/日付で示す（行が長くなり過ぎないように）。
    static func relativeUntil(_ date: Date, now: Date = Date()) -> String {
        let diff = Int(date.timeIntervalSince(now))
        if diff <= 0 { return "時間になりました" }
        let cal = Calendar.current
        if !cal.isDateInToday(date) {
            if cal.isDateInTomorrow(date) { return "明日" }
            let days = cal.dateComponents([.day],
                        from: cal.startOfDay(for: now),
                        to: cal.startOfDay(for: date)).day ?? 0
            if (2...6).contains(days) { return "\(days)日後" }
            return dayShort.string(from: date)   // 例: 7/25
        }
        let m = diff / 60
        if m < 60 { return "あと約\(m)分" }
        let h = m / 60
        return "あと約\(h)時間\(m % 60)分"
    }
}

// アクセントカラーは Theme.swift（デザインシステム）に集約。
