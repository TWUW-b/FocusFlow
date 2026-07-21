import SwiftUI
import SwiftData

/// 通知/バイブ発火時の分岐 UI。
/// [やる] → 集中開始 / [今やらない] → [延期] or [消す]。
struct DecisionSheet: View {
    @Bindable var task: TaskItem
    let onStart: (TaskItem) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var showSnooze = false
    @State private var customSnoozeDate = Date().addingTimeInterval(1800)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header

                    // やる
                    Button {
                        onStart(task)
                    } label: {
                        VStack(spacing: 4) {
                            Label("やる", systemImage: "play.fill").font(.title3.bold())
                            Text("集中を開始（予定 \(Format.minutesLabel(task.plannedMinutes)))")
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Divider().overlay(Text("今やらない").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8).background(Color(.systemBackground)))

                    // 延期
                    VStack(spacing: 10) {
                        Button {
                            withAnimation { showSnooze.toggle() }
                        } label: {
                            Label("延期する", systemImage: "arrow.uturn.forward")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        if showSnooze { snoozeOptions }
                    }

                    // 見送り（記録に残す）
                    Button {
                        skip()
                    } label: {
                        Label("見送る（記録に残す）", systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .tint(.secondary)

                    // 消す
                    Button(role: .destructive) {
                        deleteTask()
                    } label: {
                        Label("消す（削除）", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .padding()
            }
            .navigationTitle("どうする？")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "bell.badge.fill")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text(task.title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            if !task.detail.isEmpty {
                Text(task.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Text("予定時刻 \(Format.time.string(from: task.scheduledAt))")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var snoozeOptions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                snoozeButton("10分", minutes: 10)
                snoozeButton("30分", minutes: 30)
                snoozeButton("1時間", minutes: 60)
            }
            Button("明日の朝 9:00") { snoozeToTomorrowMorning() }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

            DatePicker("時刻を指定して延期", selection: $customSnoozeDate, in: Date()...,
                       displayedComponents: [.date, .hourAndMinute])
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .font(.footnote)
            Button("この時刻に延期") { snooze(to: customSnoozeDate) }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: DS.rControl, style: .continuous).fill(Color.dsCard))
    }

    private func snoozeButton(_ label: String, minutes: Int) -> some View {
        Button(label) {
            snooze(to: Date().addingTimeInterval(TimeInterval(minutes * 60)))
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity)
    }

    // MARK: - アクション

    private func snooze(to date: Date) {
        task.scheduledAt = date
        task.status = .deferred
        task.deferCount += 1
        NotificationManager.shared.cancel(taskID: task.id)
        if task.notifyEnabled {
            NotificationManager.shared.schedule(
                taskID: task.id, title: task.title, body: task.detail,
                fireDate: date, useSound: true
            )
        }
        try? context.save()
        dismiss()
    }

    private func snoozeToTomorrowMorning() {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.day = (comps.day ?? 1) + 1
        comps.hour = 9; comps.minute = 0
        if let date = Calendar.current.date(from: comps) {
            snooze(to: date)
        }
    }

    private func skip() {
        task.status = .skipped
        NotificationManager.shared.cancel(taskID: task.id)
        try? context.save()
        dismiss()
    }

    private func deleteTask() {
        NotificationManager.shared.cancel(taskID: task.id)
        context.delete(task)
        try? context.save()
        dismiss()
    }
}
