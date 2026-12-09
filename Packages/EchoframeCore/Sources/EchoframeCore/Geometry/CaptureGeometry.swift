import CoreGraphics

/// 选区坐标换算和输出尺寸。
///
/// 两种坐标：
/// - 全局坐标：AppKit 屏幕坐标，原点在主屏左下角，y 向上，副屏可能为负。
/// - 显示器内坐标：某块显示器内，原点在左上角，y 向下，单位为点（ScreenCaptureKit 的 sourceRect 用这种）。
public enum CaptureGeometry {
    public static let minimumSelectionPoints: CGFloat = 32

    public static func displayLocalRect(fromGlobal rect: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: rect.minX - screenFrame.minX,
               y: screenFrame.maxY - rect.maxY,
               width: rect.width, height: rect.height)
    }

    public static func globalRect(fromDisplayLocal rect: CGRect, screenFrame: CGRect) -> CGRect {
        CGRect(x: rect.minX + screenFrame.minX,
               y: screenFrame.maxY - rect.maxY,
               width: rect.width, height: rect.height)
    }

    /// 原点和宽高各自四舍五入到 1/scale 点。
    public static func pixelAligned(_ rect: CGRect, scale: CGFloat) -> CGRect {
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        return CGRect(x: snap(rect.minX), y: snap(rect.minY), width: snap(rect.width), height: snap(rect.height))
    }

    /// 视频像素尺寸：点数 × scale，向下取偶；超过 H.264 上限时等比缩小后再取偶。
    public static func outputPixelSize(for rect: CGRect, scale: CGFloat) -> (width: Int, height: Int) {
        func even(_ v: Int) -> Int { v - v % 2 }
        var w = even(Int(rect.width * scale))
        var h = even(Int(rect.height * scale))
        let maxW = EncodingSettings.maxPixelWidth, maxH = EncodingSettings.maxPixelHeight
        if w > maxW || h > maxH {
            // 用整数比较哪一边先撞到上限，避免浮点误差把 4096 算成 4095。
            if w * maxH >= h * maxW {
                (w, h) = (maxW, h * maxW / w)
            } else {
                (w, h) = (w * maxH / h, maxH)
            }
            (w, h) = (even(w), even(h))
        }
        return (w, h)
    }

    public static func isAcceptable(_ rect: CGRect) -> Bool {
        rect.width >= minimumSelectionPoints && rect.height >= minimumSelectionPoints
    }
}
