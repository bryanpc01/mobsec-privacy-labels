import SwiftUI

@main struct MyApp: App {
    @State private var log = EventLog()
    @AppStorage("appearance") private var appearance: AppearanceSetting = .system

    init() {
        // Reference point for the system-boot-time probe (reason 35F9.1:
        // measure time elapsed between events inside the app).
        AppClock.launchUptime = ProcessInfo.processInfo.systemUptime
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(log)
                .preferredColorScheme(appearance.colorScheme)
                .branchBorder()
        }
    }
}

enum AppClock {
    static var launchUptime: TimeInterval = 0
}
