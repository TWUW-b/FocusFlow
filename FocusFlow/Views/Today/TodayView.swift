import SwiftUI
import SwiftData

struct TodayView: View {
    let onStart: (TaskItem) -> Void
    let onOpenDecision: (TaskItem) -> Void
    let onOpenActive: () -> Void

    @Environment(\.modelContext) private var context
    @EnvironmentObject private var focusTimer: FocusTimer
    @EnvironmentObject private var router: AppRouter

    @Query(sort: \TaskItem.scheduledAt, order: .forward)
    private var tasks: [TaskItem]
    @Query(sort: \FocusSession.startedAt, order: .reverse)
    private var allSessions: [FocusSession]

    @State private var showSettings = false
    @State private var info: MetricInfo?

    private var stats: FocusStats {
        AnalyticsEngine.compute(sessions: allSessions.filter { $0.endedAt != nil }, tasks: tasks, days: 30)
    }
    private var todayScore: Int { stats.scoreTrend.last?.score ?? 0 }

    private var pending: [TaskItem] {
        tasks.filter { $0.isPending && !$0.isArchived }
    }
    private var completedToday: [TaskItem] {
        let cal = Calendar.current
        return tasks.filter {
            $0.status == .done &&
            ($0.lastCompletedSession?.endedAt).map { cal.isDateInToday($0) } ?? false
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                todayHeader
                content
            }
            .navigationTitle("今日")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(item: $info) { MetricInfoSheet(info: $0, stats: stats, todayScore: todayScore) }
        }
    }

    // MARK: - ヘッダ（今日のスコア＋追加導線）

    private var todayHeader: some View {
        VStack(spacing: 12) {
            todayScoreCard
            quickAddBar
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    private var todayScoreCard: some View {
        HStack(spacing: 14) {
            ScoreRing(score: todayScore, size: 58)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("今日のスコア").font(.subheadline.weight(.semibold))
                    InfoButton { info = .todayScore }
                }
                Text("今日の完了 \(completedToday.count)件").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(DS.s3)
        .dsCardBackground()
    }

    private var quickAddBar: some View {
        HStack(spacing: 10) {
            quickAddButton(.offset)
            quickAddButton(.absolute)
        }
    }

    private func quickAddButton(_ mode: ScheduleMode) -> some View {
        let tint: Color = mode == .offset ? .focusBlue : .onTimeGreen
        return Button {
            router.addSheet = mode
        } label: {
            VStack(spacing: 4) {
                Image(systemName: mode.systemImage).font(.title3)
                Text("\(mode.title)で追加").font(.subheadline.weight(.semibold))
                Text(mode.purpose).font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.s3).padding(.horizontal, DS.s2)
            .background(RoundedRectangle(cornerRadius: DS.rControl, style: .continuous).fill(tint.opacity(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint)
    }

    @ViewBuilder private var content: some View {
        Group {
            if pending.isEmpty && completedToday.isEmpty && focusTimer.activeSession == nil {
                emptyState
            } else {
                List {
                        if focusTimer.activeSession != nil {
                            activeBanner
                        }
                        if !overdue.isEmpty {
                            Section("時間になりました") {
                                ForEach(overdue) { taskRow($0, overdue: true) }
                            }
                        }
                        if !upcoming.isEmpty {
                            Section("これから") {
                                ForEach(upcoming) { taskRow($0, overdue: false) }
                            }
                        }
                        if !completedToday.isEmpty {
                            Section("今日の完了") {
                                ForEach(completedToday) { doneRow($0) }
                            }
                        }
                    }
                }
            }
    }

    private var now: Date { Date() }
    private var overdue: [TaskItem] { pending.filter { $0.scheduledAt <= now } }
    private var upcoming: [TaskItem] { pending.filter { $0.scheduledAt > now } }

    // MARK: - 行

    private func taskRow(_ task: TaskItem, overdue: Bool) -> some View {
        Button {
            onOpenDecision(task)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: task.status.symbolName)
                    .foregroundStyle(overdue ? Color.orange : Color.focusBlue)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title).font(.headline).foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        Label(Format.time.string(from: task.scheduledAt), systemImage: "clock")
                        Label(Format.minutesLabel(task.plannedMinutes), systemImage: "timer")
                        if task.deferCount > 0 {
                            Label("\(task.deferCount)回延期", systemImage: "arrow.uturn.forward")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 8)
                Text(overdue ? "判断" : Format.relativeUntil(task.scheduledAt, now: now))
                    .font(.caption2)
                    .foregroundStyle(overdue ? Color.orange : Color(.tertiaryLabel))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { onStart(task) } label: { Label("開始", systemImage: "play.fill") }
                .tint(.onTimeGreen)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { delete(task) } label: { Label("削除", systemImage: "trash") }
        }
    }

    private func doneRow(_ task: TaskItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.onTimeGreen)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).strikethrough().foregroundStyle(.secondary)
                if let s = task.lastCompletedSession {
                    Text("\(Format.clock(s.accumulatedSeconds)) / 予定 \(Format.clock(s.plannedSeconds))" +
                         (s.completedOnTime ? " ・時間内" : " ・超過"))
                        .font(.caption)
                        .foregroundStyle(s.completedOnTime ? Color.onTimeGreen : Color.overRed)
                }
            }
        }
    }

    private var activeBanner: some View {
        Button {
            onOpenActive()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill").font(.title).foregroundStyle(Color.focusBlue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("作業中: \(focusTimer.activeSession?.taskTitle ?? "")").font(.headline)
                    Text("実作業 \(Format.clock(focusTimer.elapsedSeconds))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.focusBlue.opacity(0.1))
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("今日のタスクはまだありません", systemImage: "calendar.badge.plus")
        } description: {
            Text("「追加」タブからタスクを登録すると、指定した時刻に通知でお知らせします。")
        }
    }

    private func delete(_ task: TaskItem) {
        NotificationManager.shared.cancel(taskID: task.id)
        context.delete(task)
        try? context.save()
    }
}
