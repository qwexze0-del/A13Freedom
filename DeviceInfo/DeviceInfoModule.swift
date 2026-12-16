import Foundation
import UIKit

@MainActor
public final class DeviceInfoModule: FreedomModule {
    public let name = "device_info"
    public let title = "Device & XNU Hardware"
    public let summaryDescription = "Reads hardware model, XNU kernel version, CPU cores, and RAM via sysctl/UIDevice."

    public init() {}

    public func execute(logger: FreedomLogger) -> FreedomModuleReport {
        let machine = readSysctlString("hw.machine") ?? "unknown"
        let model = readSysctlString("hw.model") ?? "unknown"
        let osBuild = readSysctlString("kern.osversion") ?? "unknown"
        let kernVersion = readSysctlString("kern.version") ?? "unknown"
        let ncpu = readSysctlU64("hw.ncpu")
        let memBytes = readSysctlU64("hw.memsize")
        let ramGB = String(format: "%.2f GB", Double(memBytes) / 1_073_741_824.0)

        let device = UIDevice.current
        let process = ProcessInfo.processInfo

        let metrics = [
            FreedomMetric(key: "Device Name", value: device.name),
            FreedomMetric(key: "System Version", value: "\(device.systemName) \(device.systemVersion) (\(osBuild))"),
            FreedomMetric(key: "hw.machine", value: machine),
            FreedomMetric(key: "hw.model", value: model),
            FreedomMetric(key: "CPU Cores (hw.ncpu)", value: "\(ncpu) / active: \(process.activeProcessorCount)"),
            FreedomMetric(key: "Physical RAM (hw.memsize)", value: ramGB),
            FreedomMetric(key: "Thermal State", value: thermalLabel(process.thermalState)),
            FreedomMetric(key: "kern.version", value: kernVersion),
        ]

        logger.log(level: "INFO", source: name, message: "Identified \(machine) (\(model)) on \(device.systemVersion)")
        return FreedomModuleReport(
            moduleName: name,
            status: .ok,
            summary: "\(machine) (\(model)) • iOS \(device.systemVersion) (\(osBuild))",
            metrics: metrics
        )
    }

    private func readSysctlString(_ key: String) -> String? {
        var buffer = [CChar](repeating: 0, count: 512)
        guard a13_read_sysctl_string(key, &buffer, buffer.count) else {
            return nil
        }
        return String(cString: buffer)
    }

    private func readSysctlU64(_ key: String) -> UInt64 {
        var value: UInt64 = 0
        _ = a13_read_sysctl_u64(key, &value)
        return value
    }

    private func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}
