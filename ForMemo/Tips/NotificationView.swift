import SwiftUI
import UserNotifications
import SwiftData
import AlarmKit

struct PendingNotificationInfo: Identifiable {
    
    let id: String
    let title: String
    let body: String
    let triggerDate: Date?
    let identifier: String
    let categoryIdentifier: String
    let taskID: UUID?
    let deadlineDate: Date?
    let alarmEnabled: Bool
    
    var notificationType: String {
        let lower = identifier.lowercased()
        
        if lower.contains("snooze") {
            return String(localized: "Snooze")
        }
        
        if lower.contains("alarm") {
            return String(localized: "Alarm")
        }

        if lower.contains("deadline") {
            return String(localized: "Deadline")
        }
        
        if lower.contains("reminder") {
            return String(localized: "Reminder")
        }
        
        if lower.contains("document") {
            return String(localized: "Document")
        }
        
        if lower.contains("global") {
            return String(localized: "Global")
        }
        
        return String(localized: "Notification")
    }
    
    var notificationEmoji: String {
        let lower = identifier.lowercased()
        
        if lower.contains("snooze") {
            return "⏲️"
        }
        
        if lower.contains("alarm") {
            return "⏰"
        }

        if lower.contains("deadline") {
            return "⏰"
        }
        
        if lower.contains("reminder") {
            return "🔔"
        }
        
        if lower.contains("document") {
            return "📄"
        }
        
        if lower.contains("global") {
            return "⏱️"
        }
        
        return "🔔"
    }
}

// MARK: - Notification View

struct NotificationView: View {
    
    @State private var pending: [PendingNotificationInfo] = []
    @State private var searchText = ""
    @State private var isInfoPresented = false
    @State private var isLoading = true
    @State private var hasLoadedNotifications = false
    @State private var taskChangeReload: Task<Void, Never>?
    @Query private var documents: [DocumentItem]
    @Query private var tasks: [TodoTask]
    
    var body: some View {
        ZStack {
            AppGlassBackground()
            
            Group {
                if isLoading {
                    ProgressView()
                        .controlSize(.large)
                } else if pending.isEmpty {
                    ContentUnavailableView {
                        Label(
                            String(localized: "No Scheduled Notifications"),
                            systemImage: "bell.slash"
                        )
                    } description: {
                        Text(
                            String(
                                localized: "There are currently no pending notifications."
                            )
                        )
                    }
                } else {
                    VStack(spacing: 0) {
                        
                        ZStack {
                            HStack {
                                Label(
                                    "\(pending.count)",
                                    systemImage: "bell.badge"
                                )
                                .font(.headline)
                                .foregroundStyle(.blue)

                                Spacer()

                                Button {
                                    Task {
                                        await loadPendingNotifications()
                                    }
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .accessibilityLabel(
                                    String(localized: "Refresh Notifications")
                                )
                            }
                            .padding(.horizontal, 24)

                            Button {
                                isInfoPresented = true
                            } label: {
                                Label(
                                    String(localized: "Info"),
                                    systemImage: "info.circle"
                                )
                                .font(.subheadline)
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $isInfoPresented) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(String(localized: "Upcoming Notifications"))
                                            .font(.headline)

                                        Text(
                                            String(
                                                localized: "These are the next notifications currently scheduled on your device. The time shown below each item indicates when the next alert will appear. Additional reminders, deadlines, and document expiration alerts will be scheduled automatically as needed."
                                            )
                                        )
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                                }
                                .frame(width: 320, height: 240)
                                .scrollIndicators(.hidden)
                                .presentationCompactAdaptation(.popover)
                            }
                        }
                        .padding(.vertical, 12)
                        .background(.ultraThinMaterial)

                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)

                            TextField(
                                String(localized: "Search"),
                                text: $searchText
                            )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(
                                    String(localized: "Clear Search")
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            .thinMaterial,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)

                        List {
                            Section {
                                if filteredPending.isEmpty {
                                    ContentUnavailableView {
                                        Label(
                                            String(localized: "No Results"),
                                            systemImage: "magnifyingglass"
                                        )
                                    } description: {
                                        Text(
                                            String(
                                                localized: "No notifications match your search."
                                            )
                                        )
                                    }
                                    .listRowBackground(Color.clear)
                                } else {
                                    ForEach(filteredPending) { item in
                                        NotificationRow(
                                            item: item,
                                            documents: documents
                                        )
                                    }
                                }
                            }
                        }
                        .contentMargins(
                            .bottom,
                            70,
                            for: .scrollContent
                        )
                        .scrollContentBackground(.hidden)
                        .scrollEdgeEffectHidden(
                            true,
                            for: .top
                        )
                        .background(Color.clear)
                    }
                }
            }
        }
        .navigationTitle(
            String(localized: "Notifications")
        )
        .navigationBarTitleDisplayMode(.inline)
        .task {
            print("🟢 NotificationView: .task")
            
            guard !hasLoadedNotifications else {
                print("🟢 NotificationView: already loaded — skip")
                return
            }
            
            hasLoadedNotifications = true
            await loadPendingNotifications()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.didBecomeActiveNotification
            )
        ) { _ in
            print("🟠 NotificationView: didBecomeActive")
            Task {
                await loadPendingNotifications()
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: .taskDidChange
            )
        ) { _ in
            taskChangeReload?.cancel()
            taskChangeReload = Task { @MainActor in
                // Coalesce bursts of task-change events into one screen reload.
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                await loadPendingNotifications()
            }
        }
    }
    
    private var filteredPending: [PendingNotificationInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return pending }

        return pending.filter { item in
            item.title.localizedStandardContains(query)
                || item.body.localizedStandardContains(query)
                || item.notificationType.localizedStandardContains(query)
                || item.identifier.localizedStandardContains(query)
                || item.categoryIdentifier.localizedStandardContains(query)
        }
    }

    // MARK: - Date Formatting
    
    private func triggerText(for date: Date?) -> String {
        guard let date else {
            return String(localized: "Unknown date")
        }
        
        let absolute = date.formatted(
            date: .complete,
            time: .shortened
        )
        
        let totalMinutes = max(
            Int(date.timeIntervalSinceNow / 60),
            0
        )
        
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        
        let relative: String
        
        if totalMinutes < 60 {
            relative = "\(minutes) min"
        } else if minutes == 0 {
            relative = "\(hours) h"
        } else {
            relative = "\(hours) h \(minutes) min"
        }
        
        return "\(absolute) • \(relative)"
    }
    
    private func notificationDateText(
        for date: Date?
    ) -> String {
        guard let date else {
            return String(localized: "Unknown date")
        }
        
        let calendar = Calendar.current
        
        if calendar.isDateInToday(date) {
            return date.formatted(
                date: .omitted,
                time: .shortened
            )
        }
        
        return date.formatted(
            .dateTime
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        )
    }
    
    private func deadlineDateText(
        for date: Date?
    ) -> String {
        guard let date else {
            return String(localized: "Unknown date")
        }
        
        let calendar = Calendar.current
        
        if calendar.isDateInToday(date) {
            let time = date.formatted(
                date: .omitted,
                time: .shortened
            )
            
            return String(
                localized: "Today • \(time)"
            )
        }
        
        return date.formatted(
            .dateTime
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        )
    }
    
    private func notificationDateTextWithToday(
        for date: Date?
    ) -> String {
        guard let date else {
            return String(localized: "Unknown date")
        }
        
        let calendar = Calendar.current
        
        if calendar.isDateInToday(date) {
            let time = date.formatted(
                date: .omitted,
                time: .shortened
            )
            
            return String(
                localized: "Today • \(time)"
            )
        }
        
        return date.formatted(
            .dateTime
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        )
    }
    
    // MARK: - Load Pending Notifications
    
    @MainActor
    private func loadPendingNotifications() async {
        print("🔵 NotificationView: loadPendingNotifications START")
        
        // Keep the existing list visible during background refreshes.
        // Show the loading indicator only for the initial empty state.
        if pending.isEmpty {
            isLoading = true
        }
        
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        
        print("🔵 NotificationView: pending requests = \(requests.count)")
        
        let mapped = requests.compactMap {
            request -> PendingNotificationInfo? in
            
            // AlarmKit has its own system alert. This UN request is only a
            // silent badge update and must not appear as a separate notification.
            if request.identifier.lowercased().contains(".alarmbadge") {
                return nil
            }
            
            let triggerDate: Date?
            
            if let calendarTrigger =
                request.trigger as? UNCalendarNotificationTrigger {
                
                triggerDate =
                    calendarTrigger.nextTriggerDate()
                
            } else if let timeTrigger =
                        request.trigger as? UNTimeIntervalNotificationTrigger {
                
                triggerDate =
                    Date().addingTimeInterval(
                        timeTrigger.timeInterval
                    )
                
            } else {
                triggerDate = nil
            }
            
            let taskID: UUID?
            
            if request.identifier
                .lowercased()
                .hasPrefix("document.") {
                
                taskID = nil
                
            } else {
                let identifierParts =
                    request.identifier.split(separator: ".")
                
                if let uuidCandidate =
                    identifierParts.first(where: {
                        UUID(uuidString: String($0)) != nil
                    }) {
                    taskID =
                        UUID(
                            uuidString: String(uuidCandidate)
                        )
                } else {
                    taskID = nil
                }
            }
            
            let matchingDocument = documents.first {
                request.identifier ==
                "document.\($0.id.uuidString)"
            }
            
            if request.identifier
                .lowercased()
                .contains("document"),
               matchingDocument == nil {
                return nil
            }
            
            let matchingTask = taskID.flatMap { id in
                tasks.first { $0.id == id }
            }

            return PendingNotificationInfo(
                id: request.identifier,
                title: request.content.title,
                body: request.content.body,
                triggerDate: triggerDate,
                identifier: request.identifier,
                categoryIdentifier:
                    request.content.categoryIdentifier,
                taskID: taskID,
                deadlineDate:
                    matchingDocument?.expiryDate ?? matchingTask?.deadLine,
                alarmEnabled: matchingTask?.alarmEnabled ?? false
            )
        }
        .sorted {
            ($0.triggerDate ?? .distantFuture) <
            ($1.triggerDate ?? .distantFuture)
        }
        
        var merged = mapped

        // AlarmKit alarms are not part of UNUserNotificationCenter's pending
        // requests, so add the scheduled alarms explicitly to this screen.
        let alarmManager = AlarmManager.shared
        let scheduledAlarms = (try? alarmManager.alarms) ?? []
            .filter { alarm in
                if case .scheduled = alarm.state {
                    return true
                }
                return false
            }

        for alarm in scheduledAlarms {
            guard let task = tasks.first(where: { $0.id == alarm.id }),
                  task.alarmEnabled,
                  let deadline = task.deadLine,
                  deadline > .now else {
                continue
            }

            merged.append(
                PendingNotificationInfo(
                    id: "alarm.\(alarm.id.uuidString)",
                    title: task.title,
                    body: task.title,
                    triggerDate: deadline,
                    identifier: "alarm.\(alarm.id.uuidString)",
                    categoryIdentifier: "ALARM",
                    taskID: task.id,
                    deadlineDate: deadline,
                    alarmEnabled: true
                )
            )
        }

        pending = merged.sorted {
            ($0.triggerDate ?? .distantFuture) < ($1.triggerDate ?? .distantFuture)
        }
        isLoading = false
        print("🔵 NotificationView: loadPendingNotifications END — pending = \(pending.count)")
    }
}

// MARK: - Notification Row

private struct NotificationRow: View {
    
    let item: PendingNotificationInfo
    let documents: [DocumentItem]
    
    private var destination: some View {
        Group {
            if let taskID = item.taskID {
                NotificationTaskDestination(
                    taskID: taskID
                )
            } else if
                item.identifier
                    .lowercased()
                    .contains("document"),
                let document = documents.first(where: {
                    item.identifier ==
                    "document.\($0.id.uuidString)"
                }) {
                
                DocumentDetailView(
                    document: document
                )
                
            } else {
                ContentUnavailableView(
                    String(localized: "Notification Not Found"),
                    systemImage: "bell"
                )
            }
        }
    }
    
    var body: some View {
        NavigationLink {
            destination
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                
                VStack(
                    alignment: .leading,
                    spacing: 6
                ) {
                    
                    HStack(alignment: .center) {
                        Text(item.body)
                            .font(
                                .headline
                                    .weight(.semibold)
                            )
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        
                        Spacer(minLength: 12)
                        
                        Text(item.notificationEmoji)
                            .font(.title3)

                        if item.alarmEnabled
                            && item.identifier.lowercased().contains("alarm") {
                            Text("⏰")
                                .font(.title3)
                                .accessibilityLabel(String(localized: "Alarm enabled"))
                        }
                    }
                    
                    HStack(spacing: 4) {
                        Text(
                            item.identifier
                                .lowercased()
                                .contains("document")
                            ? String(
                                localized: "Document Expiry:"
                            )
                            : String(
                                localized: "Deadline:"
                            )
                        )
                        .foregroundStyle(.secondary)
                        
                        Text(
                            deadlineDateText(
                                for: item.deadlineDate
                            )
                        )
                        .foregroundStyle(.primary)
                        
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline)
                    
                    HStack(spacing: 4) {
                        Text(
                            String(
                                localized: "Next notification:"
                            )
                        )
                        .foregroundStyle(.secondary)
                        
                        Text(item.notificationType)
                            .foregroundStyle(.blue)
                        
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline)
                    .padding(.top, 4)
                    
                    Text(
                        notificationDateTextWithToday(
                            for: item.triggerDate
                        )
                    )
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                }
            }
        }
        .padding(.vertical, 8)
        .listRowSeparatorTint(
            .blue.opacity(0.25)
        )
        .buttonStyle(.plain)
    }
    
    private func deadlineDateText(
        for date: Date?
    ) -> String {
        guard let date else {
            return String(localized: "Unknown date")
        }
        
        let calendar = Calendar.current
        
        if calendar.isDateInToday(date) {
            let weekday = date.formatted(
                .dateTime.weekday(.abbreviated)
            )
            let time = date.formatted(
                date: .omitted,
                time: .shortened
            )

            return String(
                localized: "Today • \(weekday) \(time)"
            )
        }
        
        return date.formatted(
            .dateTime
                .weekday(.abbreviated)
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        )
    }
    
    private func notificationDateTextWithToday(
        for date: Date?
    ) -> String {
        guard let date else {
            return String(localized: "Unknown date")
        }
        
        let calendar = Calendar.current
        
        if calendar.isDateInToday(date) {
            let weekday = date.formatted(
                .dateTime.weekday(.abbreviated)
            )
            let time = date.formatted(
                date: .omitted,
                time: .shortened
            )

            return String(
                localized: "Today • \(weekday) \(time)"
            )
        }
        
        return date.formatted(
            .dateTime
                .weekday(.abbreviated)
                .day()
                .month(.abbreviated)
                .year()
                .hour()
                .minute()
        )
    }
}

// MARK: - Task Destination

private struct NotificationTaskDestination: View {
    
    let taskID: UUID
    
    @Query private var tasks: [TodoTask]
    
    init(taskID: UUID) {
        self.taskID = taskID
        
        _tasks = Query(
            filter: #Predicate<TodoTask> { task in
                task.id == taskID
            }
        )
    }
    
    var body: some View {
        if let task = tasks.first {
            TaskDetailView(task: task)
        } else {
            ContentUnavailableView(
                String(localized: "Task Not Found"),
                systemImage: "checklist"
            )
        }
    }
}
