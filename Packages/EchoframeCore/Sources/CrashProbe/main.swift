// 崩溃探针：用 MovieWriter 按真实时间录 640×360、30 帧/秒的合成画面和静音，
// 第 12 秒时用 SIGKILL 杀死自己，模拟 App 意外退出。
// 用法：CrashProbe <输出路径> <mp4|mov>
import Darwin
import EchoframeCore
import EchoframeTestSupport
import Foundation

let args = CommandLine.arguments
guard args.count == 3, let container = MovieContainer(rawValue: args[2]) else {
    FileHandle.standardError.write("用法：CrashProbe <输出路径> <mp4|mov>\n".data(using: .utf8)!)
    exit(2)
}
let writer = try MovieWriter(url: URL(filePath: args[1]), container: container, width: 640, height: 360)
let start = Date()
var frame = 0
var audioTime = 0.0
while true {
    let t = Double(frame) / 30
    let wait = start.addingTimeInterval(t).timeIntervalSinceNow
    if wait > 0 { Thread.sleep(forTimeInterval: wait) }
    if t >= 12 { kill(getpid(), SIGKILL) }
    writer.appendVideo(makeVideoSample(width: 640, height: 360, seconds: t))
    while audioTime < t + 1.0 / 30 {
        writer.appendAudio(makeAudioSample(seconds: audioTime, frameCount: 1024))
        audioTime += 1024.0 / 48_000
    }
    frame += 1
}
