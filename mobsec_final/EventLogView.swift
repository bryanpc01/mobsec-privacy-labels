import SwiftUI

struct EventLogView: View {
    @Environment(EventLog.self) private var log

    var body: some View {
        NavigationStack {
            List(log.entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(entry.category).font(.caption.bold())
                        Spacer()
                        Text(entry.timestamp, format: .dateTime.hour().minute().second())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(entry.action)
                    if !entry.detail.isEmpty {
                        Text(entry.detail)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Text(entry.destination.map { "Sent to: \($0)" } ?? "Stayed on device")
                        .font(.caption2)
                        .foregroundStyle(entry.destination == nil ? Color.secondary : Color.orange)
                }
            }
            .navigationTitle("Event Log")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", role: .destructive) { log.clear() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: LogExport(entries: log.entries),
                              preview: SharePreview("MobSec event log"))
                }
            }
        }
    }
}
