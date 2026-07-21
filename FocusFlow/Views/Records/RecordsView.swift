import SwiftUI
import SwiftData

struct RecordsView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \FocusSession.startedAt, order: .reverse)
    private var allSessions: [FocusSession]

    private var sessions: [FocusSession] {
        allSessions.filter { $0.endedAt != nil }
    }

    var body: some View {
        NavigationStack {
            Group {
                if sessions.isEmpty {
                    ContentUnavailableView {
                        Label("記録はまだありません", systemImage: "list.bullet.rectangle.portrait")
                    } description: {
                        Text("タスクを「やる」で開始し完了すると、ここに実績が記録されます。")
                    }
                } else {
                    List {
                        summarySection
                        ForEach(groupedByDay, id: \.key) { group in
                            Section(group.key) {
                                ForEach(group.value) { session in
                                    NavigationLink {
                                        SessionDetailView(session: session)
                                    } label: {
                                        SessionRow(session: session)
                                    }
                                }
                                .onDelete { offsets in deleteSessions(group.value, at: offsets) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("記録")
        }
    }

    private var summarySection: some View {
        let completed = sessions.filter { $0.outcome == .completed }
        let onTime = completed.filter { $0.completedOnTime }.count
        let rate = completed.isEmpty ? 0 : Double(onTime) / Double(completed.count)
        return Section {
            HStack {
                miniStat("記録数", "\(sessions.count)")
                Divider()
                miniStat("時間内完了", Format.percent(rate))
                Divider()
                miniStat("累積", Format.focusDuration(seconds: sessions.reduce(0) { $0 + $1.accumulatedSeconds }))
            }
        }
    }

    private func miniStat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var groupedByDay: [(key: String, value: [FocusSession])] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: sessions) { session -> Date in
            cal.startOfDay(for: session.startedAt)
        }
        return groups
            .sorted { $0.key > $1.key }
            .map { (Format.dayShort.string(from: $0.key), $0.value) }
    }

    private func deleteSessions(_ list: [FocusSession], at offsets: IndexSet) {
        for i in offsets { context.delete(list[i]) }
        try? context.save()
    }
}

struct SessionRow: View {
    let session: FocusSession

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
            VStack(alignment: .leading, spacing: 3) {
                Text(session.taskTitle).font(.headline)
                HStack(spacing: 8) {
                    Text(Format.time.string(from: session.startedAt))
                    Text("実 \(Format.clock(session.accumulatedSeconds))")
                    Text("予 \(Format.clock(session.plannedSeconds))")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                badge
                if session.rating > 0 {
                    HStack(spacing: 1) {
                        ForEach(0..<session.rating, id: \.self) { _ in
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                        }
                    }
                }
                if session.wasEditedLater {
                    LaterEditBadge()
                }
            }
        }
    }

    private var statusIcon: some View {
        Group {
            if session.outcome == .abandoned {
                Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
            } else if session.completedOnTime {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.onTimeGreen)
            } else {
                Image(systemName: "clock.badge.exclamationmark").foregroundStyle(Color.overRed)
            }
        }
        .font(.title3)
    }

    private var badge: some View {
        Group {
            if session.outcome == .abandoned {
                Text("中断").foregroundStyle(.secondary)
            } else if session.completedOnTime {
                Text("時間内").foregroundStyle(Color.onTimeGreen)
            } else {
                Text("+\(Format.clock(session.overrunSeconds))").foregroundStyle(Color.overRed)
            }
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Capsule().fill(Color(.tertiarySystemFill)))
    }
}
