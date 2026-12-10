import Testing
@testable import EchoframeCore

@Test func firstTimeOnlyAsksTheSystem() {
    // 第一次：只让系统弹它自己的权限提示，不叠说明窗口。
    #expect(PermissionPrompt.steps(requestedBefore: false, requestedThisLaunch: false)
        == PermissionPrompt.Steps(requestSystem: true, showGuide: false, offerRelaunch: false))
}

@Test func laterStillAsksTheSystemAndShowsGuide() {
    // 之后：授权可能被 tccutil reset 或更新清掉，列表里已经没有声影；
    // 仍要请求系统授权，把声影重新加进列表，再弹说明窗口。
    #expect(PermissionPrompt.steps(requestedBefore: true, requestedThisLaunch: false)
        == PermissionPrompt.Steps(requestSystem: true, showGuide: true, offerRelaunch: false))
}

@Test func askedThisLaunchOffersRelaunch() {
    // 这次启动后已经请求过：系统每次启动只受理一次请求，再请求也不会把声影加回列表，
    // 只能弹说明窗口，并提供「重新打开声影」，让新进程重新请求。
    #expect(PermissionPrompt.steps(requestedBefore: true, requestedThisLaunch: true)
        == PermissionPrompt.Steps(requestSystem: false, showGuide: true, offerRelaunch: true))
}
