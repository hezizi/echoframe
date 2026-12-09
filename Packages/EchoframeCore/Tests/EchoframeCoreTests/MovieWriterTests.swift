import AVFoundation
import Foundation
import Testing
@testable import EchoframeCore
import EchoframeTestSupport

private func tempURL(_ ext: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appending(path: "test.\(ext)")
}

/// 按时间顺序交错追加：视频 60 帧/秒覆盖 [videoFrom, videoTo)，音频每块 1024 帧覆盖 [audioFrom, audioTo)。
/// 按真实时间节奏送样本，和屏幕录制实际交付的节奏一致（实时模式下送得太快，编码器会丢样本）。
private func feed(_ w: MovieWriter, width: Int = 320, height: Int = 240,
                  video: Range<Double>?, audio: Range<Double>?, videoHasDuration: Bool = true) {
    var events: [(Double, Bool)] = []
    if let v = video {
        var t = v.lowerBound
        while t < v.upperBound - 1e-9 { events.append((t, true)); t += 1.0 / 60 }
    }
    if let a = audio {
        var t = a.lowerBound
        while t < a.upperBound - 1e-9 { events.append((t, false)); t += 1024.0 / 48_000 }
    }
    let sorted = events.sorted(by: { $0.0 < $1.0 })
    let origin = Date().timeIntervalSinceReferenceDate - (sorted.first?.0 ?? 0)
    for (t, isVideo) in sorted {
        let wait = origin + t - Date().timeIntervalSinceReferenceDate
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        if isVideo { w.appendVideo(makeVideoSample(width: width, height: height, seconds: t, withDuration: videoHasDuration)) }
        else { w.appendAudio(makeAudioSample(seconds: t, frameCount: 1024)) }
    }
}

func readsAllVideoSamples(_ asset: AVURLAsset) async throws -> Bool {
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    reader.startReading()
    while output.copyNextSampleBuffer() != nil {}
    return reader.status == .completed
}

@Test func writesVideoAndAudioTracks() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    feed(w, video: 0..<2, audio: 0..<2)
    let result = try #require(try await w.finish())
    #expect(abs(result.duration - 2.0) <= 0.05)

    let asset = AVURLAsset(url: url)
    let videoTracks = try await asset.loadTracks(withMediaType: .video)
    let audioTracks = try await asset.loadTracks(withMediaType: .audio)
    #expect(videoTracks.count == 1)
    #expect(audioTracks.count == 1)
    #expect(try await videoTracks[0].load(.naturalSize) == CGSize(width: 320, height: 240))
    #expect(abs(try await asset.load(.duration).seconds - 2.0) <= 0.05)
}

@Test func dropsAudioBeforeFirstVideo() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    feed(w, video: 1..<2, audio: 0..<2)
    _ = try await w.finish()

    let asset = AVURLAsset(url: url)
    #expect(abs(try await asset.load(.duration).seconds - 1.0) <= 0.05)
    let audio = try #require(try await asset.loadTracks(withMediaType: .audio).first)
    let range = try await audio.load(.timeRange)
    #expect(range.start.seconds >= 0)
    #expect(range.duration.seconds <= 1.05)
}

@Test func noVideoMeansNoFile() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    feed(w, video: nil, audio: 0..<1)
    let result = try await w.finish()
    #expect(result == nil)
    #expect(FileManager.default.fileExists(atPath: url.path) == false)
}

@Test func videoOnlyIsPlayable() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    feed(w, video: 0..<1, audio: nil)
    _ = try await w.finish()

    let asset = AVURLAsset(url: url)
    #expect(abs(try await asset.load(.duration).seconds - 1.0) <= 0.05)
    #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
    #expect(try await readsAllVideoSamples(asset))
}

/// 写入中途失败（这里用时间倒退的画面触发）时，onFailure 恰好回调一次。
@Test func failureIsReportedOnce() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    var reports: [String] = []
    w.onFailure = { reports.append($0) }
    feed(w, video: 0..<0.5, audio: nil)
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 0.1))   // 时间倒退
    feed(w, video: 0.5..<1.0, audio: 0.5..<1.0)
    #expect(reports.count == 1)
}

/// 写入器根本开不了头（目标目录在第一帧前被删）时，不崩溃、只报告一次失败、不留文件。
@Test func startWritingFailureIsReportedNotCrash() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    var reports: [String] = []
    w.onFailure = { reports.append($0) }
    try FileManager.default.removeItem(at: url.deletingLastPathComponent())
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 0))
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 1.0 / 60))
    w.appendAudio(makeAudioSample(seconds: 0.01, frameCount: 1024))
    #expect(reports.count == 1)
    #expect(try await w.finish() == nil)
}

/// 画面静止时没有新帧：停止时刻之前的静止部分也要保留，时长按停止时刻算。
@Test func staticScreenKeepsTail() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 0))
    let result = try #require(try await w.finish(endTime: CMTime(seconds: 3, preferredTimescale: 600)))
    #expect(abs(result.duration - 3.0) <= 0.05)
    #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 3.0) <= 0.1)
}

/// 最后一帧之后声音还在继续：时长算到声音结束。
@Test func audioAfterLastFrameKeepsTail() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 0))
    feed(w, video: nil, audio: 0..<2)
    let result = try #require(try await w.finish())
    #expect(abs(result.duration - 2.0) <= 0.05)
}

/// 录到一半写入失败：已经落盘的部分（每 5 秒一段）要作为结果交回，而不是报"没有文件"。
@Test(.timeLimit(.minutes(1))) func finishAfterFailureKeepsWrittenPart() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    feed(w, video: 0..<5.5, audio: 0..<5.5)
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 0.1))   // 时间倒退 → 写入器失败
    let result = try #require(try await w.finish())
    #expect(result.url == url)
    #expect(FileManager.default.fileExists(atPath: url.path))
    let duration = try await AVURLAsset(url: url).load(.duration).seconds
    print("finishAfterFailure: playable duration = \(duration)")
    #expect(duration >= 4.9)
}

/// 全程没有声音、录制超过一个落盘间隔（5 秒）：不能写入失败，整段都要保留。
@Test(.timeLimit(.minutes(1))) func silentRecordingSurvivesFragments() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    var reports: [String] = []
    w.onFailure = { reports.append($0) }
    feed(w, video: 0..<11, audio: nil)
    let result = try #require(try await w.finish())
    #expect(reports.isEmpty)
    #expect(abs(result.duration - 11.0) <= 0.1)
    #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 11.0) <= 0.1)
}

/// 画面在第 1 秒后静止（系统不再送帧），声音一直在：跨过两个落盘间隔也不能失败，整段都要保留。
@Test(.timeLimit(.minutes(1))) func stillScreenWithSoundSurvivesFragments() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    var reports: [String] = []
    w.onFailure = { reports.append($0) }
    feed(w, video: 0..<1, audio: 0..<11)
    let result = try #require(try await w.finish())
    #expect(reports.isEmpty)
    #expect(abs(result.duration - 11.0) <= 0.1)
    #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 11.0) <= 0.1)
}

/// 真实录屏的画面不带时长。画面在第 1 秒后静止、声音继续，跨过两个落盘间隔：不能失败，时长要对。
@Test(.timeLimit(.minutes(1))) func stillScreenFramesWithoutDurationSurviveFragments() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    var reports: [String] = []
    w.onFailure = { reports.append($0) }
    feed(w, video: 0..<1, audio: 0..<11, videoHasDuration: false)
    let result = try #require(try await w.finish(endTime: CMTime(seconds: 11, preferredTimescale: 600)))
    #expect(reports.isEmpty)
    #expect(abs(result.duration - 11.0) <= 0.1)
    #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 11.0) <= 0.1)
}

/// 同上，但全程没有声音。
@Test(.timeLimit(.minutes(1))) func silentStillScreenFramesWithoutDurationSurviveFragments() async throws {
    let url = try tempURL("mp4")
    let w = try MovieWriter(url: url, container: .mp4, width: 320, height: 240)
    var reports: [String] = []
    w.onFailure = { reports.append($0) }
    feed(w, video: 0..<1, audio: nil, videoHasDuration: false)
    Thread.sleep(forTimeInterval: 10)   // 画面静止 10 秒
    let result = try #require(try await w.finish(endTime: CMTime(seconds: 11, preferredTimescale: 600)))
    #expect(reports.isEmpty)
    #expect(abs(result.duration - 11.0) <= 0.1)
    #expect(abs(try await AVURLAsset(url: url).load(.duration).seconds - 11.0) <= 0.1)
}
