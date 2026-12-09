import Foundation

/// 磁盘剩余空间规则：不足 1 GB 时不开始录制，录制中每 5 秒检查一次。
public enum DiskPolicy {
    public static let minimumFreeBytes: Int64 = 1_000_000_000
    public static let checkInterval: TimeInterval = 5

    public static func hasEnoughSpace(availableBytes: Int64) -> Bool {
        availableBytes >= minimumFreeBytes
    }
}
