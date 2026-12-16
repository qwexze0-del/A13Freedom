import Foundation

@MainActor
public protocol FreedomModule {
    var name: String { get }
    var title: String { get }
    var summaryDescription: String { get }
    func execute(logger: FreedomLogger) -> FreedomModuleReport
}

@MainActor
public final class FreedomModuleRegistry {
    private var modules: [any FreedomModule] = []

    public init() {}

    public func register(_ module: any FreedomModule) {
        modules.append(module)
    }

    public func allModules() -> [any FreedomModule] {
        modules
    }

    public func runAll(logger: FreedomLogger) -> [FreedomModuleReport] {
        modules.map { module in
            logger.log(level: "INFO", source: module.name, message: "Executing \(module.title)")
            let report = module.execute(logger: logger)
            logger.log(level: "INFO", source: module.name, message: "Finished (\(report.status.rawValue))")
            return report
        }
    }
}
