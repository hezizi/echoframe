import CoreGraphics

public enum SelectionHandle: CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight
}

/// 框选时的拖框、调角、移动。坐标是显示器内坐标（原点左上，y 向下），结果都限制在 bounds 内。
public enum SelectionEditing {
    /// 按下到松开移动不超过 3 pt，视为点一下。
    public static let clickTolerance: CGFloat = 3

    public static func rect(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        let a = clamp(start, to: bounds), b = clamp(end, to: bounds)
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// 拖动某个角：对角固定，拖过对角时选区翻转。
    public static func resize(_ rect: CGRect, handle: SelectionHandle, to point: CGPoint,
                              within bounds: CGRect) -> CGRect {
        let opposite: CGPoint
        switch handle {
        case .topLeft: opposite = CGPoint(x: rect.maxX, y: rect.maxY)
        case .topRight: opposite = CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomLeft: opposite = CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomRight: opposite = CGPoint(x: rect.minX, y: rect.minY)
        }
        return self.rect(from: opposite, to: point, within: bounds)
    }

    /// 整体移动，大小不变，碰到边就停住。
    public static func move(_ rect: CGRect, by delta: CGVector, within bounds: CGRect) -> CGRect {
        let x = min(max(rect.minX + delta.dx, bounds.minX), bounds.maxX - rect.width)
        let y = min(max(rect.minY + delta.dy, bounds.minY), bounds.maxY - rect.height)
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }

    private static func clamp(_ p: CGPoint, to bounds: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, bounds.minX), bounds.maxX), y: min(max(p.y, bounds.minY), bounds.maxY))
    }
}
