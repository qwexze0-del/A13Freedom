import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct VideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mp4" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("aurawall_import_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

struct LoopingVideoView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.configure(with: url)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.configure(with: url)
    }

    final class PlayerContainerView: UIView {
        private var queuePlayer: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var currentURL: URL?
        private let playerLayer = AVPlayerLayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            playerLayer.videoGravity = .resizeAspectFill
            layer.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            playerLayer.frame = bounds
        }

        func configure(with url: URL) {
            guard currentURL != url else { return }
            currentURL = url
            let item = AVPlayerItem(url: url)
            let player = AVQueuePlayer(playerItem: item)
            player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: item)
            queuePlayer = player
            playerLayer.player = player
            player.play()
        }
    }
}

@MainActor
final class StudioViewModel: ObservableObject {
    @Published var config = WallpaperConfig()
    @Published var customVideoURL: URL?
    @Published var selectedPhotoItem: PhotosPickerItem?
    @Published var showFileImporter = false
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

    func loadPickedPhotoVideo(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            do {
                if let transferred = try await item.loadTransferable(type: VideoTransferable.self) {
                    self.customVideoURL = transferred.url
                } else {
                    self.showError("Не удалось загрузить выбранное видео.")
                }
            } catch {
                self.showError(error.localizedDescription)
            }
        }
    }

    func importVideoFile(result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
            let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
            let copyURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("aurawall_file_\(UUID().uuidString).\(ext)")
            do {
                try? FileManager.default.removeItem(at: copyURL)
                try FileManager.default.copyItem(at: url, to: copyURL)
                self.customVideoURL = copyURL
            } catch {
                self.showError(error.localizedDescription)
            }
        case .failure(let error):
            self.showError(error.localizedDescription)
        }
    }

    func exportLivePhoto() {
        guard !isExporting else { return }
        isExporting = true
        exportProgress = 0.0
        let snapshotConfig = config
        let videoURL = customVideoURL
        let startTime = currentTimeOffset()

        Task {
            do {
                if let videoURL {
                    try await LivePhotoExporter.exportVideo(sourceURL: videoURL) { progress in
                        Task { @MainActor in
                            self.exportProgress = progress
                        }
                    }
                } else {
                    try await LivePhotoExporter.export(config: snapshotConfig, startTime: startTime) { progress in
                        Task { @MainActor in
                            self.exportProgress = progress
                        }
                    }
                }
                self.isExporting = false
                self.alertTitle = "Live Photo сохранено"
                self.alertMessage = "Откройте «Настройки → Обои → Добавить новые обои → Фото», выберите сохранённое фото и убедитесь, что включён значок Live."
                self.showAlert = true
            } catch {
                self.isExporting = false
                self.showError(error.localizedDescription)
            }
        }
    }

    private func showError(_ message: String) {
        alertTitle = "Ошибка"
        alertMessage = message
        showAlert = true
    }
}

struct ContentView: View {
    @StateObject private var vm = StudioViewModel()

    var body: some View {
        ZStack {
            backgroundStage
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
        .onChange(of: vm.selectedPhotoItem) { _, newValue in
            vm.loadPickedPhotoVideo(newValue)
        }
        .fileImporter(
            isPresented: $vm.showFileImporter,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie, .avi],
            allowsMultipleSelection: false
        ) { result in
            vm.importVideoFile(result: result)
        }
        .alert(vm.alertTitle, isPresented: $vm.showAlert) {
            Button("ОК", role: .cancel) {}
        } message: {
            Text(vm.alertMessage)
        }
    }

    @ViewBuilder
    private var backgroundStage: some View {
        if let videoURL = vm.customVideoURL {
            LoopingVideoView(url: videoURL)
        } else {
            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    context.withCGContext { cgCtx in
                        WallpaperRenderer.draw(in: cgCtx, size: size, time: elapsed, config: vm.config)
                    }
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                PhotosPicker(selection: $vm.selectedPhotoItem, matching: .videos) {
                    Label("Из Фото", systemImage: "photo.on.rectangle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .foregroundStyle(.white)

                Button {
                    vm.showFileImporter = true
                } label: {
                    Label("Файл MP4/MOV", systemImage: "folder")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .foregroundStyle(.white)

                if vm.customVideoURL != nil {
                    Button {
                        vm.customVideoURL = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.body)
                            .padding(9)
                            .background(Color.red.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .foregroundStyle(.white)
                }
            }

            if vm.customVideoURL == nil {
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
                                .frame(width: 82, height: 54)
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

                VStack(spacing: 6) {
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
            } else {
                Text("Выбрано своё видео (первые 3 сек. будут экспортированы как Live Photo).")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.85))
            }

            Button {
                vm.exportLivePhoto()
            } label: {
                HStack {
                    if vm.isExporting {
                        ProgressView()
                            .tint(.black)
                        Text("Конвертация Live Photo: \(Int(vm.exportProgress * 100))%")
                            .fontWeight(.semibold)
                    } else {
                        Image(systemName: "livephoto")
                        Text(vm.customVideoURL == nil ? "Сохранить сцену как Live Photo" : "Сохранить своё видео как Live Photo")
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
