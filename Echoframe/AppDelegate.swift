import AppKit
import EchoframeCore

@main
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: RecorderController!
    private var statusItem: StatusItemController!
    private var hotKey: HotKey?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Permissions.noteIfAlreadyGranted()
        Permissions.requestIfRelaunched()
        let preferences = Preferences()
        let notifier = Notifier()
        statusItem = StatusItemController(
            preferences: preferences,
            onToggle: { [weak self] in self?.controller.toggle() },
            onQuit: { NSApp.terminate(nil) }, // 退出逻辑全部走 applicationShouldTerminate
            onMessage: { notifier.post($0) }
        )
        controller = RecorderController(statusItem: statusItem, notifier: notifier, preferences: preferences)
        hotKey = HotKey { [weak self] in self?.controller.toggle() }
        if hotKey == nil {
            notifier.post(OutcomeMessages.hotKeyUnavailable)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        controller?.handleQuit() ?? .terminateNow
    }
}
