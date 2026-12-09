import AppKit
import EchoframeCore

/// 每块屏幕盖一层框选遮罩；在一块屏幕上开始拖时清掉其他屏幕上的选区。
@MainActor
final class SelectionOverlayController {
    private let onConfirm: (Selection) -> Void
    private let onCancel: () -> Void
    private var overlays: [(screen: NSScreen, window: OverlayWindow, view: SelectionView)] = []
    /// 框选前在前台的应用（游戏、浏览器），框选结束后把焦点还给它。
    private var previousApp: NSRunningApplication?

    init(onConfirm: @escaping (Selection) -> Void, onCancel: @escaping () -> Void) {
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    func show() {
        hide()
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front == .current ? nil : front
        for screen in NSScreen.screens {
            let window = OverlayWindow(frame: screen.frame, acceptsMouse: true)
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.scale = screen.backingScaleFactor
            view.onBeginDrag = { [weak self, weak view] in self?.clearSelections(except: view) }
            view.onCancel = { [weak self] in self?.onCancel() }
            view.onConfirm = { [weak self] rect in self?.confirm(rect, on: screen) }
            window.contentView = view
            window.orderFrontRegardless()
            overlays.append((screen, window, view))
        }
        NSApp.activate()
        let mouse = NSEvent.mouseLocation
        let target = overlays.first { $0.screen.frame.contains(mouse) } ?? overlays.first
        target?.window.makeKey()
        target?.window.makeFirstResponder(target?.view)
    }

    func hide() {
        overlays.forEach { $0.window.close() }
        overlays.removeAll()
        previousApp?.activate()
        previousApp = nil
    }

    private func clearSelections(except keep: SelectionView?) {
        for overlay in overlays where overlay.view !== keep {
            overlay.view.clearSelection()
        }
    }

    private func confirm(_ rect: CGRect, on screen: NSScreen) {
        let scale = screen.backingScaleFactor
        onConfirm(Selection(displayID: screen.displayID,
                            rectInDisplay: CaptureGeometry.pixelAligned(
                                rect, scale: scale, within: CGRect(origin: .zero, size: screen.frame.size)),
                            screenFrame: screen.frame,
                            scale: scale))
    }
}
