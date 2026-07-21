import Foundation
import UIKit
import CoreHaptics

/// バイブレーション/ハプティクスを扱う。フォアグラウンドでの着手・完了・
/// 通知強調時に振動を与える。通知本体のバイブはシステムがサウンドに付随して鳴らす。
@MainActor
final class HapticManager {
    static let shared = HapticManager()

    private var engine: CHHapticEngine?
    private let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private init() {
        prepareEngine()
    }

    private func prepareEngine() {
        guard supportsHaptics else { return }
        do {
            engine = try CHHapticEngine()
            engine?.isAutoShutdownEnabled = true
            try engine?.start()
            engine?.resetHandler = { [weak self] in
                try? self?.engine?.start()
            }
        } catch {
            engine = nil
        }
    }

    /// 着手の合図（軽め）。
    func impactStart() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// 完了の合図（成功フィードバック）。
    func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// 一時停止/操作の軽いフィードバック。
    func tick() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// 通知強調用の連続バイブ（アプリがフォアグラウンドで通知を受けた時など）。
    func alarmBurst() {
        guard supportsHaptics, let engine else {
            // フォールバック: 標準の警告フィードバックを数回
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(.warning)
            return
        }
        var events: [CHHapticEvent] = []
        for i in 0..<6 {
            let t = Double(i) * 0.35
            let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0)
            let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.7)
            events.append(CHHapticEvent(eventType: .hapticTransient,
                                        parameters: [intensity, sharpness],
                                        relativeTime: t))
        }
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: 0)
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
}
