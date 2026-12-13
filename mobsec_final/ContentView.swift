import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            Tab("Tracking", systemImage: "hand.raised") {
                TrackingView()
            }
            Tab("APIs", systemImage: "cpu") {
                SensitiveAPIsView()
            }
            Tab("Send", systemImage: "paperplane") {
                DataSendView()
            }
            Tab("Log", systemImage: "list.bullet.rectangle") {
                EventLogView()
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(EventLog())
}
