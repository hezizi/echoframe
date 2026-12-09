import Foundation

/// 一条系统通知的内容；revealURL 不为空时，点通知在访达中选中它。
public struct OutcomeMessage: Equatable, Sendable {
    public var title: String
    public var body: String
    public var revealURL: URL?

    public init(title: String, body: String, revealURL: URL?) {
        self.title = title
        self.body = body
        self.revealURL = revealURL
    }
}

/// 声影的全部通知文案。
public enum OutcomeMessages {
    public static func forOutcome(_ outcome: RecordingOutcome) -> OutcomeMessage {
        guard let url = outcome.fileURL else {
            return OutcomeMessage(title: "声影 · 没有录到画面", body: "这次录制没有生成文件。", revealURL: nil)
        }
        let name = url.lastPathComponent
        let duration = DurationText.spoken(outcome.duration)
        let saved = "已保存 \(name)（\(duration)）"
        switch outcome.reason {
        case .user, .quitting:
            return OutcomeMessage(title: "声影 · 已保存（\(duration)）", body: name, revealURL: url)
        case .diskFull:
            return OutcomeMessage(title: "声影 · 磁盘空间不足，已停止录制", body: saved, revealURL: url)
        case .displayChanged:
            return OutcomeMessage(title: "声影 · 屏幕设置有变化，已停止录制", body: saved, revealURL: url)
        case .sleepOrLock:
            return OutcomeMessage(title: "声影 · 屏幕锁定或睡眠，已停止录制", body: saved, revealURL: url)
        case .captureError(let detail):
            return OutcomeMessage(title: "声影 · 录制出错，已停止", body: "\(saved)\n\(detail)", revealURL: url)
        }
    }

    public static let diskFullBeforeStart = OutcomeMessage(
        title: "声影 · 磁盘空间不足", body: "剩余空间不到 1 GB，没有开始录制。", revealURL: nil)

    public static func startFailed(_ detail: String) -> OutcomeMessage {
        OutcomeMessage(title: "声影 · 无法开始录制", body: detail, revealURL: nil)
    }

    public static let hotKeyUnavailable = OutcomeMessage(
        title: "声影 · 快捷键 ⌥⌘R 被占用", body: "可以从菜单栏图标开始录制。", revealURL: nil)
}
