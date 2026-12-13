import SwiftUI
import AppTrackingTransparency
import AdSupport
import UIKit

struct TrackingView: View {
    @Environment(EventLog.self) private var log
    @Environment(\.scenePhase) private var scenePhase
    @State private var status = ATTrackingManager.trackingAuthorizationStatus
    @State private var idfa = ASIdentifierManager.shared().advertisingIdentifier.uuidString
    @State private var idfv = TrackingView.currentIDFV()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Authorization", value: status.label)
                    LabeledContent("IDFA") {
                        Text(idfa)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                    LabeledContent("IDFV") {
                        Text(idfv)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("Current state")
                } footer: {
                    Text("IDFA: shared by every app on this iPhone, real value only after Allow. IDFV: shared only by apps from the same developer, no permission needed, so ATT does not change it.")
                }
                Section {
                    Button("Request tracking permission") {
                        Task { await requestPermission() }
                    }
                    Button("Re-read status, IDFA and IDFV") {
                        refresh(reason: "Manual re-read", alwaysLog: true)
                    }
                } footer: {
                    Text("The system prompt only appears while status is Not Determined. To see it again, delete the app and reinstall it from Xcode. Changing Settings > Privacy & Security > Tracking is picked up when you return to the app.")
                }
            }
            .navigationTitle("Tracking (ATT)")
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refresh(reason: "App became active") }
            }
        }
    }
    private func requestPermission() async {
        log.record("ATT", "Requested authorization", detail: "status before: \(status.label)")
        let result = await ATTrackingManager.requestTrackingAuthorization()
        log.record("ATT", "Prompt returned", detail: "result: \(result.label)")
        refresh(reason: "After prompt", alwaysLog: true)
    }

    /// Reads status and IDFA. Logs only when something changed (unless alwaysLog).
    private func refresh(reason: String, alwaysLog: Bool = false) {
        let newStatus = ATTrackingManager.trackingAuthorizationStatus
        let newIDFA = ASIdentifierManager.shared().advertisingIdentifier.uuidString
        let newIDFV = Self.currentIDFV()
        if alwaysLog || newStatus != status || newIDFA != idfa || newIDFV != idfv {
            log.record("ATT", reason, detail: "status: \(newStatus.label) · IDFA: \(newIDFA) · IDFV: \(newIDFV)")
        }
        status = newStatus
        idfa = newIDFA
        idfv = newIDFV
    }

    /// identifierForVendor is nil briefly after a restart, before the first unlock.
    static func currentIDFV() -> String {
        UIDevice.current.identifierForVendor?.uuidString ?? "unavailable (device not yet unlocked)"
    }
}

extension ATTrackingManager.AuthorizationStatus {
    var label: String {
        switch self {
        case .notDetermined: "Not Determined"
        case .restricted: "Restricted"
        case .denied: "Denied"
        case .authorized: "Authorized"
        @unknown default: "Unknown (\(rawValue))"
        }
    }
}
