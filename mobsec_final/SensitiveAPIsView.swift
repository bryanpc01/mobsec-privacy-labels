import SwiftUI
import UIKit

/// One "required reason" API call.
struct APIProbe: Identifiable {
    let id: String
    let title: String
    let category: String   // NSPrivacyAccessedAPIType value
    let run: () -> String

    /// Reason codes this build's manifest declares for the category, or nil if it declares none.
    var declaredReasons: [String]? { BuiltManifest.declaredReasons[category] }

    /// Short form for the Event Log: "[85F4.1]" or "[NOT DECLARED]".
    var declaredTag: String {
        declaredReasons.map { "[\($0.joined(separator: ","))]" } ?? "[NOT DECLARED]"
    }
}

/// Reads the PrivacyInfo.xcprivacy that was actually built into this app,
/// so the screen always shows what this branch's manifest declares.
enum BuiltManifest {
    static let url = Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy")

    static let declaredReasons: [String: [String]] = {
        guard let url,
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let types = plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]] else { return [:] }
        var result: [String: [String]] = [:]
        for entry in types {
            if let category = entry["NSPrivacyAccessedAPIType"] as? String {
                result[category] = entry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
            }
        }
        return result
    }()
}

struct SensitiveAPIsView: View {
    @Environment(EventLog.self) private var log
    @State private var results: [String: String] = [:]
    @AppStorage("appearance") private var appearance: AppearanceSetting = .system

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Call all five") {
                        for probe in APIProbe.all { call(probe) }
                    }
                } footer: {
                    Text(BuiltManifest.url == nil
                         ? "No PrivacyInfo.xcprivacy found in this build."
                         : "Each button calls one category of Apple's required-reason APIs. The reasons shown are read from the PrivacyInfo.xcprivacy built into this app. Nothing here leaves the device.")
                }
                ForEach(APIProbe.all) { probe in
                    Section {
                        if probe.id == "userDefaults" {
                            Picker("Appearance", selection: $appearance) {
                                ForEach(AppearanceSetting.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                        Button("Call \(probe.title) API") { call(probe) }
                        if let result = results[probe.id] {
                            Text(result).font(.caption.monospaced())
                        }
                    } header: {
                        Text(probe.title)
                    } footer: {
                        if let reasons = probe.declaredReasons {
                            Text("\(probe.category)\nDeclared in this build's manifest: \(reasons.joined(separator: ", "))")
                        } else {
                            Text("\(probe.category)\nNOT declared in this build's manifest")
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            .navigationTitle("Sensitive APIs")
            .onChange(of: appearance) { old, new in
                log.record("API", "Appearance changed (UserDefaults write)",
                           detail: "NSPrivacyAccessedAPICategoryUserDefaults \(APIProbe.userDefaultsTag) → \(old.label) → \(new.label), key \"appearance\"")
                if let probe = APIProbe.all.first(where: { $0.id == "userDefaults" }) {
                    results[probe.id] = probe.run()
                }
            }
        }
    }

    private func call(_ probe: APIProbe) {
        let result = probe.run()
        results[probe.id] = result
        log.record("API", "Called \(probe.title)",
                   detail: "\(probe.category) \(probe.declaredTag) → \(result)")
    }
}

extension APIProbe {
    static var userDefaultsTag: String {
        all.first(where: { $0.id == "userDefaults" })?.declaredTag ?? "[NOT DECLARED]"
    }

    static let all: [APIProbe] = [
        APIProbe(id: "userDefaults", title: "User defaults",
                 category: "NSPrivacyAccessedAPICategoryUserDefaults") {
            let stored = UserDefaults.standard.string(forKey: "appearance")
            return "appearance = \(stored ?? "not set (System)")"
        },
        APIProbe(id: "fileTimestamp", title: "File timestamp",
                 category: "NSPrivacyAccessedAPICategoryFileTimestamp") {
            let url = URL.documentsDirectory.appending(path: "probe.txt")
            if !FileManager.default.fileExists(atPath: url.path()) {
                try? Data("probe".utf8).write(to: url)
            }
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path()),
                  let created = attributes[.creationDate] as? Date else {
                return "Could not read timestamp"
            }
            return "probe.txt created \(created.formatted(date: .abbreviated, time: .standard))"
        },
        APIProbe(id: "bootTime", title: "System boot time",
                 category: "NSPrivacyAccessedAPICategorySystemBootTime") {
            let elapsed = ProcessInfo.processInfo.systemUptime - AppClock.launchUptime
            return "Time since app launch: \(Duration.seconds(elapsed).formatted(.time(pattern: .hourMinuteSecond)))"
        },
        APIProbe(id: "diskSpace", title: "Disk space",
                 category: "NSPrivacyAccessedAPICategoryDiskSpace") {
            let values = try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            guard let bytes = values?.volumeAvailableCapacityForImportantUsage else {
                return "Could not read disk space"
            }
            return "Available: \(bytes.formatted(.byteCount(style: .file)))"
        },
        APIProbe(id: "activeKeyboards", title: "Active keyboards",
                 category: "NSPrivacyAccessedAPICategoryActiveKeyboards") {
            let languages = UITextInputMode.activeInputModes.compactMap(\.primaryLanguage)
            return languages.isEmpty ? "No keyboards reported" : languages.joined(separator: ", ")
        },
    ]
}
