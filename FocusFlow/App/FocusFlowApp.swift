import SwiftUI
import SwiftData

@main
struct FocusFlowApp: App {
    @StateObject private var router = AppRouter.shared
    @StateObject private var notifications = NotificationManager.shared
    @StateObject private var focusTimer = FocusTimer()

    let container: ModelContainer

    init() {
        do {
            container = try ModelContainer(for: TaskItem.self, FocusSession.self)
        } catch {
            fatalError("ModelContainer の初期化に失敗: \(error)")
        }
        NotificationManager.shared.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(router)
                .environmentObject(notifications)
                .environmentObject(focusTimer)
                .tint(.accentColor)
        }
        .modelContainer(container)
    }
}
