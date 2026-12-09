import AppKit

/// 录制期间要关注的系统事件：显示器配置变化、睡眠、锁屏。
@MainActor
final class SystemEvents {
    var onScreenParametersChanged: (() -> Void)?
    var onSleepOrLock: (() -> Void)?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    func start() {
        stop()
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.onScreenParametersChanged?()
        }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observe(workspace, name) { [weak self] in self?.onSleepOrLock?() }
        }
        observe(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked")) { [weak self] in
            self?.onSleepOrLock?()
        }
    }

    func stop() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers.removeAll()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @MainActor () -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        observers.append((center, token))
    }
}
