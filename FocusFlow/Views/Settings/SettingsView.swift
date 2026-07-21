import SwiftUI
import SwiftData
import UIKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var notifications: NotificationManager

    @Query private var tasks: [TaskItem]
    @Query private var sessions: [FocusSession]

    @State private var showDeleteConfirm = false
    @State private var testScheduled = false

    // 新規タスクの既定（タスクごとの設定はやめ、ここで一括管理する）。
    @AppStorage("defaultNotifyEnabled") private var defaultNotify = true
    @AppStorage("defaultHapticEnabled") private var defaultHaptic = true

    var body: some View {
        NavigationStack {
            Form {
                Section("通知") {
                    LabeledContent("通知の許可") {
                        Text(authText).foregroundStyle(authColor)
                    }
                    if notifications.authorizationStatus == .notDetermined {
                        Button("通知を許可する") {
                            Task { _ = await notifications.requestAuthorization() }
                        }
                    } else if notifications.authorizationStatus == .denied {
                        Button("設定アプリを開く") { openSettings() }
                    }
                    Button {
                        notifications.sendTestNotification()
                        testScheduled = true
                    } label: {
                        Label("テスト通知を送る（5秒後）", systemImage: "bell.badge")
                    }
                    if testScheduled {
                        Text("5秒後に通知が届きます。アプリを閉じてホーム画面かロック画面でお試しください。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section {
                    Toggle(isOn: $defaultNotify) {
                        Label("通知＋専用サウンド", systemImage: "bell.badge.fill")
                    }
                    Toggle(isOn: $defaultHaptic) {
                        Label("バイブレーション", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    .disabled(!defaultNotify)
                } header: {
                    Text("新規タスクの既定")
                } footer: {
                    Text("これから登録するタスクに適用されます。タスク登録画面はタスク名と着手時間だけのシンプル構成です。")
                }

                Section("データ") {
                    LabeledContent("タスク数", value: "\(tasks.count)")
                    LabeledContent("記録セッション数", value: "\(sessions.filter { $0.endedAt != nil }.count)")
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("全データを削除", systemImage: "trash")
                    }
                }

                Section("このアプリについて") {
                    LabeledContent("名称", value: "FocusFlow")
                    LabeledContent("バージョン", value: "1.1")
                    Text("タスクを時刻で通知し、「やる/延期/消す」の分岐から集中作業へ導きます。予定と実績を記録し、集中力を可視化します。")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("集中力データについて") {
                    Text("""
                    記録から次の指標を算出しています:
                    ・時間内完了率 … 予定時間で終えられた割合
                    ・見積り精度 … 予定と実績の一致度
                    ・着手率 … 延期/見送りに対する実行の割合
                    ・遂行率 … 中断せず完了した割合
                    ・平均中断回数 … 集中の途切れやすさ
                    ・反応時間 … 通知から着手までの速さ
                    ・時間帯別 … 集中しやすい時間の発見
                    ・連続実行日数 … 習慣の継続
                    これらを合成した0-100の「集中スコア」を表示します。
                    """)
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .alert("全データを削除しますか？", isPresented: $showDeleteConfirm) {
                Button("削除する", role: .destructive) { deleteAll() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("すべてのタスクと記録が消えます。この操作は取り消せません。")
            }
        }
    }

    private var authText: String {
        switch notifications.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return "許可済み"
        case .denied: return "拒否"
        case .notDetermined: return "未設定"
        @unknown default: return "不明"
        }
    }

    private var authColor: Color {
        switch notifications.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .onTimeGreen
        case .denied: return .overRed
        default: return .secondary
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    private func deleteAll() {
        NotificationManager.shared.cancelAll()
        for t in tasks { context.delete(t) }
        for s in sessions { context.delete(s) }
        try? context.save()
    }
}
