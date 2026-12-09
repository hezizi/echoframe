import AppKit
import EchoframeCore

/// 菜单栏图标、录制时长和菜单。
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem()
    private let demoItem = NSMenuItem(title: "演示模式", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "登录时打开", action: nil, keyEquivalent: "")
    private let preferences: Preferences
    private let onToggle: () -> Void
    private let onQuit: () -> Void
    private let onMessage: (OutcomeMessage) -> Void
    private var isRecording = false
    private let idleImage = StatusIconImage.idle()
    private let recordingImage = StatusIconImage.recording()

    init(preferences: Preferences, onToggle: @escaping () -> Void, onQuit: @escaping () -> Void,
         onMessage: @escaping (OutcomeMessage) -> Void) {
        self.preferences = preferences
        self.onToggle = onToggle
        self.onQuit = onQuit
        self.onMessage = onMessage
        super.init()
        buildMenu()
        statusItem.button?.imagePosition = .imageLeading
        showIdle()
    }

    func showIdle() {
        isRecording = false
        toggleItem.title = "开始录制…"
        demoItem.isEnabled = true
        guard let button = statusItem.button else { return }
        button.image = idleImage
        button.title = ""
    }

    func showRecording(elapsed: TimeInterval) {
        guard let button = statusItem.button else { return }
        if !isRecording {
            isRecording = true
            toggleItem.title = "停止录制"
            demoItem.isEnabled = false
            button.image = recordingImage
        }
        button.attributedTitle = NSAttributedString(
            string: " " + DurationText.clock(elapsed),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .regular)]
        )
    }

    // MARK: - 菜单

    private func buildMenu() {
        menu.autoenablesItems = false
        menu.delegate = self

        toggleItem.keyEquivalent = "r"
        toggleItem.keyEquivalentModifierMask = [.option, .command]
        toggleItem.target = self
        toggleItem.action = #selector(toggleChosen)
        demoItem.target = self
        demoItem.action = #selector(demoChosen)
        loginItem.target = self
        loginItem.action = #selector(loginChosen)
        let folderItem = NSMenuItem(title: "打开「影片/声影」文件夹", action: #selector(folderChosen), keyEquivalent: "")
        folderItem.target = self
        let quitItem = NSMenuItem(title: "退出声影", action: #selector(quitChosen), keyEquivalent: "q")
        quitItem.target = self

        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(demoItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(folderItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        demoItem.state = preferences.demoMode ? .on : .off
        loginItem.state = LoginItem.isEnabled ? .on : .off
    }

    @objc private func toggleChosen() { onToggle() }

    @objc private func demoChosen() {
        preferences.demoMode.toggle()
    }

    @objc private func loginChosen() {
        do {
            try LoginItem.setEnabled(!LoginItem.isEnabled)
        } catch {
            onMessage(OutcomeMessages.loginItemFailed(error.localizedDescription))
            return
        }
        if LoginItem.needsApproval {
            onMessage(OutcomeMessages.loginItemNeedsApproval)
            LoginItem.openSystemSettings()
        }
    }

    @objc private func folderChosen() {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let dir = RecordingNaming.outputDirectory(moviesDirectory: movies)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func quitChosen() { onQuit() }
}
