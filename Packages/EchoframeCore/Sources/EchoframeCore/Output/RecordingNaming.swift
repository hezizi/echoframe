import Foundation

/// 录像保存位置和文件名：~/Movies/声影/Echoframe-YYYYMMDD-HHmmss.mp4，重名加 -2、-3。
public enum RecordingNaming {
    public static let folderName = "声影"

    public static func outputDirectory(moviesDirectory: URL) -> URL {
        moviesDirectory.appending(path: folderName, directoryHint: .isDirectory)
    }

    public static func baseName(for date: Date, timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyyMMdd-HHmmss"
        return "Echoframe-\(f.string(from: date))"
    }

    public static func uniqueFileURL(in directory: URL, baseName: String, pathExtension: String,
                                     fileExists: (URL) -> Bool) -> URL {
        var candidate = directory.appending(path: "\(baseName).\(pathExtension)")
        var n = 2
        while fileExists(candidate) {
            candidate = directory.appending(path: "\(baseName)-\(n).\(pathExtension)")
            n += 1
        }
        return candidate
    }
}
