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
    /// 录制时写入的容器。
    public static let recordingContainer: MovieContainer = .mp4

    private let url: URL
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput
    private var startTime: CMTime?
    private var lastVideoTime: CMTime?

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
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: pts)
            startTime = pts
        }
        guard writer.status == .writing, videoInput.isReadyForMoreMediaData else { return }
        if videoInput.append(sample) { lastVideoTime = pts }
    }

    public func appendAudio(_ sample: CMSampleBuffer) {
        guard let start = startTime, writer.status == .writing else { return }
        guard CMSampleBufferGetPresentationTimeStamp(sample) >= start else { return }
        guard audioInput.isReadyForMoreMediaData else { return }
        audioInput.append(sample)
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
