import SwiftUI

@main
struct SimpleQuizApp: App {
    @StateObject private var storage = BankStorageManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(storage)
        }
    }
}
