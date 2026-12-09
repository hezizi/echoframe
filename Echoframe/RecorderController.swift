import AppKit
import EchoframeCore
import os

/// 把快捷键、菜单、系统事件交给状态机，并执行它返回的动作。
@MainActor
final class RecorderController {
    private var machine = RecorderStateMachine()
    private let statusItem: StatusItemController
    private let notifier: Notifier
    private let preferences: Preferences
    private let log = Logger(subsystem: "local.echoframe.app", category: "recorder")
    /// applicationShouldTerminate 返回了 .terminateLater，等收尾完成后再回复。
    private var terminationPending = false
    private lazy var selectionOverlay = SelectionOverlayController(
        onConfirm: { [weak self] in self?.send(.selectionConfirmed($0)) },
        onCancel: { [weak self] in self?.send(.selectionCancelled) }
    )

    init(statusItem: StatusItemController, notifier: Notifier, preferences: Preferences) {
        self.statusItem = statusItem
        self.notifier = notifier
        self.preferences = preferences
    }

    var outputDirectory: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        return RecordingNaming.outputDirectory(moviesDirectory: movies)
    }

    func toggle() {
        let free = DiskSpace.availableBytes(at: outputDirectory)
        send(.toggle(hasPermission: Permissions.hasScreenRecording(),
                     hasDiskSpace: DiskPolicy.hasEnoughSpace(availableBytes: free)))
    }

    func send(_ event: RecorderEvent) {
        let actions = machine.handle(event)
        log.info("event \(String(describing: event), privacy: .public) -> \(String(describing: actions), privacy: .public)")
        actions.forEach(perform)
    }

    /// 由 applicationShouldTerminate 调用。
    func handleQuit() -> NSApplication.TerminateReply {
        let actions = machine.handle(.quitRequested)
        log.info("quit -> \(String(describing: actions), privacy: .public)")
        if actions.contains(.terminateApp) {
            actions.filter { $0 != .terminateApp }.forEach(perform)
            return .terminateNow
        }
        if actions.isEmpty {
            // 正在收尾（保存上一段录像），稍后再退出即可。
            return .terminateCancel
        }
        terminationPending = true
        actions.forEach(perform)
        return .terminateLater
    }

    private func perform(_ action: RecorderAction) {
        switch action {
        case .showPermissionPrompt:
            Permissions.presentScreenRecordingPrompt()
        case .notify(let message):
            notifier.post(message)
        case .terminateApp:
            if terminationPending {
                NSApp.reply(toApplicationShouldTerminate: true)
            } else {
                NSApp.terminate(nil)
            }
        case .showSelection:
            selectionOverlay.show()
        case .hideSelection:
            selectionOverlay.hide()
        case .startRecording, .stopRecording:
            log.info("TODO \(String(describing: action), privacy: .public)")
        }
    }
}
