import EchoframeCore
import Foundation
import ScreenCaptureKit

/// 用 ScreenCaptureKit 录选区画面和系统声音，样本交给 MovieWriter。
/// 画面和声音在同一个串行队列上回调，满足 MovieWriter 的调用约定。
final class CaptureSession: NSObject, SCStreamOutput, SCStreamDelegate {
    struct CaptureError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let selection: Selection
    private let showsCursor: Bool
    private let excludedWindowNumbers: [CGWindowID]
    private let writer: MovieWriter
    private let onError: @MainActor (String) -> Void
    private let queue = DispatchQueue(label: "io.github.hezizi.echoframe.capture")
    private var stream: SCStream?

    init(selection: Selection, showsCursor: Bool, excludedWindowNumbers: [CGWindowID],
         writer: MovieWriter, onError: @escaping @MainActor (String) -> Void) {
        self.selection = selection
        self.showsCursor = showsCursor
        self.excludedWindowNumbers = excludedWindowNumbers
        self.writer = writer
        self.onError = onError
    }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == selection.displayID }) else {
            throw CaptureError(message: "显示器不可用")
        }
        let excluded = content.windows.filter { excludedWindowNumbers.contains($0.windowID) }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)

        let config = SCStreamConfiguration()
        config.sourceRect = selection.rectInDisplay
        let size = CaptureGeometry.outputPixelSize(for: selection.rectInDisplay, scale: selection.scale)
        config.width = size.width
        config.height = size.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(EncodingSettings.frameRate))
        config.showsCursor = showsCursor
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = EncodingSettings.audioSampleRate
        config.channelCount = EncodingSettings.audioChannels
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 6

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    /// 停止录制，并等队列里已经到达的样本都交给写入器后才返回。
    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { done.resume() }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sample.isValid else { return }
        switch type {
        case .screen:
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let raw = attachments.first?[.status] as? Int,
                  SCFrameStatus(rawValue: raw) == .complete else { return }
            writer.appendVideo(sample)
        case .audio:
            writer.appendAudio(sample)
        default:
            break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let message = error.localizedDescription
        let onError = self.onError
        Task { @MainActor in onError(message) }
    }
}
