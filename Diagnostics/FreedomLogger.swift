import Foundation
import OSLog

@MainActor
public final class FreedomLogger: ObservableObject {
    @Published public private(set) var entries: [FreedomDiagnosticEntry] = []

    private let osLogger = Logger(subsystem: "com.a13freedom.research", category: "runtime")
    private let maxEntries = 200

    public init() {}

    public func log(level: String, source: String, message: String) {
        let entry = FreedomDiagnosticEntry(level: level, source: source, message: message)
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        osLogger.info("[\(level, privacy: .public)] \(source, privacy: .public): \(message, privacy: .public)")
    }

    public func exportJSON(reports: [FreedomModuleReport]) -> String {
        struct ExportPayload: Codable {
            let exportedAt: String
            let reports: [FreedomModuleReport]
            let logs: [FreedomDiagnosticEntry]
        }

        let payload = ExportPayload(
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            reports: reports,
            logs: entries
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
