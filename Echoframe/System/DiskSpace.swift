import Foundation

enum DiskSpace {
    /// url 所在磁盘的可用空间。目录还不存在时查它最近的已存在上级目录。
    /// 读不到时返回 Int64.max：宁可照常录制，也不要因为查询失败而录不了。
    static func availableBytes(at url: URL) -> Int64 {
        var target = url
        while !FileManager.default.fileExists(atPath: target.path), target.pathComponents.count > 1 {
            target = target.deletingLastPathComponent()
        }
        let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }
}
