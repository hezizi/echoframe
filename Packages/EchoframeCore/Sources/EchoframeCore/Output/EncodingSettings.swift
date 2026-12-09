import AVFoundation

/// 录制的编码参数：H.264 + AAC，60 帧，每 5 秒落盘。
public enum EncodingSettings {
    public static let frameRate = 60
    public static let maxVideoBitrate = 50_000_000
    /// H.264 硬件编码的尺寸上限；超出时按比例缩小（见 CaptureGeometry）。
    public static let maxPixelWidth = 4096
    public static let maxPixelHeight = 2304
    public static let audioSampleRate = 48_000
    public static let audioChannels = 2
    public static let audioBitrate = 192_000
    public static let fragmentInterval: TimeInterval = 5
    /// 关键帧间隔：2 秒。
    static let keyFrameInterval = 120

    /// 宽 × 高 × 60 × 0.1 bit/s，上限 50 Mbit/s。
    public static func videoBitrate(width: Int, height: Int) -> Int {
        min(width * height * frameRate / 10, maxVideoBitrate)
    }

    public static func videoOutputSettings(width: Int, height: Int) -> [String: Any] {
        [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: videoBitrate(width: width, height: height),
                AVVideoExpectedSourceFrameRateKey: frameRate,
                AVVideoMaxKeyFrameIntervalKey: keyFrameInterval,
            ] as [String: Any],
        ]
    }

    public static func audioOutputSettings() -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: audioSampleRate,
            AVNumberOfChannelsKey: audioChannels,
            AVEncoderBitRateKey: audioBitrate,
        ]
    }
}
