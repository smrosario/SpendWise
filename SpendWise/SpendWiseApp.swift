import SwiftData
import SwiftUI
import UserNotifications

/// The one SwiftData store, shared by the app and the Shortcuts intent so a Wallet tap can be logged in the background.
enum SpendWiseStore {
    static let schema = Schema([SpendCategory.self, Txn.self, Bill.self, BudgetLine.self])
    static let result: Result<ModelContainer, Error> = Result { try makeContainer() }

    static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demoData") {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            try Seed.demo(ModelContext(container))
            return container
        }
        #endif
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(cloudKitDatabase: .none))
        let context = ModelContext(container)
        try Seed.prepareCategories(context)
        try context.save()
        return container
    }
}

@main
struct SpendWiseApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    private let store = SpendWiseStore.result

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                RootView().modelContainer(container)
            case .failure(let error):
                ContentUnavailableView(
                    "Couldn't open your data", systemImage: "exclamationmark.triangle",
                    description: Text("Nothing was deleted. Don't remove the app, because that would erase it.\n\n\(error.localizedDescription)")
                )
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { Navigation.shared.tab = .recurring }
    }
}
