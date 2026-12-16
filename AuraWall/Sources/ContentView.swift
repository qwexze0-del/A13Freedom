import SwiftUI

@MainActor
final class StudioViewModel: ObservableObject {
    @Published var config = WallpaperConfig()
    @Published var showLockPreview = true
    @Published var showControls = true
    @Published var isExporting = false
    @Published var exportProgress: Double = 0.0
    @Published var alertTitle = ""
    @Published var alertMessage = ""
    @Published var showAlert = false

    private let launchDate = Date()

    func currentTimeOffset() -> Double {
        Date().timeIntervalSince(launchDate)
    }

    func exportLivePhoto() {
        guard !isExporting else { return }
        isExporting = true
        exportProgress = 0.0
        let snapshotConfig = config
        let startTime = currentTimeOffset()

        Task {
            do {
                try await LivePhotoExporter.export(config: snapshotConfig, startTime: startTime) { progress in
                    Task { @MainActor in
                        self.exportProgress = progress
                    }
                }
                self.isExporting = false
                self.alertTitle = "Live Photo сохранено"
                self.alertMessage = "Откройте «Настройки → Обои → Добавить новые обои → Фото», выберите сохранённое фото и убедитесь, что включён значок Live."
                self.showAlert = true
            } catch {
                self.isExporting = false
                self.alertTitle = "Ошибка экспорта"
                self.alertMessage = error.localizedDescription
                self.showAlert = true
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var vm = StudioViewModel()

    var body: some View {
        ZStack {
            liveWallpaperCanvas
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        vm.showControls.toggle()
                    }
                }

            if vm.showLockPreview {
                lockScreenOverlay
                    .allowsHitTesting(false)
            }

            VStack {
                topBar
                Spacer()
                if vm.showControls {
                    controlPanel
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .alert(vm.alertTitle, isPresented: $vm.showAlert) {
            Button("ОК", role: .cancel) {}
        } message: {
            Text(vm.alertMessage)
        }
    }

    private var liveWallpaperCanvas: some View {
        TimelineView(.animation) { timeline in
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                context.withCGContext { cgCtx in
                    WallpaperRenderer.draw(in: cgCtx, size: size, time: elapsed, config: vm.config)
                }
            }
        }
    }

    private var lockScreenOverlay: some View {
        VStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.top, 54)

            TimelineView(.periodic(from: .now, by: 15)) { context in
                VStack(spacing: 2) {
                    Text(context.date.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.88))

                    Text(context.date.formatted(.dateTime.hour().minute()))
                        .font(.system(size: 74, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                }
            }
            Spacer()
        }
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    private var topBar: some View {
        HStack {
            Text("AuraWall")
                .font(.headline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())

            Spacer()

            Button {
                withAnimation { vm.showLockPreview.toggle() }
            } label: {
                Image(systemName: vm.showLockPreview ? "clock.fill" : "clock")
                    .font(.body.weight(.semibold))
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(.white)

            Button {
                withAnimation { vm.showControls.toggle() }
            } label: {
                Image(systemName: vm.showControls ? "eye.slash.fill" : "slider.horizontal.3")
                    .font(.body.weight(.semibold))
                    .padding(10)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(.white)
        }
    }

    private var controlPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(WallpaperPreset.allCases) { preset in
                        Button {
                            vm.config.preset = preset
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: preset.systemIcon)
                                    .font(.headline)
                                Text(preset.rawValue)
                                    .font(.caption.weight(.semibold))
                            }
                            .frame(width: 82, height: 56)
                            .background(
                                vm.config.preset == preset
                                    ? Color.white.opacity(0.26)
                                    : Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(vm.config.preset == preset ? Color.white.opacity(0.75) : .clear, lineWidth: 1.5)
                            )
                        }
                        .foregroundStyle(.white)
                    }
                }
            }

            HStack(spacing: 8) {
                ForEach(WallpaperPalette.allCases) { palette in
                    Button {
                        vm.config.palette = palette
                    } label: {
                        Text(palette.rawValue)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                vm.config.palette == palette ? Color.white.opacity(0.28) : Color.white.opacity(0.08),
                                in: Capsule()
                            )
                    }
                    .foregroundStyle(.white)
                }
            }

            VStack(spacing: 8) {
                HStack {
                    Text("Скорость")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $vm.config.speed, in: 0.4...2.5)
                    Text(String(format: "%.1fx", vm.config.speed))
                        .font(.caption.monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
                }
                HStack {
                    Text("Свечение")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: $vm.config.intensity, in: 0.35...1.25)
                    Text("\(Int(vm.config.intensity * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
                }
            }

            Button {
                vm.exportLivePhoto()
            } label: {
                HStack {
                    if vm.isExporting {
                        ProgressView()
                            .tint(.black)
                        Text("Рендер Live Photo: \(Int(vm.exportProgress * 100))%")
                            .fontWeight(.semibold)
                    } else {
                        Image(systemName: "livephoto")
                        Text("Сохранить как Live Photo обои")
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(.black)
            }
            .disabled(vm.isExporting)
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
