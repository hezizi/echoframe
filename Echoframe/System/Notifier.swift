import AppKit
import EchoframeCore
import UserNotifications

/// 发系统通知；点通知时在访达中选中录好的文件。没给通知权限时静默。
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private var hasRequestedAuthorization = false
    /// 已交给 post、还没交到系统通知中心的通知数。
    private var pending = 0
    private var waiters: [() -> Void] = []

    override init() {
        super.init()
        center.delegate = self
    }

    func post(_ message: OutcomeMessage) {
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = .default
        if let url = message.revealURL {
            content.userInfo = ["revealPath": url.path]
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        pending += 1
        let add = { [center] in
            center.add(request) { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { self.delivered() } }
            }
        }
        if hasRequestedAuthorization {
            add()
        } else {
            hasRequestedAuthorization = true
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in add() }
        }
    }

    /// 等已发出的通知都交给系统后再调用 done，最多等 timeout 秒（退出前用，免得通知丢掉）。
    func whenAllPosted(timeout: TimeInterval, _ done: @escaping () -> Void) {
        guard pending > 0 else { return done() }
        var called = false
        let once = { if !called { called = true; done() } }
        waiters.append(once)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { once() }
    }

    private func delivered() {
        pending -= 1
        guard pending == 0 else { return }
        let ready = waiters
        waiters.removeAll()
        ready.forEach { $0() }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        if let path = response.notification.request.content.userInfo["revealPath"] as? String {
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            }
        }
        completionHandler()
    }
}
