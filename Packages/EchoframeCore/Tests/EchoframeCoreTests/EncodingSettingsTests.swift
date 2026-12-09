import AVFoundation
import Testing
@testable import EchoframeCore

@Test func bitrateFor1080p() {
    #expect(EncodingSettings.videoBitrate(width: 1920, height: 1080) == 12_441_600)
}

@Test func bitrateIsCapped() {
    #expect(EncodingSettings.videoBitrate(width: 4096, height: 2304) == 50_000_000)
}

@Test func videoSettingsUseH264() {
    let s = EncodingSettings.videoOutputSettings(width: 1600, height: 1200)
    #expect(s[AVVideoCodecKey] as? AVVideoCodecType == .h264)
    #expect(s[AVVideoWidthKey] as? Int == 1600)
    #expect(s[AVVideoHeightKey] as? Int == 1200)
    let p = s[AVVideoCompressionPropertiesKey] as? [String: Any]
    #expect(p?[AVVideoAverageBitRateKey] as? Int == 11_520_000)
    #expect(p?[AVVideoExpectedSourceFrameRateKey] as? Int == 60)
    #expect(p?[AVVideoMaxKeyFrameIntervalKey] as? Int == 120)
}

@Test func audioSettingsAreAAC48kStereo() {
    let s = EncodingSettings.audioOutputSettings()
    #expect(s[AVFormatIDKey] as? AudioFormatID == kAudioFormatMPEG4AAC)
    #expect(s[AVSampleRateKey] as? Int == 48_000)
    #expect(s[AVNumberOfChannelsKey] as? Int == 2)
    #expect(s[AVEncoderBitRateKey] as? Int == 192_000)
}
