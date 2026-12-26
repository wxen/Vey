import SwiftUI
import UserNotifications

struct TaskPage: View {
    @Environment(Session.self) var app
    @State private var text = ""
    @State private var date = Date().addingTimeInterval(1800)
    @State private var daily = false
    var body: some View {
        Form {
            Section {
                TextField(L("Reminder"), text: $text, axis: .vertical).lineLimit(2...5)
                DatePicker(L("Time"), selection: $date, in: Date()...)
                Toggle(L("Every day"), isOn: $daily)
                Button(L("Add reminder")) {
                    Task {
                        do {
                            let task = SavedTask(text: text, date: date, repeatDaily: daily)
                            try await schedule(task)
                            try await app.store.save(task)
                            app.tasks = try await app.store.tasks()
                            text = ""
                        } catch { app.fail(error) }
                    }
                }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || date <= Date())
            } footer: {
                Text(L("Reminders run on this device. Prompts are never sent to a model in the background."))
            }
            ForEach(app.tasks) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.text)
                        Text(item.date.formatted() + (item.repeatDaily ? " · " + L("Every day") : ""))
                            .foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer()
                    Button(L("Draft")) {
                        app.insertReminder(item.text)
                    }.disabled(app.running || app.preparing || app.reviewingLibrary != nil || app.navigationPending)
                    Button(role: .destructive) {
                        Task {
                            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [
                                item.id
                            ])
                            do {
                                try await app.store.remove("task", id: item.id);
                                app.tasks = try await app.store.tasks()
                            } catch { app.fail(error) }
                        }
                    } label: {
                        Image(systemName: "trash")
                    }.accessibilityLabel(L("Delete"))
                }
            }
        }.formStyle(.grouped)
    }
    func schedule(_ item: SavedTask) async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { throw VeyFault.permission }
        let content = UNMutableNotificationContent()
        content.title = "Vey"; content.body = item.text.prefixString(240)
        let fields: Set<Calendar.Component> =
            item.repeatDaily ? [.hour, .minute] : [.year, .month, .day, .hour, .minute]
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: Calendar.current.dateComponents(fields, from: item.date), repeats: item.repeatDaily)
        try await center.add(UNNotificationRequest(identifier: item.id, content: content, trigger: trigger))
    }
}
