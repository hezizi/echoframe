import Foundation

/// 录制为什么停下。
public enum StopReason: Equatable, Sendable {
    case user, quitting, diskFull, displayChanged, sleepOrLock
    case captureError(String)
}

/// 一次录制的结果：文件（没录到画面时为 nil）、时长、停止原因。
public struct RecordingOutcome: Equatable, Sendable {
    public var fileURL: URL?
    public var duration: TimeInterval
    public var reason: StopReason

    public init(fileURL: URL?, duration: TimeInterval, reason: StopReason) {
        self.fileURL = fileURL
        self.duration = duration
        self.reason = reason
    }
}
