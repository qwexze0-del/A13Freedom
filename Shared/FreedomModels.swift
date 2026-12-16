import Foundation

public enum FreedomModuleStatus: String, Codable, Sendable {
    case ok
    case warning
    case error
}

public struct FreedomMetric: Identifiable, Codable, Sendable {
    public let id: String
    public let key: String
    public let value: String

    public init(key: String, value: String) {
        self.id = key
        self.key = key
        self.value = value
    }
}

public struct FreedomModuleReport: Identifiable, Codable, Sendable {
    public let id: String
    public let moduleName: String
    public let status: FreedomModuleStatus
    public let summary: String
    public let metrics: [FreedomMetric]
    public let executedAt: String

    public init(
        moduleName: String,
        status: FreedomModuleStatus,
        summary: String,
        metrics: [FreedomMetric],
        executedAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = moduleName
        self.moduleName = moduleName
        self.status = status
        self.summary = summary
        self.metrics = metrics
        self.executedAt = executedAt
    }
}

public struct FreedomDiagnosticEntry: Identifiable, Codable, Sendable {
    public let id: UUID
    public let timestamp: String
    public let level: String
    public let source: String
    public let message: String

    public init(level: String, source: String, message: String) {
        self.id = UUID()
        self.timestamp = ISO8601DateFormatter().string(from: Date())
        self.level = level
        self.source = source
        self.message = message
    }
}
