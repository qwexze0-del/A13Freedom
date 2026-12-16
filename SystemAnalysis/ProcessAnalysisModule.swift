import Foundation

@MainActor
public final class ProcessAnalysisModule: FreedomModule {
    public let name = "process_analysis"
    public let title = "Mach VM, dyld & ObjC Runtime"
    public let summaryDescription = "Inspects own task_vm_info, Mach-O header, ASLR slide, dyld images, and ObjC runtime."

    public init() {}

    public func execute(logger: FreedomLogger) -> FreedomModuleReport {
        var mem = a13_task_memory_t()
        let memOk = a13_read_task_memory(&mem)

        var dyldInfo = a13_dyld_summary_t()
        _ = a13_read_dyld_summary(&dyldInfo)

        let objcClasses = A13ObjCBridge.registeredClassCount()
        let sampleBundles = A13ObjCBridge.sampleLoadedBundleIdentifiers(5).joined(separator: ", ")

        let slideHex = String(format: "0x%llx", UInt64(bitPattern: Int64(dyldInfo.main_slide)))
        let hdrHex = String(format: "0x%llx", dyldInfo.main_header_addr)
        let flagsHex = String(format: "0x%08x", dyldInfo.main_flags)
        let residentMB = String(format: "%.2f MB", Double(mem.resident_bytes) / 1_048_576.0)
        let footprintMB = String(format: "%.2f MB", Double(mem.phys_footprint_bytes) / 1_048_576.0)

        var sampleImages: [String] = []
        let imageLimit = min(dyldInfo.image_count, 5)
        var nameBuf = [CChar](repeating: 0, count: 512)
        for idx in 0..<imageLimit {
            if a13_copy_dyld_image_name(idx, &nameBuf, nameBuf.count) {
                let fullPath = String(cString: nameBuf)
                sampleImages.append((fullPath as NSString).lastPathComponent)
            }
        }

        let metrics = [
            FreedomMetric(key: "Loaded dyld Images", value: "\(dyldInfo.image_count)"),
            FreedomMetric(key: "Main Mach-O Address", value: hdrHex),
            FreedomMetric(key: "Main ASLR Slide", value: slideHex),
            FreedomMetric(key: "Mach-O Header Flags", value: flagsHex),
            FreedomMetric(key: "Resident Memory", value: memOk ? residentMB : "Unavailable"),
            FreedomMetric(key: "Physical Footprint", value: memOk ? footprintMB : "Unavailable"),
            FreedomMetric(key: "ObjC Registered Classes", value: "\(objcClasses)"),
            FreedomMetric(key: "Sample dyld Images", value: sampleImages.joined(separator: ", ")),
            FreedomMetric(key: "Sample ObjC Bundles", value: sampleBundles),
        ]

        logger.log(level: "INFO", source: name, message: "dyld images=\(dyldInfo.image_count), slide=\(slideHex)")
        return FreedomModuleReport(
            moduleName: name,
            status: memOk ? .ok : .warning,
            summary: "\(dyldInfo.image_count) dyld images • ASLR slide \(slideHex) • \(objcClasses) ObjC classes",
            metrics: metrics
        )
    }
}
