import SwiftUI

@main
struct LiteMailApp: App {
    @StateObject private var mail = MailViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(mail)
        }
    }
}
