import SwiftData
import SwiftUI

@Observable
final class Navigation {
    static let shared = Navigation()
    enum Tab: Hashable { case budget, spending, recurring, settings }
    var tab = Tab.budget
    var saveError: String?
}

extension ModelContext {
    /// Saves, then refreshes reminders. On failure the edit is undone and the user is told.
    @MainActor @discardableResult
    func commit() -> Bool {
        do {
            try save()
            Reminders.sync(self)
            return true
        } catch {
            rollback()
            Navigation.shared.saveError = error.localizedDescription
            return false
        }
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.appLock) private var lockEnabled = false
    @AppStorage(SettingsKey.appearance) private var appearance = Appearance.system
    @State private var scene: UIWindowScene?
    @State private var navigation = Navigation.shared
    @State private var lock = AppLock()
    @State private var today = Date.now.calendarDay
    @State private var showingSplash = true

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("Budget", systemImage: "chart.pie.fill", value: .budget) { BudgetView(today: today) }
            Tab("Spending", systemImage: "chart.bar.fill", value: .spending) { SpendingView(today: today) }
            Tab("Recurring", systemImage: "calendar", value: .recurring) { RecurringView(today: today) }
            Tab("Settings", systemImage: "gearshape.fill", value: .settings) { SettingsView() }
        }
        .overlay {
            if showingSplash {
                SplashView()
                    .transition(.opacity)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.easeOut(duration: 0.35)) {
                showingSplash = false
            }
        }
        .background(WindowReader {
            lock.attach(to: $0)
            appearance.apply(to: $0)
            scene = $0
        })
        .onChange(of: appearance) { appearance.apply(to: scene) }
        .alert("Couldn't save", isPresented: Binding(get: { navigation.saveError != nil }, set: { if !$0 { navigation.saveError = nil } })) {
            Button("OK") {}
        } message: {
            Text(navigation.saveError ?? "")
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            lock.phaseChanged(phase, enabled: lockEnabled)
            if phase == .active {
                today = Date.now.calendarDay
                Reminders.sync(context)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            today = Date.now.calendarDay
        }
    }
}
