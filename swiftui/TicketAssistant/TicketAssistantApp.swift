import SwiftUI

@main
struct TicketAssistantApp: App {
    @StateObject private var store = TaskStore()
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(store)
        }
    }
}
