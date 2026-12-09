import Testing
@testable import EchoframeCore

@Test func clockFormat() {
    #expect(DurationText.clock(0) == "00:00")
    #expect(DurationText.clock(42.9) == "00:42")
    #expect(DurationText.clock(3599) == "59:59")
    #expect(DurationText.clock(3727) == "1:02:07")
}

@Test func spokenFormat() {
    #expect(DurationText.spoken(42) == "42 秒")
    #expect(DurationText.spoken(67) == "1 分 07 秒")
    #expect(DurationText.spoken(3727) == "1 小时 02 分 07 秒")
}
