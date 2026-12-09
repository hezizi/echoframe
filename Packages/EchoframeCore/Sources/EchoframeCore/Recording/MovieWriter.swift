// 容器选择（2026-12-09，macOS 27.2）：
// - 崩溃恢复实测（CrashRecoveryTests）：录到第 12 秒被 SIGKILL 后，.mp4 和 .mov 都能播放 10.1 秒。
// - 但真实录屏时，分段写 .mp4 会间歇性失败（CoreMedia MovieHeaderMaker err=-16341，在落盘点或收尾时），
//   合成数据复现不出来；其他项目也报告过硬件 H.264 + 分段 MP4 的同一错误，分段 .mov 正常。
// 因此录制时写分段 .mov，停止后用 Remuxer 无损转成 .mp4（设计文档 5.3 预留的退路）。
import AVFoundation
import os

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
    public static let recordingContainer: MovieContainer = .mov

    private let url: URL
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput
    private var startTime: CMTime?
    private var lastVideoTime: CMTime?
    private var lastAudioEnd: CMTime?
    /// 最后写入的一帧，用来在停止时补出静止的结尾。
    private var lastVideoSample: CMSampleBuffer?
    private var failureReported = false
    // 诊断：最近写入的样本和第一帧/第一块声音的格式，写入失败时一起记到日志里。
    private let log = Logger(subsystem: "io.github.hezizi.echoframe", category: "writer")
    private var recent: [String] = []
    private var loggedVideoFormat = false
    private var loggedAudioFormat = false

    /// 写入中途失败时回调一次（在追加样本的队列上），参数是错误说明。
    public var onFailure: ((String) -> Void)?

    // 仍用 macOS 27 标记为弃用的 add / expectsMediaDataInRealTime / isReadyForMoreMediaData / markAsFinished。
    // 试过换成新的 inputReceiver(for:) + appendImmediately：被拒的样本只抛错、写入器不进入失败状态，
    // 失败后收尾会一直不返回（failureIsReportedOnce 失败、finishAfterFailureKeepsWrittenPart 卡住），先不迁移。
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

    public func appendVideo(_ sample: CMSampleBuffer) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        if !loggedVideoFormat {
            loggedVideoFormat = true
            log.info("first video \(Self.describe(sample), privacy: .public)")
        }
        if startTime == nil {
            // 只在全新状态下开头；开头失败后不能再调 startWriting（AVFoundation 会抛异常）。
            guard writer.status == .unknown, writer.startWriting() else { return reportFailureIfNeeded() }
            writer.startSession(atSourceTime: pts)
            startTime = pts
        }
        guard writer.status == .writing, videoInput.isReadyForMoreMediaData else { return reportFailureIfNeeded() }
        let ok = videoInput.append(sample)
        remember("V", sample, ok)
        if ok {
            lastVideoTime = pts
            lastVideoSample = sample
        } else {
            reportFailureIfNeeded()
        }
    }

    public func appendAudio(_ sample: CMSampleBuffer) {
        if !loggedAudioFormat {
            loggedAudioFormat = true
            log.info("first audio \(Self.describe(sample), privacy: .public)")
        }
        guard let start = startTime else { return }
        guard writer.status == .writing else { return reportFailureIfNeeded() }
        guard CMSampleBufferGetPresentationTimeStamp(sample) >= start else { return }
        guard audioInput.isReadyForMoreMediaData else { return remember("A-drop", sample, false) }
        let ok = audioInput.append(sample)
        remember("A", sample, ok)
        guard ok else { return reportFailureIfNeeded() }
        var duration = CMSampleBufferGetDuration(sample)
        if !duration.isValid {
            duration = CMTime(value: CMTimeValue(CMSampleBufferGetNumSamples(sample)),
                              timescale: CMTimeScale(EncodingSettings.audioSampleRate))
        }
        let end = CMSampleBufferGetPresentationTimeStamp(sample) + duration
        lastAudioEnd = max(lastAudioEnd ?? end, end)
    }

    /// 写入中途失败后，已经落盘的分段通常仍能播放：能播放就按实际可播放时长交回，否则删掉。
    private func salvageAfterFailure() async -> MovieWriterResult? {
        let playable = try? await AVURLAsset(url: url).load(.duration).seconds
        if let playable, playable > 0 {
            return MovieWriterResult(url: url, duration: playable)
        }
        try? FileManager.default.removeItem(at: url)
        return nil
    }

    /// 结尾比最后一帧晚时，把最后一帧在结尾时刻再写一次，让播放器把静止画面显示到结尾。
    private func appendHoldFrame(at end: CMTime, after last: CMTime) async {
        guard end - last > CMTime(value: 1, timescale: CMTimeScale(EncodingSettings.frameRate)),
              let sample = lastVideoSample, writer.status == .writing else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: end, decodeTimeStamp: .invalid)
        var copy: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: sample, sampleTimingEntryCount: 1,
                                                     sampleTimingArray: &timing, sampleBufferOut: &copy) == noErr,
              let copy else { return }
        for _ in 0..<50 where !videoInput.isReadyForMoreMediaData {
            try? await Task.sleep(for: .milliseconds(10))
        }
        if videoInput.isReadyForMoreMediaData { videoInput.append(copy) }
    }

    private func remember(_ kind: String, _ sample: CMSampleBuffer, _ ok: Bool) {
        let start = startTime ?? .zero
        let pts = (CMSampleBufferGetPresentationTimeStamp(sample) - start).seconds
        let dur = CMSampleBufferGetDuration(sample).seconds
        recent.append(String(format: "%@ %.4f d=%.4f n=%d %@", kind, pts, dur, CMSampleBufferGetNumSamples(sample), ok ? "ok" : "FAIL"))
        if recent.count > 30 { recent.removeFirst() }
    }

    private static func describe(_ sample: CMSampleBuffer) -> String {
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        let dur = CMSampleBufferGetDuration(sample)
        var info = "pts=\(pts.value)/\(pts.timescale) dur=\(dur.value)/\(dur.timescale) n=\(CMSampleBufferGetNumSamples(sample))"
        if let fmt = CMSampleBufferGetFormatDescription(sample) {
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee {
                info += " asbd rate=\(asbd.mSampleRate) ch=\(asbd.mChannelsPerFrame) flags=\(asbd.mFormatFlags) bpf=\(asbd.mBytesPerFrame)"
            } else {
                let d = CMVideoFormatDescriptionGetDimensions(fmt)
                info += " video \(d.width)x\(d.height) sub=\(CMFormatDescriptionGetMediaSubType(fmt))"
            }
        }
        return info
    }

    private func logFailure(_ phase: String) {
        var chain: [String] = []
        var err = writer.error as NSError?
        while let e = err {
            chain.append("\(e.domain) \(e.code) \(e.userInfo[NSLocalizedFailureReasonErrorKey] ?? "")")
            err = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        log.error("writer failed (\(phase, privacy: .public)): \(chain.joined(separator: " <- "), privacy: .public)")
        log.error("lastVideo=\((self.lastVideoTime.map { ($0 - (self.startTime ?? .zero)).seconds } ?? -1), privacy: .public) lastAudioEnd=\((self.lastAudioEnd.map { ($0 - (self.startTime ?? .zero)).seconds } ?? -1), privacy: .public) recent:\n\(self.recent.joined(separator: "\n"), privacy: .public)")
    }

    private func reportFailureIfNeeded() {
        guard writer.status == .failed, !failureReported else { return }
        failureReported = true
        logFailure("append")
        onFailure?(writer.error?.localizedDescription ?? "写入录像文件失败")
    }

    /// 没收到过画面时删除文件并返回 nil；中途写入失败时交回已经落盘、能播放的部分。
    ///
    /// - Parameter endTime: 停止录制的时刻（与样本 PTS 同一时钟）。屏幕静止时系统不再送新帧，
    ///   传入它才能保留最后一帧之后的静止部分；会话结束于最后一帧、声音结束、endTime 三者中最晚的那个。
    public func finish(endTime: CMTime? = nil) async throws -> MovieWriterResult? {
        guard let start = startTime, let last = lastVideoTime else {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        if writer.status == .failed {
            return await salvageAfterFailure()
        }
        let end = [last, lastAudioEnd, endTime].compactMap { $0 }.max()!
        await appendHoldFrame(at: end, after: last)
        videoInput.markAsFinished()
        audioInput.markAsFinished()
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        if writer.status == .failed {
            // 失败可能在收尾时才显现；同样交回已落盘能播放的部分。
            if !failureReported { failureReported = true; logFailure("finish") }
            return await salvageAfterFailure()
        }
        return MovieWriterResult(url: url, duration: (end - start).seconds)
    }
}
