import AVFoundation
import Foundation
import Testing
@testable import EchoframeCore
import EchoframeTestSupport

@Test func remuxProducesPlayableMP4() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let mov = dir.appending(path: "a.mov"), mp4 = dir.appending(path: "a.mp4")
    let w = try MovieWriter(url: mov, container: .mov, width: 320, height: 240)
    w.appendVideo(makeVideoSample(width: 320, height: 240, seconds: 0))
    for i in 0..<48 { w.appendAudio(makeAudioSample(seconds: Double(i) * 1024 / 48_000, frameCount: 1024)) }
    _ = try await w.finish(endTime: CMTime(seconds: 1, preferredTimescale: 600))

    try await Remuxer.remuxToMP4(from: mov, to: mp4)

    #expect(FileManager.default.fileExists(atPath: mp4.path))
    #expect(!FileManager.default.fileExists(atPath: mov.path))
    let asset = AVURLAsset(url: mp4)
    #expect(abs(try await asset.load(.duration).seconds - 1.0) <= 0.05)
    #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
    #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
}

@Test func recordingUsesFragmentedMOV() {
    #expect(MovieWriter.recordingContainer == .mov)
}
