import AVFoundation
import Foundation
import Testing
@testable import EchoframeCore

/// swift test 产物目录（CrashProbe 可执行文件也在这里）。
private var productsDirectory: URL {
    Bundle(for: BundleLocator.self).bundleURL.deletingLastPathComponent()
}

private final class BundleLocator {}

/// 录到第 12 秒被 SIGKILL 杀掉后，已写入的部分（每 5 秒落盘）仍能播放。
@Test(.timeLimit(.minutes(1)), arguments: [MovieWriter.recordingContainer])
func fragmentsSurviveKill(_ container: MovieContainer) async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appending(path: "probe.\(container.rawValue)")

    let process = Process()
    process.executableURL = productsDirectory.appending(path: "CrashProbe")
    process.arguments = [url.path, container.rawValue]
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        process.terminationHandler = { _ in done.resume() }
        try! process.run()
    }
    #expect(process.terminationReason == .uncaughtSignal)

    let asset = AVURLAsset(url: url)
    let duration = try await asset.load(.duration).seconds
    print("CrashRecovery \(container.rawValue): duration after kill = \(duration)")
    #expect(duration >= 7.0)
    #expect(try await readsAllVideoSamples(asset))
}
