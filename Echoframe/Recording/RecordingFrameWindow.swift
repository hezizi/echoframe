import AppKit

/// 选区外侧的红色虚线框，只给人看，录制时从画面中排除。
@MainActor
final class RecordingFrameWindow {
    private static let outset: CGFloat = 4
    private let window: OverlayWindow
    let selectionGlobalRect: CGRect

    init(selectionGlobalRect rect: CGRect) {
        selectionGlobalRect = rect
        let frame = rect.insetBy(dx: -Self.outset, dy: -Self.outset)
        window = OverlayWindow(frame: frame, acceptsMouse: false)
        window.contentView = DashedBorderView(frame: CGRect(origin: .zero, size: frame.size))
    }

    var windowNumber: CGWindowID { CGWindowID(window.windowNumber) }

    func show() { window.orderFrontRegardless() }
    func close() { window.close() }
}

/// 2 pt 红色虚线（6 实 4 空），画在窗口最外圈，和选区之间留 1 pt 空隙。
private final class DashedBorderView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.setLineDash([6, 4], count: 2, phase: 0)
        NSColor.systemRed.setStroke()
        path.stroke()
    }
}
