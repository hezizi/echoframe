import CoreGraphics
import Foundation
import Testing
@testable import EchoframeCore

private let sel = Selection(displayID: 1, rectInDisplay: CGRect(x: 10, y: 20, width: 300, height: 200),
                            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), scale: 2)
private let outcome = RecordingOutcome(fileURL: URL(filePath: "/tmp/a.mp4"), duration: 5, reason: .user)
private let ok = RecorderEvent.toggle(hasPermission: true, hasDiskSpace: true)

private func selecting() -> RecorderStateMachine {
    var m = RecorderStateMachine(); _ = m.handle(ok); return m
}
private func recording() -> RecorderStateMachine {
    var m = selecting(); _ = m.handle(.selectionConfirmed(sel)); return m
}
private func finishing(_ reason: StopReason = .user) -> RecorderStateMachine {
    var m = recording()
    _ = m.handle(reason == .quitting ? .quitRequested : .stopRequested(reason))
    return m
}

@Test func toggleWithoutPermissionPrompts() {
    var m = RecorderStateMachine()
    #expect(m.handle(.toggle(hasPermission: false, hasDiskSpace: true)) == [.showPermissionPrompt])
    #expect(m.state == .idle)
}

@Test func toggleWithoutDiskSpaceNotifies() {
    var m = RecorderStateMachine()
    #expect(m.handle(.toggle(hasPermission: true, hasDiskSpace: false)) == [.notify(OutcomeMessages.diskFullBeforeStart)])
    #expect(m.state == .idle)
}

@Test func toggleStartsSelection() {
    var m = RecorderStateMachine()
    #expect(m.handle(ok) == [.showSelection])
    #expect(m.state == .selecting)
}

@Test func toggleDuringSelectionCancels() {
    var m = selecting()
    #expect(m.handle(ok) == [.hideSelection])
    #expect(m.state == .idle)
}

@Test func cancelSelection() {
    var m = selecting()
    #expect(m.handle(.selectionCancelled) == [.hideSelection])
    #expect(m.state == .idle)
}

@Test func confirmStartsRecording() {
    var m = selecting()
    #expect(m.handle(.selectionConfirmed(sel)) == [.hideSelection, .startRecording(sel)])
    #expect(m.state == .recording(sel))
}

@Test func startFailureReturnsToIdle() {
    var m = recording()
    #expect(m.handle(.recordingStartFailed("x")) == [.notify(OutcomeMessages.startFailed("x"))])
    #expect(m.state == .idle)
}

@Test func toggleWhileRecordingStops() {
    var m = recording()
    #expect(m.handle(ok) == [.stopRecording(.user)])
    #expect(m.state == .finishing(.user))
}

@Test func systemStopWhileRecording() {
    var m = recording()
    #expect(m.handle(.stopRequested(.diskFull)) == [.stopRecording(.diskFull)])
    #expect(m.state == .finishing(.diskFull))
}

@Test func togglesWhileFinishingAreIgnored() {
    var m = finishing()
    for _ in 0..<3 { #expect(m.handle(ok) == []) }
    #expect(m.handle(.stopRequested(.diskFull)) == [])
    #expect(m.state == .finishing(.user))
}

@Test func finishedNotifies() {
    var m = finishing()
    #expect(m.handle(.finished(outcome)) == [.notify(OutcomeMessages.forOutcome(outcome))])
    #expect(m.state == .idle)
}

@Test func quitWhenIdle() {
    var m = RecorderStateMachine()
    #expect(m.handle(.quitRequested) == [.terminateApp])
    #expect(m.state == .idle)
}

@Test func quitWhileSelecting() {
    var m = selecting()
    #expect(m.handle(.quitRequested) == [.hideSelection, .terminateApp])
    #expect(m.state == .idle)
}

@Test func quitWhileRecordingSavesFirst() {
    var m = recording()
    #expect(m.handle(.quitRequested) == [.stopRecording(.quitting)])
    #expect(m.state == .finishing(.quitting))
}

@Test func finishedAfterQuitTerminates() {
    var m = finishing(.quitting)
    let o = RecordingOutcome(fileURL: outcome.fileURL, duration: 5, reason: .quitting)
    #expect(m.handle(.finished(o)) == [.notify(OutcomeMessages.forOutcome(o)), .terminateApp])
    #expect(m.state == .idle)
}

@Test func stopEventsOutsideRecordingAreIgnored() {
    var idle = RecorderStateMachine()
    #expect(idle.handle(.stopRequested(.displayChanged)) == [])
    #expect(idle.state == .idle)
    var sel = selecting()
    #expect(sel.handle(.stopRequested(.displayChanged)) == [])
    #expect(sel.state == .selecting)
}

@Test func unlistedEventsAreIgnored() {
    var m = RecorderStateMachine()
    #expect(m.handle(.selectionConfirmed(sel)) == [])
    #expect(m.handle(.finished(outcome)) == [])
    #expect(m.state == .idle)
}

/// 正在保存时要求退出（比如关机）：不取消退出，等保存完、发出通知后再退出。
@Test func quitWhileFinishingTerminatesAfterSave() {
    var m = finishing()
    #expect(m.handle(.quitRequested) == [])
    #expect(m.state == .finishing(.user))
    #expect(m.handle(.finished(outcome)) == [.notify(OutcomeMessages.forOutcome(outcome)), .terminateApp])
    #expect(m.state == .idle)
}

/// 上一次在保存时要求过退出，不应影响下一次录制的收尾。
@Test func quitRequestIsForgottenAfterTerminating() {
    var m = finishing()
    _ = m.handle(.quitRequested)
    _ = m.handle(.finished(outcome))
    _ = m.handle(ok)
    _ = m.handle(.selectionConfirmed(sel))
    _ = m.handle(ok)
    #expect(m.handle(.finished(outcome)) == [.notify(OutcomeMessages.forOutcome(outcome))])
}
