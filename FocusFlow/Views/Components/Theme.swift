import SwiftUI

/// FocusFlow デザインシステム（v1.1）。色・余白・角丸の単一の出典。
/// 画面固有の値をハードコードせず、ここのトークンとコンポーネントを使う。
enum DS {
    // 余白（8pt グリッド基調）
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s8: CGFloat = 32

    // 角丸
    static let rChip: CGFloat = 10
    static let rControl: CGFloat = 14
    static let rCard: CGFloat = 18
}

extension Color {
    // アクセント（ブランド）
    static let focusBlue = Color(red: 0.25, green: 0.50, blue: 0.95)
    static let onTimeGreen = Color(red: 0.20, green: 0.70, blue: 0.42)
    static let overRed = Color(red: 0.90, green: 0.35, blue: 0.32)

    // サーフェス
    static let dsCard = Color(.secondarySystemBackground)
    static let dsFill = Color(.tertiarySystemFill)
}

// MARK: - コンポーネント

/// 標準カードコンテナ。角丸・背景・余白を全画面で統一する。
struct DSCard<Content: View>: View {
    var padding: CGFloat = DS.s4
    var tint: Color? = nil          // 淡いアクセント背景にしたい時
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.rCard, style: .continuous)
                    .fill(tint?.opacity(0.12) ?? Color.dsCard)
            )
    }
}

/// カード見出し（画面内の小見出し）。
struct DSCardTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.headline)
    }
}

/// 選択肢チップ（プリセット等）。
struct DSChip: View {
    let label: String
    var selected: Bool = false
    var tint: Color = .focusBlue
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, DS.s3)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(selected ? tint.opacity(0.16) : Color.dsFill)
                )
                .foregroundStyle(selected ? tint : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

/// カード用の角丸背景を付ける修飾子（DSCard を使えない場面向け）。
extension View {
    func dsCardBackground(_ tint: Color? = nil) -> some View {
        background(
            RoundedRectangle(cornerRadius: DS.rCard, style: .continuous)
                .fill(tint?.opacity(0.12) ?? Color.dsCard)
        )
    }
}
