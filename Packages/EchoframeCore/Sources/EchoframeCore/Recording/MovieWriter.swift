// 崩溃恢复实测（CrashRecoveryTests，2026-12-09，macOS 27.2）：
// 录到第 12 秒被 SIGKILL 后，.mp4 和 .mov 都能播放，时长都是 10.1 秒（只丢最后一段未落盘的部分）。
// 因此录制直接写最终的 .mp4，不需要先写 .mov 再转换（不需要 Remuxer）。
import AVFoundation

public enum MovieContainer: String, Sendable {
    case mp4, mov

    var fileType: AVFileType { self == .mp4 ? .mp4 : .mov }
}

public struct MovieWriterResult: Sendable, Equatable {
    public let url: URL
    public let duration: TimeInterval
}

/// 把画面和声音样本编码写成文件，每 5 秒落盘一次。
///
/// - `appendVideo` / `appendAudio` 必须在同一个串行队列上调用。
/// - 第一帧画面的 PTS 是会话起点；起点之前（或会话开始前）的声音丢弃。
/// - 输入暂时不接收数据时，直接丢弃该样本。
public final class MovieWriter: @unchecked Sendable {
    /// 录制时写入的容器（由崩溃恢复测试决定，见文件顶部注释）。
    public static let recordingContainer: MovieContainer = .mp4

    private let url: URL
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput
    private var startTime: CMTime?
    private var lastVideoTime: CMTime?
    private var failureReported = false

    /// 写入中途失败时回调一次（在追加样本的队列上），参数是错误说明。
    public var onFailure: ((String) -> Void)?

    public init(url: URL, container: MovieContainer, width: Int, height: Int) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: container.fileType)
        writer.movieFragmentInterval = CMTime(seconds: EncodingSettings.fragmentInterval, preferredTimescale: 600)

        videoInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: EncodingSettings.videoOutputSettings(width: width, height: height)
        )
        videoInput.expectsMediaDataInRealTime = true
        audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: EncodingSettings.audioOutputSettings())
        audioInput.expectsMediaDataInRealTime = true
        writer.add(videoInput)
        writer.add(audioInput)
    }

    public var hasStarted: Bool { startTime != nil }

    public func appendVideo(_ sample: CMSampleBuffer) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        if startTime == nil {
            // 只在全新状态下开头；开头失败后不能再调 startWriting（AVFoundation 会抛异常）。
            guard writer.status == .unknown, writer.startWriting() else { return reportFailureIfNeeded() }
            writer.startSession(atSourceTime: pts)
            startTime = pts
        }
        guard writer.status == .writing, videoInput.isReadyForMoreMediaData else { return reportFailureIfNeeded() }
        if videoInput.append(sample) { lastVideoTime = pts } else { reportFailureIfNeeded() }
    }

    public func appendAudio(_ sample: CMSampleBuffer) {
        guard let start = startTime else { return }
        guard writer.status == .writing else { return reportFailureIfNeeded() }
        guard CMSampleBufferGetPresentationTimeStamp(sample) >= start else { return }
        guard audioInput.isReadyForMoreMediaData else { return }
        if !audioInput.append(sample) { reportFailureIfNeeded() }
    }

    private func reportFailureIfNeeded() {
        guard writer.status == .failed, !failureReported else { return }
        failureReported = true
        onFailure?(writer.error?.localizedDescription ?? "写入录像文件失败")
    }

    /// 没收到过画面时删除文件并返回 nil。
    public func finish() async throws -> MovieWriterResult? {
        guard let start = startTime, let last = lastVideoTime else {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        videoInput.markAsFinished()
        audioInput.markAsFinished()
        writer.endSession(atSourceTime: last)
        await writer.finishWriting()
        if writer.status == .failed {
            throw writer.error ?? CocoaError(.fileWriteUnknown)
        }
        return MovieWriterResult(url: url, duration: (last - start).seconds)
    }
}
