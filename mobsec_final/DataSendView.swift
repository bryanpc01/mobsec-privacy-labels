import SwiftUI
import CoreLocation
import AdSupport
import UIKit

/// Echo servers: they return whatever you send, so the proxy and the app
/// both show exactly what left the phone.
enum Endpoint: String, CaseIterable, Identifiable {
    case httpbin = "httpbin.org"
    case postmanEcho = "postman-echo.com"
    var id: String { rawValue }
    var url: URL { URL(string: "https://\(rawValue)/post")! }
}

nonisolated struct Coordinate: Codable, Sendable {
    var latitude: Double
    var longitude: Double
}

nonisolated struct Payload: Codable, Sendable {
    var sentAt: Date
    var email: String?
    var coarseLocation: Coordinate?
    var userID: String?
    var idfa: String?
    var idfv: String?
}

nonisolated enum LocationError: Error {
    case denied, unavailable, timedOut
}

/// A stable per-install identifier: makes everything sent with it "linked" data.
enum UserIdentity {
    static var id: String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: "researchUserID") { return existing }
        let new = UUID().uuidString
        defaults.set(new, forKey: "researchUserID")
        return new
    }
}

struct DataSendView: View {
    @Environment(EventLog.self) private var log
    @State private var email = ""
    @State private var includeLocation = false
    @State private var attachUserID = false
    @State private var includeIDFA = false
    @State private var includeIDFV = false
    @State private var endpoint: Endpoint = .httpbin
    @State private var sending = false
    @State private var lastResult = ""
    @State private var locationManager = CLLocationManager()

    var body: some View {
        NavigationStack {
            Form {
                Section("Data to send") {
                    TextField("Email (optional)", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Coarse location (about 1 km)", isOn: $includeLocation)
                        .onChange(of: includeLocation) { _, isOn in
                            if isOn { locationManager.requestWhenInUseAuthorization() }
                        }
                    Toggle("Attach user ID", isOn: $attachUserID)
                    Toggle("Include IDFA", isOn: $includeIDFA)
                    Toggle("Include IDFV", isOn: $includeIDFV)
                }
                Section("Destination") {
                    Picker("Endpoint", selection: $endpoint) {
                        ForEach(Endpoint.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
                Section {
                    Button(sending ? "Sending…" : "Send") {
                        Task { await send() }
                    }
                    .disabled(sending)
                    if !lastResult.isEmpty {
                        Text(lastResult).font(.caption.monospaced())
                    }
                } footer: {
                    Text("User ID for this install: \(UserIdentity.id)")
                }
            }
            .navigationTitle("Data Send")
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }

        var payload = Payload(sentAt: .now)
        if !email.isEmpty { payload.email = email }
        if attachUserID { payload.userID = UserIdentity.id }
        if includeIDFA { payload.idfa = ASIdentifierManager.shared().advertisingIdentifier.uuidString }
        if includeIDFV { payload.idfv = UIDevice.current.identifierForVendor?.uuidString }
        if includeLocation {
            do {
                payload.coarseLocation = try await Self.coarseLocation()
            } catch {
                log.record("Location", "Location not included", detail: "\(error)")
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let body = try? encoder.encode(payload) else { return }
        let json = String(decoding: body, as: UTF8.self)

        var request = URLRequest(url: endpoint.url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            lastResult = "HTTP \(code) from \(endpoint.rawValue), \(data.count) bytes echoed back"
            log.record("Network", "POST to \(endpoint.rawValue)",
                       detail: "\(json) → HTTP \(code)", destination: endpoint.rawValue)
        } catch {
            let nsError = error as NSError
            lastResult = "Failed: \(nsError.localizedDescription) [\(nsError.domain) \(nsError.code)]"
            log.record("Network", "POST to \(endpoint.rawValue) FAILED",
                       detail: "\(json) → \(nsError.domain) \(nsError.code): \(nsError.localizedDescription)")
        }
    }

    /// First location fix, rounded to 2 decimal places (about 1 km). Gives up after 10 s.
    nonisolated private static func coarseLocation() async throws -> Coordinate {
        try await withThrowingTaskGroup(of: Coordinate.self) { group in
            group.addTask {
                for try await update in CLLocationUpdate.liveUpdates() {
                    if update.authorizationDenied || update.authorizationDeniedGlobally {
                        throw LocationError.denied
                    }
                    if let location = update.location {
                        return Coordinate(
                            latitude: (location.coordinate.latitude * 100).rounded() / 100,
                            longitude: (location.coordinate.longitude * 100).rounded() / 100)
                    }
                }
                throw LocationError.unavailable
            }
            group.addTask {
                try await Task.sleep(for: .seconds(10))
                throw LocationError.timedOut
            }
            guard let first = try await group.next() else { throw LocationError.unavailable }
            group.cancelAll()
            return first
        }
    }
}
