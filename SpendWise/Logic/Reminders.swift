import Foundation
import SwiftData
import UserNotifications

enum SettingsKey {
    static let appearance = "appearance"
    static let reminderMinutes = "reminderMinutes"
    static let showAmounts = "showAmountsInReminders"
    static let appLock = "appLockEnabled"
    static let defaultReminderMinutes = 9 * 60
}

struct PlannedReminder: Equatable {
    let id: String
    let fireDate: Date
    let title: String
    let body: String
}

enum Reminders {
    /// iOS keeps at most 64 pending notifications per app and silently drops the rest.
    static let limit = 60

    static func plan(bills: [Bill], now: Date, minutes: Int, showAmounts: Bool) -> [PlannedReminder] {
        let horizon = now.adding(.year, 1)
        var planned: [PlannedReminder] = []
        for item in bills.unpaidOccurrences(through: horizon) {
            guard let lead = item.bill.remindDaysBefore else { continue }
            for daysBefore in Set([lead, 0]) {
                let day = item.dueDate.adding(.day, -daysBefore)
                guard let fire = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                      fire > now else { continue }
                let when = switch daysBefore {
                case 0: "today"
                case 1: "tomorrow"
                default: "in \(daysBefore) days"
                }
                let amount = showAmounts ? "\(item.bill.isEstimate ? "About " : "")\(item.bill.amount.money) is due" : "Due"
                planned.append(PlannedReminder(
                    id: "\(item.id)-\(daysBefore)", fireDate: fire,
                    title: "\(item.bill.name) is due \(when)",
                    body: "\(amount) \(item.dueDate.formatted(.dateTime.weekday(.wide).month().day()))."
                ))
            }
        }
        return Array(planned.sorted { $0.fireDate < $1.fireDate }.prefix(limit))
    }

    @MainActor private static var syncTask: Task<Void, Never>?

    /// Replaces every pending reminder with the current plan.
    @MainActor static func sync(_ context: ModelContext) {
        guard let bills = try? context.fetch(FetchDescriptor<Bill>()) else { return }
        let defaults = UserDefaults.standard
        let plan = plan(
            bills: bills, now: .now,
            minutes: defaults.object(forKey: SettingsKey.reminderMinutes) as? Int ?? SettingsKey.defaultReminderMinutes,
            showAmounts: defaults.object(forKey: SettingsKey.showAmounts) as? Bool ?? true
        )
        let previous = syncTask
        previous?.cancel()
        syncTask = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            center.removeAllPendingNotificationRequests()
            for reminder in plan {
                if Task.isCancelled { return }
                let content = UNMutableNotificationContent()
                content.title = reminder.title
                content.body = reminder.body
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fireDate)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
            }
        }
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}
