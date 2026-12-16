import SwiftUI

@MainActor
final class FreedomViewModel: ObservableObject {
    @Published var reports: [FreedomModuleReport] = []
    @Published var exportedJSON: String = ""
    let logger = FreedomLogger()

    private let registry: FreedomModuleRegistry

    init() {
        let reg = FreedomModuleRegistry()
        reg.register(DeviceInfoModule())
        reg.register(ProcessAnalysisModule())
        reg.register(SandboxAndSigningProbeModule())
        self.registry = reg
        runAudit()
    }

    func runAudit() {
        reports = registry.runAll(logger: logger)
        exportedJSON = logger.exportJSON(reports: reports)
    }
}

struct ContentView: View {
    @StateObject private var viewModel = FreedomViewModel()

    var body: some View {
        TabView {
            modulesTab
                .tabItem {
                    Label("Modules", systemImage: "cpu")
                }

            diagnosticsTab
                .tabItem {
                    Label("Logs", systemImage: "doc.text.magnifyingglass")
                }
        }
    }

    private var modulesTab: some View {
        NavigationStack {
            List {
                Section("Target Reference") {
                    LabeledContent("Project", value: "A13 Freedom")
                    LabeledContent("Target SoC", value: "Apple A13 Bionic (T8030)")
                    LabeledContent("Mode", value: "Userland & Permitted APIs")
                }

                ForEach(viewModel.reports) { report in
                    Section(header: Text(report.moduleName.uppercased()), footer: Text(report.summary)) {
                        ForEach(report.metrics) { metric in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(metric.key)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(metric.value)
                                    .font(.system(.footnote, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("A13 Freedom")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Refresh") {
                        viewModel.runAudit()
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: viewModel.exportedJSON) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    private var diagnosticsTab: some View {
        NavigationStack {
            List(viewModel.logger.entries.reversed()) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text("[\(entry.level)] \(entry.source)")
                        .font(.caption.bold())
                    Text(entry.message)
                        .font(.footnote)
                    Text(entry.timestamp)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Diagnostics")
        }
    }
}
