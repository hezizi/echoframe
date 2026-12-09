import AppKit
import CoreGraphics

/// 屏幕录制权限：检查，以及没有权限时的说明窗口。
enum Permissions {
    static func hasScreenRecording() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @MainActor
    static func presentScreenRecordingPrompt() {
        // 第一次调用时系统会弹自己的权限提示；之后只返回 false。
        CGRequestScreenCaptureAccess()
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "声影需要屏幕录制权限"
        alert.informativeText = "录制画面和系统声音都需要这项权限。请在「系统设置 → 隐私与安全性 → 屏幕录制」里打开「声影」。打开后，可能需要退出并重新打开声影才会生效。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
