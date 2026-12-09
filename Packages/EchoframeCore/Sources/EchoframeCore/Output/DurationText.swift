import Foundation

/// 时长文字，秒数一律向下取整。
public enum DurationText {
    /// 菜单栏用："00:42"、"1:02:07"。
    public static func clock(_ seconds: TimeInterval) -> String {
        let (h, m, s) = parts(seconds)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// 通知用："42 秒"、"1 分 07 秒"、"1 小时 02 分 07 秒"。
    public static func spoken(_ seconds: TimeInterval) -> String {
        let (h, m, s) = parts(seconds)
        if h > 0 { return String(format: "%d 小时 %02d 分 %02d 秒", h, m, s) }
        if m > 0 { return String(format: "%d 分 %02d 秒", m, s) }
        return "\(s) 秒"
    }

    private static func parts(_ seconds: TimeInterval) -> (Int, Int, Int) {
        let total = max(0, Int(seconds))
        return (total / 3600, total % 3600 / 60, total % 60)
    }
}
