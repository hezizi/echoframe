import AppKit
import QuartzCore

/// 演示模式的点击标记：选区内每次按下鼠标，在按下处出现一个扩散淡出的圆圈。
/// 圆圈画在盖住选区的透明窗口里（不接收鼠标），会被一起录进视频。
@MainActor
final class ClickHighlighter {
    private static let startDiameter: CGFloat = 16
    private static let endDiameter: CGFloat = 36
    private static let lineWidth: CGFloat = 2.5
    private static let duration: CFTimeInterval = 0.4

    private let selectionRect: CGRect
    private let window: OverlayWindow
    private var monitors: [Any] = []

    init(selectionGlobalRect rect: CGRect) {
        selectionRect = rect
        window = OverlayWindow(frame: rect, acceptsMouse: false)
        let view = NSView(frame: CGRect(origin: .zero, size: rect.size))
        view.wantsLayer = true
        window.contentView = view
    }

    func start() {
        window.orderFrontRegardless()
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event.type) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event.type) }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        window.close()
    }

    private func handle(_ type: NSEvent.EventType) {
        let location = NSEvent.mouseLocation   // 全局坐标，y 向上
        guard selectionRect.contains(location) else { return }
        let point = CGPoint(x: location.x - selectionRect.minX, y: location.y - selectionRect.minY)
        ripple(at: point, color: type == .rightMouseDown ? .systemBlue : .systemYellow)
    }

    private func ripple(at point: CGPoint, color: NSColor) {
        guard let host = window.contentView?.layer else { return }
        func circle(_ d: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -d / 2, y: -d / 2, width: d, height: d), transform: nil) }

        let ring = CAShapeLayer()
        ring.contentsScale = window.backingScaleFactor   // Retina 上按实际像素绘制，录进视频不发虚
        ring.position = point
        ring.path = circle(Self.endDiameter)
        ring.lineWidth = Self.lineWidth
        ring.strokeColor = color.cgColor
        ring.fillColor = color.withAlphaComponent(0.25).cgColor
        ring.opacity = 0
        host.addSublayer(ring)

        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = circle(Self.startDiameter)
        grow.toValue = circle(Self.endDiameter)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = Self.duration
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)

        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        ring.add(group, forKey: "ripple")
        CATransaction.commit()
    }
}
