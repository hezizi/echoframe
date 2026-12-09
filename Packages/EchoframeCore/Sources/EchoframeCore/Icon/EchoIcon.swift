import CoreGraphics
import Foundation

/// 声影图标：四个圆角取景角，中间一个圆点向右发出两道声波。
/// 设计稿 18×18，y 向下（与设计文档 4.1 的 SVG 一致）。
public enum EchoIcon {
    public static let designSize: CGFloat = 18

    /// - Parameters:
    ///   - yAxisDown: 目标坐标系 y 是否向下（翻转的 NSImage 为 true，普通 CGContext 为 false）。
    ///   - frameColor: 取景角颜色。
    ///   - accentColor: 圆点和声波颜色（第二道声波 55% 不透明）。
    public static func draw(in ctx: CGContext, rect: CGRect, yAxisDown: Bool,
                            frameColor: CGColor, accentColor: CGColor) {
        let s = rect.width / designSize
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if yAxisDown {
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.scaleBy(x: s, y: s)
        } else {
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: s, y: -s)
        }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.addPath(cornersPath)
        ctx.setStrokeColor(frameColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()

        ctx.setFillColor(accentColor)
        ctx.fillEllipse(in: CGRect(x: 6.6 - 1.7, y: 9 - 1.7, width: 3.4, height: 3.4))

        ctx.setStrokeColor(accentColor)
        ctx.setLineWidth(1.4)
        ctx.addPath(wave(from: CGPoint(x: 9.6, y: 6.4), to: CGPoint(x: 9.6, y: 11.6), radius: 3.6))
        ctx.strokePath()
        ctx.setAlpha(0.55)
        ctx.addPath(wave(from: CGPoint(x: 11.9, y: 4.6), to: CGPoint(x: 11.9, y: 13.4), radius: 6.2))
        ctx.strokePath()
    }

    /// M2 6V3.2Q2 2 3.2 2H6 M12 2h2.8Q16 2 16 3.2V6 M16 12v2.8q0 1.2-1.2 1.2H12 M6 16H3.2Q2 16 2 14.8V12
    private static let cornersPath: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 2, y: 6)); p.addLine(to: CGPoint(x: 2, y: 3.2))
        p.addQuadCurve(to: CGPoint(x: 3.2, y: 2), control: CGPoint(x: 2, y: 2)); p.addLine(to: CGPoint(x: 6, y: 2))
        p.move(to: CGPoint(x: 12, y: 2)); p.addLine(to: CGPoint(x: 14.8, y: 2))
        p.addQuadCurve(to: CGPoint(x: 16, y: 3.2), control: CGPoint(x: 16, y: 2)); p.addLine(to: CGPoint(x: 16, y: 6))
        p.move(to: CGPoint(x: 16, y: 12)); p.addLine(to: CGPoint(x: 16, y: 14.8))
        p.addQuadCurve(to: CGPoint(x: 14.8, y: 16), control: CGPoint(x: 16, y: 16)); p.addLine(to: CGPoint(x: 12, y: 16))
        p.move(to: CGPoint(x: 6, y: 16)); p.addLine(to: CGPoint(x: 3.2, y: 16))
        p.addQuadCurve(to: CGPoint(x: 2, y: 14.8), control: CGPoint(x: 2, y: 16)); p.addLine(to: CGPoint(x: 2, y: 12))
        return p
    }()

    /// 两端在同一竖线上、向右鼓出的小圆弧（SVG 的 a r r 0 0 1 0 h）。
    private static func wave(from start: CGPoint, to end: CGPoint, radius r: CGFloat) -> CGPath {
        let half = (end.y - start.y) / 2
        let dx = (r * r - half * half).squareRoot()
        let center = CGPoint(x: start.x - dx, y: (start.y + end.y) / 2)
        let angle = atan2(half, dx)
        let p = CGMutablePath()
        p.addArc(center: center, radius: r, startAngle: -angle, endAngle: angle, clockwise: false)
        return p
    }
}
