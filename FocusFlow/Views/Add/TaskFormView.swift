import SwiftUI
import SwiftData

// タスク登録は「タイマーで追加」「スケジュールで追加」の2つの独立モーダルに完全分離。
// 基本項目はタスク名＋着手時間＋予定所要時間（既定25分）。メモは任意。
// 通知/バイブはタスクごとではなく設定画面の既定（AppStorage）を適用する。

/// 共通の予定所要時間の選択肢と保存処理。
private let plannedOptions = [5, 10, 15, 20, 25, 30, 45, 60, 90, 120]

private func createTask(
    context: ModelContext,
    title: String, detail: String,
    fireDate: Date, mode: ScheduleMode, offsetMinutes: Int,
    plannedMinutes: Int, notifyEnabled: Bool, hapticEnabled: Bool
) {
    let trimmed = title.trimmingCharacters(in: .whitespaces)
    let task = TaskItem(
        title: trimmed,
        detail: detail.trimmingCharacters(in: .whitespacesAndNewlines),
        scheduledAt: fireDate,
        scheduleMode: mode,
        offsetMinutes: mode == .offset ? offsetMinutes : 0,
        plannedMinutes: plannedMinutes,
        notifyEnabled: notifyEnabled,
        hapticEnabled: hapticEnabled
    )
    context.insert(task)
    try? context.save()
    if notifyEnabled {
        NotificationManager.shared.schedule(
            taskID: task.id, title: trimmed,
            body: detail.isEmpty ? "集中して取り組みましょう。" : detail,
            fireDate: fireDate, useSound: true
        )
    }
}

/// 基本項目①: タスク名（最上部・自動フォーカス）。
private struct TaskNameField: View {
    @Binding var title: String
    var titleField: FocusState<Bool>.Binding

    var body: some View {
        Section {
            TextField("タスク名（例: 企画書を書く）", text: $title)
                .font(.headline)
                .focused(titleField)
                .submitLabel(.done)
        }
    }
}

/// 補助項目: 予定所要時間（既定25分）＋メモ（任意）。着手時間の後ろに置く。
private struct DurationMemoFields: View {
    @Binding var detail: String
    @Binding var plannedMinutes: Int

    var body: some View {
        Section("集中する時間") {
            Picker("予定所要時間", selection: $plannedMinutes) {
                ForEach(plannedOptions, id: \.self) { m in
                    Text(Format.minutesLabel(m)).tag(m)
                }
            }
        }
        Section("メモ（任意）") {
            ZStack(alignment: .topLeading) {
                if detail.isEmpty {
                    Text("内容・気づきなど（任意）")
                        .foregroundStyle(.tertiary).padding(.top, 8)
                }
                TextEditor(text: $detail).frame(minHeight: 60)
            }
        }
    }
}

// MARK: - タイマーで追加（何分後）

struct TimerAddSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("defaultNotifyEnabled") private var defaultNotify = true
    @AppStorage("defaultHapticEnabled") private var defaultHaptic = true

    @State private var title = ""
    @State private var detail = ""
    @State private var offsetHours = 0
    @State private var offsetMinutes = 30
    @State private var plannedMinutes = 25
    @FocusState private var titleFocused: Bool

    private var fireDate: Date {
        Date().addingTimeInterval(TimeInterval(offsetHours * 3600 + offsetMinutes * 60))
    }
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && fireDate > Date()
    }

    var body: some View {
        NavigationStack {
            Form {
                TaskNameField(title: $title, titleField: $titleFocused)

                Section("何分後に着手？") {
                    HStack {
                        Picker("時間", selection: $offsetHours) {
                            ForEach(0..<24, id: \.self) { Text("\($0) 時間").tag($0) }
                        }.pickerStyle(.wheel).frame(maxWidth: .infinity)
                        Picker("分", selection: $offsetMinutes) {
                            ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0) 分").tag($0) }
                        }.pickerStyle(.wheel).frame(maxWidth: .infinity)
                    }
                    .frame(height: 120)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            preset("15分後", 0, 15); preset("30分後", 0, 30)
                            preset("1時間後", 1, 0); preset("2時間後", 2, 0)
                        }
                    }
                    LabeledContent("着手予定") {
                        Text(Format.dateTime.string(from: fireDate)).foregroundStyle(.secondary)
                    }
                }

                DurationMemoFields(detail: $detail, plannedMinutes: $plannedMinutes)
            }
            .navigationTitle("タイマーで追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { titleFocused = true }
        }
        .presentationDetents([.large])
    }

    private func preset(_ label: String, _ h: Int, _ m: Int) -> some View {
        Button(label) { offsetHours = h; offsetMinutes = m }
            .buttonStyle(.bordered).font(.footnote)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
            Button("登録") {
                createTask(context: context, title: title, detail: detail,
                           fireDate: fireDate, mode: .offset,
                           offsetMinutes: offsetHours * 60 + offsetMinutes,
                           plannedMinutes: plannedMinutes,
                           notifyEnabled: defaultNotify, hapticEnabled: defaultHaptic)
                dismiss()
            }
            .disabled(!canSave)
            .fontWeight(.semibold)
        }
    }
}

// MARK: - スケジュールで追加（日時指定）

struct ScheduleAddSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("defaultNotifyEnabled") private var defaultNotify = true
    @AppStorage("defaultHapticEnabled") private var defaultHaptic = true

    @State private var title = ""
    @State private var detail = ""
    @State private var scheduledDate = Date().addingTimeInterval(3600)
    @State private var plannedMinutes = 25
    @State private var showCalendar = false     // 月カレンダーは既定で隠す（認知負荷軽減）
    @FocusState private var titleFocused: Bool

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && scheduledDate > Date()
    }

    /// 既定で見せる直近7日のクイック選択（今日/明日/曜日+日）。1週間の範囲だけを提示する。
    private var dayChips: [(label: String, date: Date)] {
        let cal = Calendar.current
        let now = Date()
        let wd = ["日", "月", "火", "水", "木", "金", "土"]
        return (0..<7).compactMap { offset in
            guard let d = cal.date(byAdding: .day, value: offset, to: now) else { return nil }
            let label: String
            if offset == 0 { label = "今日" }
            else if offset == 1 { label = "明日" }
            else { label = "\(wd[cal.component(.weekday, from: d) - 1]) \(cal.component(.day, from: d))" }
            return (label, d)
        }
    }

    /// チップ選択: 時刻は維持したまま日付だけ差し替える。
    private func selectDay(_ d: Date) {
        let cal = Calendar.current
        let t = cal.dateComponents([.hour, .minute], from: scheduledDate)
        if let merged = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: d) {
            scheduledDate = merged
        }
    }
    private func isDaySelected(_ d: Date) -> Bool {
        Calendar.current.isDate(scheduledDate, inSameDayAs: d)
    }

    var body: some View {
        NavigationStack {
            Form {
                TaskNameField(title: $title, titleField: $titleFocused)

                Section("いつ着手する？") {
                    // 既定は直近1週間のチップ選択のみ（大きな月カレンダーは出さない）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.s2) {
                            ForEach(dayChips, id: \.label) { c in
                                DSChip(label: c.label, selected: isDaySelected(c.date)) {
                                    withAnimation { selectDay(c.date) }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    DatePicker("時刻", selection: $scheduledDate, displayedComponents: .hourAndMinute)
                        .environment(\.locale, Locale(identifier: "ja_JP"))

                    // オプショナル: 明示操作した時だけ月カレンダーを展開
                    Button {
                        withAnimation { showCalendar.toggle() }
                    } label: {
                        Label(showCalendar ? "カレンダーを閉じる" : "他の日をカレンダーで選ぶ",
                              systemImage: showCalendar ? "chevron.up" : "calendar")
                            .font(.subheadline)
                    }
                    if showCalendar {
                        DatePicker("日付", selection: $scheduledDate, in: Date()..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .environment(\.locale, Locale(identifier: "ja_JP"))
                    }

                    LabeledContent("着手予定") {
                        Text(Format.dateTime.string(from: scheduledDate)).foregroundStyle(.secondary)
                    }
                }

                DurationMemoFields(detail: $detail, plannedMinutes: $plannedMinutes)
            }
            .navigationTitle("スケジュールで追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { titleFocused = true }
        }
        .presentationDetents([.large])
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
            Button("登録") {
                createTask(context: context, title: title, detail: detail,
                           fireDate: scheduledDate, mode: .absolute, offsetMinutes: 0,
                           plannedMinutes: plannedMinutes,
                           notifyEnabled: defaultNotify, hapticEnabled: defaultHaptic)
                dismiss()
            }
            .disabled(!canSave)
            .fontWeight(.semibold)
        }
    }
}
