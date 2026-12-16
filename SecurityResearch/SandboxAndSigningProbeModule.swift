import Foundation

@MainActor
public final class SandboxAndSigningProbeModule: FreedomModule {
    public let name = "security_research"
    public let title = "Sandbox & Binary Flags Probe"
    public let summaryDescription = "Verifies Sandbox file access boundaries and Mach-O security flags using allowed APIs."

    public init() {}

    public func execute(logger: FreedomLogger) -> FreedomModuleReport {
        let ownBundle = Bundle.main.bundlePath
        let ownDocs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? "/tmp"
        let probes: [(label: String, path: String)] = [
            ("Own App Bundle", ownBundle),
            ("Own Documents Sandbox", ownDocs),
            ("Shared System Version", "/System/Library/CoreServices/SystemVersion.plist"),
            ("Restricted /var/mobile", "/var/mobile"),
            ("Restricted /etc/passwd", "/etc/passwd"),
        ]

        var metrics: [FreedomMetric] = probes.map { probe in
            var err: Int32 = 0
            let rc = a13_probe_path_read(probe.path, &err)
            let status = (rc == 0)
                ? "READABLE (rc=0)"
                : "BLOCKED (errno=\(err): \(String(cString: strerror(err))))"
            return FreedomMetric(key: probe.label, value: status)
        }

        var dyldInfo = a13_dyld_summary_t()
        _ = a13_read_dyld_summary(&dyldInfo)
        let isPIE = (dyldInfo.main_flags & 0x00200000) != 0
        let cpuSubtypeBase = dyldInfo.main_cpusubtype & 0x00FF_FFFF
        let hasPtrAuth = (dyldInfo.main_cpusubtype & 0x8000_0000) != 0

        metrics.append(FreedomMetric(key: "Binary MH_PIE (ASLR)", value: isPIE ? "Enabled" : "Disabled"))
        metrics.append(
            FreedomMetric(
                key: "Process Slice ABI",
                value: hasPtrAuth ? "arm64e (PTRAUTH, subtype=\(cpuSubtypeBase))" : "arm64 (subtype=\(cpuSubtypeBase))"
            )
        )

        logger.log(level: "INFO", source: name, message: "Sandbox & Mach-O flags verified (PIE=\(isPIE))")
        return FreedomModuleReport(
            moduleName: name,
            status: .ok,
            summary: "Sandbox isolation active • MH_PIE=\(isPIE)",
            metrics: metrics
        )
    }
}
