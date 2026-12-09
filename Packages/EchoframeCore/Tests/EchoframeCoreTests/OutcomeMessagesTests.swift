import Foundation
import Testing
@testable import EchoframeCore

private let file = URL(filePath: "/Users/u/Movies/声影/Echoframe-20261209-153012.mp4")

@Test func savedByUser() {
    let m = OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .user))
    #expect(m == OutcomeMessage(title: "声影 · 已保存（1 分 07 秒）", body: "Echoframe-20261209-153012.mp4", revealURL: file))
}

@Test func savedWhenQuittingLooksTheSame() {
    #expect(OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .quitting))
            == OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .user)))
}

@Test func stoppedForDiskFull() {
    let m = OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .diskFull))
    #expect(m.title == "声影 · 磁盘空间不足，已停止录制")
    #expect(m.body == "已保存 Echoframe-20261209-153012.mp4（1 分 07 秒）")
    #expect(m.revealURL == file)
}

@Test func stoppedForOtherReasons() {
    #expect(OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .displayChanged)).title
            == "声影 · 屏幕设置有变化，已停止录制")
    #expect(OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .sleepOrLock)).title
            == "声影 · 屏幕锁定或睡眠，已停止录制")
    let e = OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .captureError("显示器不可用")))
    #expect(e.title == "声影 · 录制出错，已停止")
    #expect(e.body == "已保存 Echoframe-20261209-153012.mp4（1 分 07 秒）\n显示器不可用")
}

@Test func outcomeWithoutFile() {
    let m = OutcomeMessages.forOutcome(.init(fileURL: nil, duration: 0, reason: .user))
    #expect(m == OutcomeMessage(title: "声影 · 没有录到画面", body: "这次录制没有生成文件。", revealURL: nil))
}

@Test func fixedMessages() {
    #expect(OutcomeMessages.diskFullBeforeStart
            == OutcomeMessage(title: "声影 · 磁盘空间不足", body: "剩余空间不到 1 GB，没有开始录制。", revealURL: nil))
    #expect(OutcomeMessages.startFailed("x") == OutcomeMessage(title: "声影 · 无法开始录制", body: "x", revealURL: nil))
    #expect(OutcomeMessages.hotKeyUnavailable
            == OutcomeMessage(title: "声影 · 快捷键 ⌥⌘R 被占用", body: "可以从菜单栏图标开始录制。", revealURL: nil))
}

@Test func failureWithoutFileStillShowsReason() {
    let e = OutcomeMessages.forOutcome(.init(fileURL: nil, duration: 0, reason: .captureError("磁盘已满")))
    #expect(e == OutcomeMessage(title: "声影 · 录制出错，已停止", body: "这次录制没有生成文件。\n磁盘已满", revealURL: nil))
    let d = OutcomeMessages.forOutcome(.init(fileURL: nil, duration: 0, reason: .diskFull))
    #expect(d == OutcomeMessage(title: "声影 · 磁盘空间不足，已停止录制", body: "这次录制没有生成文件。", revealURL: nil))
    let q = OutcomeMessages.forOutcome(.init(fileURL: nil, duration: 0, reason: .quitting))
    #expect(q.title == "声影 · 没有录到画面")
}

@Test func loginItemMessages() {
    #expect(OutcomeMessages.loginItemFailed("x")
            == OutcomeMessage(title: "声影 · 无法设置登录时打开", body: "x", revealURL: nil))
    #expect(OutcomeMessages.loginItemNeedsApproval
            == OutcomeMessage(title: "声影 · 需要允许登录时打开", body: "请在「系统设置 → 通用 → 登录项」里允许声影。", revealURL: nil))
}
