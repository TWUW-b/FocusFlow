import SwiftUI
import SwiftData

/// .sheet(item:) 用の Identifiable ラッパ（@Model の Identifiable 曖昧さを避ける）。
struct IdentifiedUUID: Identifiable, Equatable { let id: UUID }

struct RootView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var notifications: NotificationManager
    @EnvironmentObject private var focusTimer: FocusTimer
    @Environment(\.scenePhase) private var scenePhase

    @State private var decision: IdentifiedUUID?
    @State private var pendingStartTaskID: UUID?
    @State private var showFocus = false
    @State private var resumeSession: FocusSession?
    @State private var showResumePrompt = false

    var body: some View {
        TabView(selection: $router.selectedTab) {
            TodayView(onStart: startFocus,
                      onOpenDecision: presentDecision,
                      onOpenActive: { showFocus = true })
                .tabItem { Label("今日", systemImage: "calendar") }
                .tag(RootTab.today)

            RecordsView()
                .tabItem { Label("記録", systemImage: "list.bullet.rectangle.portrait") }
                .tag(RootTab.records)

            AnalyticsView()
                .tabItem { Label("分析", systemImage: "chart.bar.xaxis") }
                .tag(RootTab.analytics)
        }
        .sheet(item: $decision, onDismiss: {
            // 分岐シートが閉じ切ってから全画面タイマーを提示（二重presentのレースを回避）。
            if let id = pendingStartTaskID, let t = task(for: id) {
                pendingStartTaskID = nil
                startFocus(t)
            }
        }) { ctx in
            if let task = task(for: ctx.id) {
                DecisionSheet(task: task, onStart: { t in
                    pendingStartTaskID = t.id
                    decision = nil
                })
                .presentationDetents([.medium, .large])
            }
        }
        .sheet(item: $router.addSheet) { mode in
            switch mode {
            case .offset:   TimerAddSheet()
            case .absolute: ScheduleAddSheet()
            }
        }
        .fullScreenCover(isPresented: $showFocus) {
            FocusRunView(onDismiss: { showFocus = false })
        }
        .alert("未完了の作業があります", isPresented: $showResumePrompt, presenting: resumeSession) { session in
            Button("再開する") {
                focusTimer.restoreIfNeeded(from: session, hapticEnabled: true)
                // アラート解消と全画面提示が同一ランループで競合しないよう次サイクルへ遅延。
                DispatchQueue.main.async { showFocus = true }
            }
            Button("破棄する", role: .destructive) { discard(session) }
        } message: { session in
            Text("「\(session.taskTitle)」を再開しますか？ 経過 \(session.accumulatedSeconds / 60) 分。")
        }
        .task {
            focusTimer.attach(context: context)
            await ensureAuthorization()
            checkForInProgressSession()
        }
        .onChange(of: router.pendingAction) { _, action in
            guard let action else { return }
            handle(action)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                focusTimer.refreshFromClock()
                notifications.refreshAuthorizationStatus()
            }
        }
    }

    // MARK: - 通知分岐の処理

    private func handle(_ action: AppRouter.PendingAction) {
        router.pendingAction = nil
        // 作業中に別タスクの通知を処理すると現行セッションを破棄し多重presentになる。
        // まず進行中の作業画面へ戻し、新しいアクションは処理しない。
        if focusTimer.activeSession != nil {
            showFocus = true
            return
        }
        guard let task = task(for: action.taskID) else { return }
        router.selectedTab = .today
        switch action.type {
        case .start:
            startFocus(task)
        case .snooze:
            // ロック画面の「延期」クイックアクション: 既定10分スヌーズ。
            quickSnooze(task, minutes: 10)
        case .dismiss:
            // 「見送り / 削除」クイックアクション: 見送り（記録に残す）。
            quickSkip(task)
        case .open:
            // 通知本体タップ: 全選択肢の分岐シートを開く。
            presentDecision(task)
        }
    }

    private func quickSnooze(_ task: TaskItem, minutes: Int) {
        let date = Date().addingTimeInterval(TimeInterval(minutes * 60))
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
    }

    private func quickSkip(_ task: TaskItem) {
        task.status = .skipped
        NotificationManager.shared.cancel(taskID: task.id)
        try? context.save()
    }

    private func presentDecision(_ task: TaskItem) {
        task.status = .notified
        decision = IdentifiedUUID(id: task.id)
    }

    // MARK: - 集中開始

    private func startFocus(_ task: TaskItem) {
        // 通知発火→着手の反応時間
        let latency: Int? = task.scheduledAt <= Date()
            ? Int(Date().timeIntervalSince(task.scheduledAt)) : nil

        let session = FocusSession(
            taskID: task.id,
            taskTitle: task.title,
            plannedSeconds: task.plannedSeconds,
            responseLatencySeconds: latency
        )
        session.task = task
        context.insert(session)
        task.status = .inProgress
        NotificationManager.shared.cancel(taskID: task.id)
        try? context.save()

        focusTimer.start(session: session, hapticEnabled: task.hapticEnabled)
        showFocus = true
    }

    // MARK: - ヘルパ

    private func task(for id: UUID) -> TaskItem? {
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private func ensureAuthorization() async {
        if notifications.authorizationStatus == .notDetermined {
            _ = await notifications.requestAuthorization()
        }
    }

    private func checkForInProgressSession() {
        var descriptor = FetchDescriptor<FocusSession>(
            predicate: #Predicate { $0.endedAt == nil }
        )
        descriptor.fetchLimit = 1
        if let session = try? context.fetch(descriptor).first,
           focusTimer.activeSession == nil {
            resumeSession = session
            showResumePrompt = true
        }
    }

    private func discard(_ session: FocusSession) {
        session.endedAt = Date()
        session.outcome = .abandoned
        session.completedOnTime = false
        session.task?.status = .skipped
        // 起動前にスケジュール済みの予定到達通知を取り消す（破棄した作業で鳴らさない）。
        NotificationManager.shared.cancelPlannedEnd(sessionID: session.id)
        try? context.save()
        resumeSession = nil
    }
}
