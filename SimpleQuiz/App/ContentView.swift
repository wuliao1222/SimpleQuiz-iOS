import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            PracticeHomeView()
                .tabItem {
                    Label("刷题", systemImage: "checkmark.circle")
                }

            BankListView()
                .tabItem {
                    Label("题库", systemImage: "books.vertical")
                }

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
        }
    }
}
