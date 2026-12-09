import AppKit
import CoreMedia
import EchoframeCore
import os

/// 把快捷键、菜单、系统事件交给状态机，并执行它返回的动作。
@MainActor
final class RecorderController {
    private var machine = RecorderStateMachine()
    private let statusItem: StatusItemController
    private let notifier: Notifier
    private let preferences: Preferences
    private let log = Logger(subsystem: "io.github.hezizi.echoframe", category: "recorder")
    /// applicationShouldTerminate 返回了 .terminateLater，等收尾完成后再回复。
    private var terminationPending = false
    private var writer: MovieWriter?
    /// 最终交给用户的 .mp4（录制时写同名 .mov，停止后转换）。
    private var finalURL: URL?
    private var capture: CaptureSession?
    private var frameWindow: RecordingFrameWindow?
    private var clickHighlighter: ClickHighlighter?
    private var diskTimer: Timer?
    private let systemEvents = SystemEvents()
    private var elapsedTimer: Timer?
    private var startTask: Task<Void, Never>?
    /// 开始失败的原因；停止请求已在等待时，用它代替"没有录到画面"。
    private var startFailure: String?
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
            // 正在保存录像：等保存完、状态机发出 terminateApp 后再回复。
            // 不取消退出，否则关机或注销会被声影打断。
            terminationPending = true
            return .terminateLater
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
            // 「已保存」通知是异步交给系统的，先等它送出去（最多 1 秒）再退出，免得丢掉。
            notifier.whenAllPosted(timeout: 1) { [terminationPending] in
                if terminationPending {
                    NSApp.reply(toApplicationShouldTerminate: true)
                } else {
                    NSApp.terminate(nil)
                }
            }
        case .showSelection:
            selectionOverlay.show()
        case .hideSelection:
            selectionOverlay.hide()
        case .startRecording(let selection):
            startTask = Task { await startRecording(selection) }
        case .stopRecording(let reason):
            Task { await stopRecording(reason) }
        }
    }

    // MARK: - 录制

    private func startRecording(_ selection: Selection) async {
        startFailure = nil
        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            let container = MovieWriter.recordingContainer
            let exists = { (u: URL) in FileManager.default.fileExists(atPath: u.path) }
            let mp4 = RecordingNaming.uniqueFileURL(
                in: outputDirectory,
                baseName: RecordingNaming.baseName(for: Date(), timeZone: .current),
                pathExtension: "mp4"
            ) { exists($0) || exists($0.deletingPathExtension().appendingPathExtension(container.rawValue)) }
            let url = mp4.deletingPathExtension().appendingPathExtension(container.rawValue)
            finalURL = mp4
            let size = CaptureGeometry.outputPixelSize(for: selection.rectInDisplay, scale: selection.scale)
            let writer = try MovieWriter(url: url, container: container, width: size.width, height: size.height)
            writer.onFailure = { [weak self] message in
                Task { @MainActor in self?.send(.stopRequested(.captureError(message))) }
            }

            let globalRect = CaptureGeometry.globalRect(fromDisplayLocal: selection.rectInDisplay,
                                                        screenFrame: selection.screenFrame)
            // 整屏录制时红框只会画在屏幕外，不建这个窗口，免得在全屏游戏上多盖一层透明窗口。
            let frame = CaptureGeometry.coversWholeDisplay(selection.rectInDisplay,
                                                           displaySize: selection.screenFrame.size)
                ? nil : RecordingFrameWindow(selectionGlobalRect: globalRect)
            frame?.show()
            if preferences.demoMode {
                // 圆圈窗口不放进排除列表：它必须被录进视频。
                let highlighter = ClickHighlighter(selectionGlobalRect: globalRect)
                highlighter.start()
                clickHighlighter = highlighter
            }
            let capture = CaptureSession(
                selection: selection, showsCursor: preferences.demoMode,
                excludedWindowNumbers: frame.map { [$0.windowNumber] } ?? [], writer: writer,
                onError: { [weak self] in self?.send(.stopRequested(.captureError($0))) }
            )
            self.writer = writer
            self.frameWindow = frame
            self.capture = capture
            try await capture.start()
            startElapsedTimer()
            startWatching(selection)
        } catch {
            log.error("start failed: \(error.localizedDescription, privacy: .public)")
            clickHighlighter?.stop()
            clickHighlighter = nil
            frameWindow?.close()
            frameWindow = nil
            capture = nil
            writer = nil
            startFailure = error.localizedDescription
            send(.recordingStartFailed(error.localizedDescription))
        }
    }

    private func stopRecording(_ reason: StopReason) async {
        await startTask?.value   // 开始还没完成时先等它
        startTask = nil
        // ScreenCaptureKit 的样本时间戳用主机时钟；屏幕静止时没有新帧，用停止时刻保住结尾。
        let stopTime = CMClockGetTime(CMClockGetHostTimeClock())
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        diskTimer?.invalidate()
        diskTimer = nil
        systemEvents.stop()
        await capture?.stop()
        capture = nil
        clickHighlighter?.stop()
        clickHighlighter = nil
        frameWindow?.close()
        frameWindow = nil

        var outcome = RecordingOutcome(fileURL: nil, duration: 0,
                                       reason: startFailure.map { .captureError($0) } ?? reason)
        startFailure = nil
        if let writer {
            do {
                if let result = try await writer.finish(endTime: stopTime) {
                    outcome.fileURL = await deliverable(from: result.url)
                    outcome.duration = result.duration
                }
            } catch {
                log.error("finish failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        writer = nil
        finalURL = nil
        statusItem.showIdle()
        send(.finished(outcome))
    }

    /// 录制期间：屏幕设置变化、睡眠锁屏、磁盘不足时自动停止并保存。
    private func startWatching(_ selection: Selection) {
        systemEvents.onScreenParametersChanged = { [weak self] in
            let screen = NSScreen.screens.first { $0.displayID == selection.displayID }
            if screen == nil || screen?.frame != selection.screenFrame || screen?.backingScaleFactor != selection.scale {
                self?.send(.stopRequested(.displayChanged))
            }
        }
        systemEvents.onSleepOrLock = { [weak self] in self?.send(.stopRequested(.sleepOrLock)) }
        systemEvents.start()

        let timer = Timer(timeInterval: DiskPolicy.checkInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let free = DiskSpace.availableBytes(at: self.outputDirectory)
                if !DiskPolicy.hasEnoughSpace(availableBytes: free) {
                    self.send(.stopRequested(.diskFull))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        diskTimer = timer
    }

    /// 录制写的是 .mov 时转成 .mp4；转换失败就把能播放的 .mov 交给用户。
    private func deliverable(from recorded: URL) async -> URL {
        guard let finalURL, recorded != finalURL else { return recorded }
        do {
            try await Remuxer.remuxToMP4(from: recorded, to: finalURL)
            return finalURL
        } catch {
            log.error("remux failed: \(error.localizedDescription, privacy: .public)")
            return recorded
        }
    }

    private func startElapsedTimer() {
        let startedAt = Date()
        statusItem.showRecording(elapsed: 0)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.statusItem.showRecording(elapsed: Date().timeIntervalSince(startedAt))
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        elapsedTimer = timer
    }
}
