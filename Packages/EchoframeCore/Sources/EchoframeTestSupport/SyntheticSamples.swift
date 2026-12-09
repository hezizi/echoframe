import AudioToolbox
import CoreMedia
import CoreVideo

/// 一帧纯灰色 32BGRA 画面，PTS = seconds，时长 1/60 秒。
/// withDuration 为 false 时不带时长（ScreenCaptureKit 给的画面就是这样）。
public func makeVideoSample(width: Int, height: Int, seconds: Double, withDuration: Bool = true) -> CMSampleBuffer {
    var pixelBuffer: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attrs, &pixelBuffer)
    let pb = pixelBuffer!
    CVPixelBufferLockBaseAddress(pb, [])
    memset(CVPixelBufferGetBaseAddress(pb), 0x80, CVPixelBufferGetDataSize(pb))
    CVPixelBufferUnlockBaseAddress(pb, [])

    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pb, formatDescriptionOut: &format)
    var timing = CMSampleTimingInfo(
        duration: withDuration ? CMTime(value: 1, timescale: 60) : .invalid,
        presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 600_000),
        decodeTimeStamp: .invalid
    )
    var sample: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
        allocator: nil, imageBuffer: pb, formatDescription: format!,
        sampleTiming: &timing, sampleBufferOut: &sample
    )
    return sample!
}

/// 一块 48 kHz 立体声 Float32 静音，PTS = seconds。
public func makeAudioSample(seconds: Double, frameCount: Int) -> CMSampleBuffer {
    var asbd = AudioStreamBasicDescription(
        mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
        mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
        mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
    )
    var format: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(
        allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil,
        magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format
    )
    let byteCount = frameCount * 8
    var block: CMBlockBuffer?
    CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: byteCount, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: byteCount,
        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
    )
    CMBlockBufferFillDataBytes(with: 0, blockBuffer: block!, offsetIntoDestination: 0, dataLength: byteCount)
    var sample: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block!, formatDescription: format!, sampleCount: frameCount,
        presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 48_000),
        packetDescriptions: nil, sampleBufferOut: &sample
    )
    return sample!
}
