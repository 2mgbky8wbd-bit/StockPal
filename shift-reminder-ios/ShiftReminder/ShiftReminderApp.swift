import SwiftUI

@main
struct ShiftReminderApp: App {
    @StateObject private var store = ShiftStore()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.light)
                .onAppear { store.rescheduleNotifications() }
        }
    }
}
