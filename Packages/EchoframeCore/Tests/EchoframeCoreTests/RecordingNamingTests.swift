import Foundation
import Testing
@testable import EchoframeCore

@Test func outputDirectoryIsShengying() {
    #expect(RecordingNaming.outputDirectory(moviesDirectory: URL(filePath: "/Users/u/Movies")).path
            == "/Users/u/Movies/声影")
}

@Test func baseNameUsesLocalTime() {
    let d = ISO8601DateFormatter().date(from: "2026-12-09T07:30:12Z")!
    #expect(RecordingNaming.baseName(for: d, timeZone: TimeZone(identifier: "Asia/Shanghai")!)
            == "Echoframe-20261209-153012")
}

@Test func uniqueFileURLKeepsFreeName() {
    let url = RecordingNaming.uniqueFileURL(in: URL(filePath: "/tmp/x"), baseName: "Echoframe-20261209-153012",
                                            pathExtension: "mp4") { _ in false }
    #expect(url.path == "/tmp/x/Echoframe-20261209-153012.mp4")
}

@Test func uniqueFileURLAddsSuffix() {
    let taken: Set<String> = ["Echoframe-20261209-153012.mp4", "Echoframe-20261209-153012-2.mp4"]
    let url = RecordingNaming.uniqueFileURL(in: URL(filePath: "/tmp/x"), baseName: "Echoframe-20261209-153012",
                                            pathExtension: "mp4") { taken.contains($0.lastPathComponent) }
    #expect(url.lastPathComponent == "Echoframe-20261209-153012-3.mp4")
}
