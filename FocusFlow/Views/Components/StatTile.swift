import SwiftUI

/// 分析画面などで使う数値タイル。
struct StatTile: View {
    let title: String
    let value: String
    var caption: String? = nil
    var symbol: String? = nil
    var tint: Color = .focusBlue
    /// 指定すると右上に ⓘ を表示し、タップでこのクロージャを呼ぶ（計算方法の表示など）。
    var onInfo: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption)
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let onInfo {
                    Spacer(minLength: 4)
                    InfoButton(action: onInfo)
                }
            }
            Text(value)
                .font(.title2.bold())
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
            if let caption {
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.s3 + 2)
        .dsCardBackground()
    }
}

/// 円形の集中スコアゲージ。内側は数値のみ（意味は文脈側のラベルで伝える）。
struct ScoreRing: View {
    let score: Int          // 0-100
    var size: CGFloat = 120
    var caption: String? = nil   // 必要な場合のみ内側に小ラベル

    private var ratio: Double { Double(score) / 100.0 }
    private var color: Color {
        switch score {
        case 80...: return .onTimeGreen
        case 55..<80: return .focusBlue
        case 30..<55: return .orange
        default: return .overRed
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(.systemGray5), lineWidth: 12)
            Circle()
                .trim(from: 0, to: ratio)
                .stroke(color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: score)
            VStack(spacing: 2) {
                Text("\(score)")
                    .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
                if let caption {
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
    }
}
