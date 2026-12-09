import AppKit
import EchoframeCore

/// 菜单栏图标：平时是单色模板图；录制中取景角跟随菜单栏文字颜色，圆点和声波为红色。
enum StatusIconImage {
    private static let size = NSSize(width: EchoIcon.designSize, height: EchoIcon.designSize)

    static func idle() -> NSImage {
        let image = NSImage(size: size, flipped: true) { rect in
            draw(in: rect, frame: .black, accent: .black)
        }
        image.isTemplate = true
        return image
    }

    static func recording() -> NSImage {
        // 绘制时才解析 labelColor，所以浅色、深色菜单栏下取景角都清楚。
        let image = NSImage(size: size, flipped: true) { rect in
            draw(in: rect, frame: .labelColor, accent: .systemRed)
        }
        image.isTemplate = false
        return image
    }

    private static func draw(in rect: NSRect, frame: NSColor, accent: NSColor) -> Bool {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        EchoIcon.draw(in: ctx, rect: rect, yAxisDown: true, frameColor: frame.cgColor, accentColor: accent.cgColor)
        return true
    }
}
