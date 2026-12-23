import SwiftUI

@main
struct LiteMailApp: App {
    @StateObject private var mail = GmailViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(mail)
                .preferredColorScheme(.light)
        }
    }
}
