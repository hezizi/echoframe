import CoreGraphics

/// 一次确认的选区。
public struct Selection: Equatable, Sendable {
    public var displayID: UInt32
    /// 显示器内坐标（点，原点左上），已对齐像素。
    public var rectInDisplay: CGRect
    /// 开始录制时该屏的全局 frame，用来检测屏幕设置是否变化。
    public var screenFrame: CGRect
    public var scale: CGFloat

    public init(displayID: UInt32, rectInDisplay: CGRect, screenFrame: CGRect, scale: CGFloat) {
        self.displayID = displayID
        self.rectInDisplay = rectInDisplay
        self.screenFrame = screenFrame
        self.scale = scale
    }
}

public enum RecorderState: Equatable, Sendable {
    case idle, selecting
    case recording(Selection)
    case finishing(StopReason)
}

public enum RecorderEvent: Equatable, Sendable {
    /// ⌥⌘R 或菜单里的开始/停止。
    case toggle(hasPermission: Bool, hasDiskSpace: Bool)
    case selectionConfirmed(Selection)
    case selectionCancelled
    case stopRequested(StopReason)
    case recordingStartFailed(String)
    case finished(RecordingOutcome)
    case quitRequested
}

public enum RecorderAction: Equatable, Sendable {
    case showPermissionPrompt, showSelection, hideSelection
    case startRecording(Selection)
    case stopRecording(StopReason)
    case notify(OutcomeMessage)
    case terminateApp
}

/// 声影的录制流程：空闲 → 框选中 → 录制中 → 收尾 → 空闲。
/// 所有入口只发事件；返回要执行的动作，由 App 执行。表里没有的组合一律忽略。
public struct RecorderStateMachine: Sendable {
    public private(set) var state: RecorderState = .idle
    /// 保存途中收到了退出请求（比如关机）：保存完再退出。
    private var quitAfterFinishing = false

    public init() {}

    public mutating func handle(_ event: RecorderEvent) -> [RecorderAction] {
        switch (state, event) {
        case (.idle, .toggle(let hasPermission, let hasDiskSpace)):
            guard hasPermission else { return [.showPermissionPrompt] }
            guard hasDiskSpace else { return [.notify(OutcomeMessages.diskFullBeforeStart)] }
            state = .selecting
            return [.showSelection]
        case (.idle, .quitRequested):
            return [.terminateApp]

        case (.selecting, .toggle), (.selecting, .selectionCancelled):
            state = .idle
            return [.hideSelection]
        case (.selecting, .selectionConfirmed(let selection)):
            state = .recording(selection)
            return [.hideSelection, .startRecording(selection)]
        case (.selecting, .quitRequested):
            state = .idle
            return [.hideSelection, .terminateApp]

        case (.recording, .toggle):
            state = .finishing(.user)
            return [.stopRecording(.user)]
        case (.recording, .stopRequested(let reason)):
            state = .finishing(reason)
            return [.stopRecording(reason)]
        case (.recording, .quitRequested):
            state = .finishing(.quitting)
            return [.stopRecording(.quitting)]
        case (.recording, .recordingStartFailed(let detail)):
            state = .idle
            return [.notify(OutcomeMessages.startFailed(detail))]

        case (.finishing, .quitRequested):
            quitAfterFinishing = true
            return []
        case (.finishing(let reason), .finished(let outcome)):
            state = .idle
            let quit = reason == .quitting || quitAfterFinishing
            quitAfterFinishing = false
            let notify = RecorderAction.notify(OutcomeMessages.forOutcome(outcome))
            return quit ? [notify, .terminateApp] : [notify]

        default:
            return []
        }
    }
}
