import AVFoundation

/// 把录制时写的 .mov 无损转封装成 .mp4（不重新编码），成功后删掉 .mov。
public enum Remuxer {
    public struct RemuxError: LocalizedError {
        public var errorDescription: String? { "无法转换为 MP4" }
    }

    public static func remuxToMP4(from source: URL, to destination: URL) async throws {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw RemuxError()
        }
        try await session.export(to: destination, as: .mp4)
        try FileManager.default.removeItem(at: source)
    }
}
