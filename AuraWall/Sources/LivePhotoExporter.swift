import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

enum LivePhotoExportError: LocalizedError {
    case photoAccessDenied
    case pixelBufferCreationFailed
    case writerSetupFailed(String)
    case imageEncodingFailed
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .photoAccessDenied:
            return "Нет доступа к Фото. Разрешите добавление в Настройки → Конфиденциальность → Фото."
        case .pixelBufferCreationFailed:
            return "Не удалось создать графический буфер кадра."
        case .writerSetupFailed(let reason):
            return "Ошибка кодировщика видео: \(reason)"
        case .imageEncodingFailed:
            return "Не удалось сохранить ключевой кадр JPEG."
        case .saveFailed(let reason):
            return "Ошибка сохранения Live Photo: \(reason)"
        }
    }
}

enum LivePhotoExporter {
    static let exportWidth = 828
    static let exportHeight = 1792
    static let fps: Int32 = 30
    static let totalFrames = 75 // 2.5 seconds

    static func export(
        config: WallpaperConfig,
        startTime: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw LivePhotoExportError.photoAccessDenied
        }

        let assetID = UUID().uuidString
        let tempDir = FileManager.default.temporaryDirectory
        let movURL = tempDir.appendingPathComponent("aurawall_\(assetID).mov")
        let jpgURL = tempDir.appendingPathComponent("aurawall_\(assetID).jpg")

        try? FileManager.default.removeItem(at: movURL)
        try? FileManager.default.removeItem(at: jpgURL)
        defer {
            try? FileManager.default.removeItem(at: movURL)
            try? FileManager.default.removeItem(at: jpgURL)
        }

        try writeStillImage(to: jpgURL, assetIdentifier: assetID, config: config, time: startTime)
        try await writePairedVideo(
            to: movURL,
            assetIdentifier: assetID,
            config: config,
            startTime: startTime,
            onProgress: onProgress
        )
        try await saveToPhotoLibrary(imageURL: jpgURL, videoURL: movURL)
    }

    static func exportVideo(
        sourceURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw LivePhotoExportError.photoAccessDenied
        }

        let assetID = UUID().uuidString
        let tempDir = FileManager.default.temporaryDirectory
        let movURL = tempDir.appendingPathComponent("aurawall_vid_\(assetID).mov")
        let jpgURL = tempDir.appendingPathComponent("aurawall_vid_\(assetID).jpg")

        try? FileManager.default.removeItem(at: movURL)
        try? FileManager.default.removeItem(at: jpgURL)
        defer {
            try? FileManager.default.removeItem(at: movURL)
            try? FileManager.default.removeItem(at: jpgURL)
        }

        let asset = AVURLAsset(url: sourceURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw LivePhotoExportError.writerSetupFailed("В выбранном файле нет видеодорожки.")
        }

        let duration = try await asset.load(.duration)
        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let maxDuration = CMTime(seconds: 3.0, preferredTimescale: 600)
        let clipDuration = CMTimeMinimum(duration, maxDuration)
        guard clipDuration.seconds > 0.1 else {
            throw LivePhotoExportError.writerSetupFailed("Видео слишком короткое.")
        }

        try await writeStillImageFromAsset(asset: asset, to: jpgURL, assetIdentifier: assetID)
        onProgress(0.15)

        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: clipDuration)
        let readerOutputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: readerOutputSettings)
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else {
            throw LivePhotoExportError.writerSetupFailed("Не удалось прочитать видеодорожку.")
        }
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: movURL, fileType: .mov)
        let idItem = AVMutableMetadataItem()
        idItem.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as NSString
        idItem.keySpace = .quickTimeMetadata
        idItem.value = assetID as NSString
        idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [idItem]

        let width = max(2, Int(abs(naturalSize.width)))
        let height = max(2, Int(abs(naturalSize.height)))
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        videoInput.transform = preferredTransform
        guard writer.canAdd(videoInput) else {
            throw LivePhotoExportError.writerSetupFailed("Не удалось настроить кодирование H.264.")
        }
        writer.add(videoInput)

        let metaAdaptor = try attachStillImageMetadataTrack(to: writer)

        guard reader.startReading() else {
            throw LivePhotoExportError.writerSetupFailed(reader.error?.localizedDescription ?? "Reader failed")
        }
        guard writer.startWriting() else {
            throw LivePhotoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Writer failed")
        }
        writer.startSession(atSourceTime: .zero)

        let stillItem = AVMutableMetadataItem()
        stillItem.key = "com.apple.quicktime.still-image-time" as NSString
        stillItem.keySpace = .quickTimeMetadata
        stillItem.value = 0 as NSNumber
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
        metaAdaptor.append(
            AVTimedMetadataGroup(
                items: [stillItem],
                timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 30))
            )
        )
        metaAdaptor.assetWriterInput.markAsFinished()

        let totalSec = max(0.1, clipDuration.seconds)
        while reader.status == .reading {
            if !videoInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 10_000_000)
                continue
            }
            guard let sample = readerOutput.copyNextSampleBuffer() else {
                break
            }
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            if !videoInput.append(sample) {
                throw LivePhotoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Sample append failed")
            }
            let frac = min(0.98, 0.15 + 0.80 * (pts.seconds / totalSec))
            onProgress(frac)
        }

        if reader.status == .failed {
            throw LivePhotoExportError.writerSetupFailed(reader.error?.localizedDescription ?? "Read failed")
        }

        videoInput.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }
        if writer.status != .completed {
            throw LivePhotoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Finish failed")
        }

        onProgress(1.0)
        try await saveToPhotoLibrary(imageURL: jpgURL, videoURL: movURL)
    }

    private static func writeStillImageFromAsset(asset: AVAsset, to url: URL, assetIdentifier: String) async throws {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let cgImage: CGImage = try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: .zero)]) { _, image, _, _, error in
                if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? LivePhotoExportError.imageEncodingFailed)
                }
            }
        }

        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw LivePhotoExportError.imageEncodingFailed
        }
        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.94,
            kCGImagePropertyMakerAppleDictionary: ["17": assetIdentifier]
        ]
        CGImageDestinationAddImage(dest, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw LivePhotoExportError.imageEncodingFailed
        }
    }

    private static func renderCGImage(config: WallpaperConfig, time: Double) -> CGImage? {
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: exportWidth,
            height: exportHeight,
            bitsPerComponent: 8,
            bytesPerRow: exportWidth * 4,
            space: space,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        // Flip Y so CoreGraphics bitmap matches SwiftUI Canvas top-left origin.
        ctx.translateBy(x: 0, y: CGFloat(exportHeight))
        ctx.scaleBy(x: 1, y: -1)
        WallpaperRenderer.draw(
            in: ctx,
            size: CGSize(width: exportWidth, height: exportHeight),
            time: time,
            config: config
        )
        return ctx.makeImage()
    }

    private static func writeStillImage(
        to url: URL,
        assetIdentifier: String,
        config: WallpaperConfig,
        time: Double
    ) throws {
        guard let cgImage = renderCGImage(config: config, time: time),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw LivePhotoExportError.imageEncodingFailed
        }

        let properties: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.94,
            kCGImagePropertyMakerAppleDictionary: ["17": assetIdentifier]
        ]
        CGImageDestinationAddImage(dest, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw LivePhotoExportError.imageEncodingFailed
        }
    }

    private static func writePairedVideo(
        to url: URL,
        assetIdentifier: String,
        config: WallpaperConfig,
        startTime: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        let idItem = AVMutableMetadataItem()
        idItem.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as NSString
        idItem.keySpace = .quickTimeMetadata
        idItem.value = assetIdentifier as NSString
        idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [idItem]

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: exportWidth,
            AVVideoHeightKey: exportHeight
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let bufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: exportWidth,
            kCVPixelBufferHeightKey as String: exportHeight,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: bufferAttrs
        )

        guard writer.canAdd(videoInput) else {
            throw LivePhotoExportError.writerSetupFailed("Cannot add video input")
        }
        writer.add(videoInput)

        let metaAdaptor = try attachStillImageMetadataTrack(to: writer)

        guard writer.startWriting() else {
            throw LivePhotoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "startWriting failed")
        }
        writer.startSession(atSourceTime: .zero)

        let stillItem = AVMutableMetadataItem()
        stillItem.key = "com.apple.quicktime.still-image-time" as NSString
        stillItem.keySpace = .quickTimeMetadata
        stillItem.value = 0 as NSNumber
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
        let stillGroup = AVTimedMetadataGroup(
            items: [stillItem],
            timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: fps))
        )
        metaAdaptor.append(stillGroup)
        metaAdaptor.assetWriterInput.markAsFinished()

        for frame in 0..<totalFrames {
            while !videoInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            guard let pool = pixelAdaptor.pixelBufferPool else {
                throw LivePhotoExportError.pixelBufferCreationFailed
            }
            var bufferOut: CVPixelBuffer?
            let rc = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &bufferOut)
            guard rc == kCVReturnSuccess, let pixelBuffer = bufferOut else {
                throw LivePhotoExportError.pixelBufferCreationFailed
            }

            let frameTime = startTime + Double(frame) / Double(fps)
            drawFrame(into: pixelBuffer, config: config, time: frameTime)

            let pts = CMTime(value: CMTimeValue(frame), timescale: fps)
            if !pixelAdaptor.append(pixelBuffer, withPresentationTime: pts) {
                throw LivePhotoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "append failed")
            }
            onProgress(Double(frame + 1) / Double(totalFrames))
        }

        videoInput.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }

        if writer.status != .completed {
            throw LivePhotoExportError.writerSetupFailed(writer.error?.localizedDescription ?? "Unknown finish error")
        }
    }

    private static func attachStillImageMetadataTrack(to writer: AVAssetWriter) throws -> AVAssetWriterInputMetadataAdaptor {
        let spec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String
        ]
        var formatDesc: CMFormatDescription?
        let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [spec] as CFArray,
            formatDescriptionOut: &formatDesc
        )
        guard status == noErr, let desc = formatDesc else {
            throw LivePhotoExportError.writerSetupFailed("Metadata format description failed (\(status))")
        }
        let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: desc)
        let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
        guard writer.canAdd(metaInput) else {
            throw LivePhotoExportError.writerSetupFailed("Cannot add metadata input")
        }
        writer.add(metaInput)
        return adaptor
    }

    private static func drawFrame(into pixelBuffer: CVPixelBuffer, config: WallpaperConfig, time: Double) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let space = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let ctx = CGContext(
            data: baseAddr,
            width: exportWidth,
            height: exportHeight,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: space,
            bitmapInfo: bitmapInfo
        ) else { return }

        ctx.translateBy(x: 0, y: CGFloat(exportHeight))
        ctx.scaleBy(x: 1, y: -1)
        WallpaperRenderer.draw(
            in: ctx,
            size: CGSize(width: exportWidth, height: exportHeight),
            time: time,
            config: config
        )
    }

    private static func saveToPhotoLibrary(imageURL: URL, videoURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                let imgOpts = PHAssetResourceCreationOptions()
                imgOpts.shouldMoveFile = false
                request.addResource(with: .photo, fileURL: imageURL, options: imgOpts)

                let vidOpts = PHAssetResourceCreationOptions()
                vidOpts.shouldMoveFile = false
                request.addResource(with: .pairedVideo, fileURL: videoURL, options: vidOpts)
            }) { success, error in
                if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing: LivePhotoExportError.saveFailed(error?.localizedDescription ?? "Unknown Photos error")
                    )
                }
            }
        }
    }
}
