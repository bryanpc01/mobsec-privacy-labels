import Foundation
import Observation
import CoreTransferable
import UniformTypeIdentifiers
import os

/// One thing the app did. This is the ground truth that every
/// detection tool (proxy, Privacy Report, App Privacy Report) is compared against.
nonisolated struct LogEntry: Identifiable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let category: String      // "App", "ATT", "API", "Location", "Network"
    let action: String
    let detail: String
    let destination: String?  // nil = data stayed on the device
}

@Observable
final class EventLog {
    private(set) var entries: [LogEntry] = []
    private let logger = Logger(subsystem: "com.phbryan.mobsecfinal", category: "events")

    init() {
        record("App", "Launched", detail: "branch: \(BranchIdentity.name)")
    }

    func record(_ category: String, _ action: String, detail: String = "", destination: String? = nil) {
        let entry = LogEntry(id: UUID(), timestamp: .now, category: category,
                             action: action, detail: detail, destination: destination)
        entries.insert(entry, at: 0)
        // Mirrors every event to Console.app (filter on subsystem com.phbryan.mobsecfinal).
        logger.info("[\(category, privacy: .public)] \(action, privacy: .public) \(detail, privacy: .public) -> \(destination ?? "on-device", privacy: .public)")
    }

    func clear() {
        entries.removeAll()
        record("App", "Log cleared")
    }
}

/// Lets the Share button export the log as a .json file (AirDrop it to your Mac).
nonisolated struct LogExport: Transferable {
    let entries: [LogEntry]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { export in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(Array(export.entries.reversed()))   // oldest first
        }
        .suggestedFileName("mobsec-event-log.json")
    }
}
