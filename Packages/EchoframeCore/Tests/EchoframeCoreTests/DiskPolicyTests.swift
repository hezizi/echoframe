import Testing
@testable import EchoframeCore

@Test func belowOneGigabyteIsNotEnough() {
    #expect(DiskPolicy.hasEnoughSpace(availableBytes: 999_999_999) == false)
}

@Test func exactlyOneGigabyteIsEnough() {
    #expect(DiskPolicy.hasEnoughSpace(availableBytes: 1_000_000_000) == true)
}

@Test func checkIntervalIsFiveSeconds() {
    #expect(DiskPolicy.checkInterval == 5)
}
