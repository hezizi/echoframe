# 声影 Echoframe 第一版实现计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 做出声影第一版：macOS 菜单栏录屏工具，按 ⌥⌘R、拖框、回车，把选区画面和系统声音录成 MP4。

**Architecture:** 纯逻辑（坐标换算、命名、文案、状态机、写文件、图标图形）放在本地 Swift 包 `EchoframeCore` 里，用 `swift test` 做单元测试；和系统打交道的部分（菜单栏、透明窗口、ScreenCaptureKit、通知、权限）放在 AppKit 应用 `Echoframe` 里，靠手动验收。录制管线：`SCStream` 交出画面和声音样本 → `MovieWriter`（`AVAssetWriter`，每 5 秒落盘）写成文件。应用里所有入口只给 `RecorderStateMachine` 发事件，由 `RecorderController` 执行它返回的动作。

**Tech Stack:** Swift 6.4 工具链（Swift 5 语言模式），AppKit，ScreenCaptureKit，AVFoundation，UserNotifications，ServiceManagement，Carbon（全局快捷键），Swift Testing，XcodeGen。

**Spec:** `docs/superpowers/specs/2026-12-09-echoframe-design.md`

## Global Constraints

- 部署目标 macOS 27.0，Apple Silicon；只在开发机运行。
- 显示名「声影」，程序名 `Echoframe`，Bundle ID `local.echoframe.app`，`LSUIElement = YES`（不进 Dock）。
- 签名：Xcode 个人团队 Apple Development 签名（`CODE_SIGN_STYLE = Automatic`），不用 "Sign to Run Locally"；团队 ID 写在不入库的 `Config/Local.xcconfig`。
- 权限只用屏幕录制和通知；不要辅助功能、输入监控、麦克风权限。不联网。
- 全局快捷键 ⌥⌘R。
- 保存目录 `~/Movies/声影/`；文件名 `Echoframe-YYYYMMDD-HHmmss.mp4`（开始录制时刻、本地时区），重名加 `-2`、`-3`。
- 视频 H.264，60 帧上限，尺寸 = 选区实际像素，宽高取偶数；超过宽 4096 或高 2304 时等比缩小到上限以内。码率 `宽 × 高 × 60 × 0.1` bit/s，上限 50 Mbit/s。
- 声音 AAC，48 kHz，立体声，192 kbit/s；不录声影自己的声音。
- 每 5 秒落盘（`movieFragmentInterval = 5`）。
- 磁盘剩余不足 1 GB（`1_000_000_000` 字节）不开始/自动停止；录制中每 5 秒检查一次。
- 选区小于 32×32 pt 视为误操作；选区不跨屏。
- 「演示模式」默认开：录指针 + 点击标记（左键黄 `systemYellow`、右键蓝 `systemBlue`，约 0.4 秒从约 16 pt 扩到约 36 pt 并淡出）；关：两者都不录。录制中不可切换。
- 录制中菜单栏图标的圆点和声波用 `systemRed`，旁边时长 `mm:ss` / `h:mm:ss`。
- 红色虚线框、框选遮罩不能出现在视频里；点击圆圈必须出现在视频里。
- 遮罩、红框、点击圆圈窗口要能出现在全屏应用（包括浏览器全屏）的空间上。
- 所有命令都通过 `scripts/` 下的脚本跑，脚本里设置 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，不改系统的 `xcode-select`。
- 提交按功能拆分，一个提交只含一项改动；标题和正文之间空一行；结尾加 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。

## Review Focus

1. **副屏坐标**：副屏在主屏左侧或上方（全局坐标为负）、缩放倍数和主屏不同（1x 副屏 + 2x 主屏）时，选区必须对准正确的像素。→ Task 3 `displayLocalRectOnNegativeSecondaryScreen`、`outputSizeAtScale1`。
2. **奇数和超大选区**：Retina 上选出半像素或奇数像素宽高、整块 5K 屏（5120×2880 像素）时，输出尺寸必须是偶数且不超过 4096×2304。→ Task 3 `outputSizeRoundsDownToEven`、`outputSizeDownscales5K`、`outputSizeDownscalesTallSquare`。
3. **还没录到画面就停止**：开始后立刻按 ⌥⌘R，没有收到任何完整画面时，不能崩溃，不能留下 0 字节或打不开的文件，通知「没有录到画面」。→ Task 2 `noVideoMeansNoFile`，Task 4 `outcomeWithoutFile`。
4. **全程没有声音**：录演示时电脑没播放任何声音，视频必须照常可播放（只有画面）。→ Task 2 `videoOnlyIsPlayable`。
5. **同一秒录两段**：连续两次在同一秒开始录制，第二个文件不能覆盖第一个。→ Task 4 `uniqueFileURLAddsSuffix`。

---

## 文件结构

```
echoframe/
├── project.yml                         # XcodeGen 项目定义（生成的 .xcodeproj 不入库）
├── Config/
│   ├── Base.xcconfig                   # 公共构建设置，#include? Local.xcconfig
│   └── Local.xcconfig.example          # DEVELOPMENT_TEAM 模板；真文件不入库
├── scripts/
│   ├── test.sh                         # swift test EchoframeCore
│   ├── build.sh                        # xcodegen + xcodebuild
│   └── install.sh                      # Release 构建 → /Applications → 打开
├── Packages/EchoframeCore/
│   ├── Package.swift
│   ├── Sources/EchoframeCore/
│   │   ├── Geometry/CaptureGeometry.swift      # 坐标换算、像素对齐、输出尺寸
│   │   ├── Geometry/SelectionEditing.swift     # 拖框、调角、移动（纯几何）
│   │   ├── Output/RecordingNaming.swift        # 目录、文件名、重名
│   │   ├── Output/EncodingSettings.swift       # 帧率、码率、编码参数
│   │   ├── Output/DiskPolicy.swift             # 1 GB 阈值
│   │   ├── Output/DurationText.swift           # 时长文字
│   │   ├── Output/OutcomeMessages.swift        # 通知文案
│   │   ├── Recording/MovieWriter.swift         # AVAssetWriter 封装
│   │   ├── Recording/Remuxer.swift             # 仅当 .mp4 分段不可靠时（Task 2）
│   │   ├── State/RecorderStateMachine.swift    # 状态、事件、动作
│   │   └── Icon/EchoIcon.swift                 # 图标图形（CoreGraphics）
│   ├── Sources/EchoframeTestSupport/SyntheticSamples.swift  # 合成画面/声音样本
│   ├── Sources/CrashProbe/main.swift           # 写到一半自杀的探针
│   ├── Sources/IconGenerator/main.swift        # 生成 App 图标 PNG
│   └── Tests/EchoframeCoreTests/…              # 每个源文件一个测试文件
└── Echoframe/
    ├── AppDelegate.swift               # @main，组装各部件
    ├── RecorderController.swift        # 执行状态机动作，持有录制部件
    ├── Preferences.swift               # 演示模式（UserDefaults）
    ├── MenuBar/StatusItemController.swift
    ├── MenuBar/StatusIconImage.swift
    ├── System/HotKey.swift
    ├── System/Permissions.swift        # 权限检查 + 说明弹窗
    ├── System/LoginItem.swift
    ├── System/Notifier.swift
    ├── System/DiskSpace.swift
    ├── System/SystemEvents.swift       # 显示器变化、睡眠、锁屏
    ├── Selection/OverlayWindow.swift   # 遮罩/红框/圆圈共用的窗口设置
    ├── Selection/SelectionOverlayController.swift
    ├── Selection/SelectionView.swift
    ├── Recording/CaptureSession.swift
    ├── Recording/RecordingFrameWindow.swift
    ├── Recording/ClickHighlighter.swift
    └── Resources/Assets.xcassets/AppIcon.appiconset/
```

下文任务里以 `Sources/`、`Tests/` 开头的路径都相对于 `Packages/EchoframeCore/`。`StopReason.swift` 同时放 `StopReason` 和 `RecordingOutcome`。

---

### Task 1: 开发环境和项目骨架

**Files:**
- Create: `project.yml`, `Config/Base.xcconfig`, `Config/Local.xcconfig.example`, `scripts/test.sh`, `scripts/build.sh`, `scripts/install.sh`
- Create: `Packages/EchoframeCore/Package.swift`, `Packages/EchoframeCore/Sources/EchoframeCore/Output/DiskPolicy.swift`
- Create: `Echoframe/AppDelegate.swift`
- Modify: `.gitignore`
- Test: `Packages/EchoframeCore/Tests/EchoframeCoreTests/DiskPolicyTests.swift`

**Interfaces:**
- Produces: `DiskPolicy.minimumFreeBytes: Int64 = 1_000_000_000`，`DiskPolicy.checkInterval: TimeInterval = 5`，`DiskPolicy.hasEnoughSpace(availableBytes: Int64) -> Bool`；三个脚本；`Echoframe` app target 依赖 `EchoframeCore`。

- [ ] **Step 1: 确认用户已完成的前置条件（只有用户能做）**

  1. 从 App Store 装好 Xcode，并打开一次完成组件安装。
  2. Xcode → Settings → Accounts 登录 Apple ID，出现 "Personal Team"。
  3. 运行 `security find-identity -v -p codesigning`，能看到 `Apple Development: … (XXXXXXXXXX)`；括号里的 10 位就是团队 ID。

  任何一项没完成就停下，告诉用户缺哪一步。

- [ ] **Step 2: 安装 XcodeGen**

  Run: `brew install xcodegen && xcodegen --version`
  Expected: 输出版本号。

- [ ] **Step 3: 建 Swift 包和失败的测试**

  `Package.swift`：`swift-tools-version: 6.0`，`platforms: [.macOS("27.0")]`，`swiftLanguageModes: [.v5]`。目标：库 `EchoframeCore`；库 `EchoframeTestSupport`（依赖 `EchoframeCore`）；可执行 `CrashProbe`（依赖前两者）；可执行 `IconGenerator`（依赖 `EchoframeCore`）；测试 `EchoframeCoreTests`（依赖 `EchoframeCore`、`EchoframeTestSupport`、`CrashProbe`）。`CrashProbe`、`IconGenerator`、`EchoframeTestSupport` 先放只有一行注释的占位文件，让包能编译。

  ```swift
  // DiskPolicyTests.swift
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
  ```

  `scripts/test.sh`：`set -euo pipefail`，导出 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`，执行 `swift test --package-path Packages/EchoframeCore "$@"`。

- [ ] **Step 4: 跑测试确认失败**

  Run: `scripts/test.sh`
  Expected: 编译失败，提示找不到 `DiskPolicy`。

- [ ] **Step 5: 实现 `DiskPolicy`（`enum`，三个静态成员见 Interfaces）**

- [ ] **Step 6: 跑测试确认通过**

  Run: `scripts/test.sh`
  Expected: 3 个测试全部通过。

- [ ] **Step 7: 建 app 壳**

  - `Config/Base.xcconfig`：`#include? "Local.xcconfig"`；`PRODUCT_BUNDLE_IDENTIFIER = local.echoframe.app`；`MACOSX_DEPLOYMENT_TARGET = 27.0`；`SWIFT_VERSION = 5.0`；`CODE_SIGN_STYLE = Automatic`；`CODE_SIGN_IDENTITY = Apple Development`；`ENABLE_HARDENED_RUNTIME = NO`。
  - `Config/Local.xcconfig.example`：`DEVELOPMENT_TEAM = XXXXXXXXXX`。复制成 `Config/Local.xcconfig` 并填入 Step 1 的团队 ID。
  - `project.yml`：项目名 `Echoframe`；`packages: EchoframeCore: path: Packages/EchoframeCore`；一个 macOS application target `Echoframe`，sources `Echoframe`，`configFiles` 两个配置都指向 `Config/Base.xcconfig`，依赖 package product `EchoframeCore`，`info.path: Echoframe/Info.plist`，`info.properties`：`CFBundleDisplayName: 声影`、`CFBundleName: Echoframe`、`LSUIElement: true`。
  - `Echoframe/AppDelegate.swift`：`@main final class AppDelegate: NSObject, NSApplicationDelegate`，`static func main()` 里建 `NSApplication.shared`、设 delegate、`run()`。暂时什么都不做。
  - `scripts/build.sh`：导出 `DEVELOPER_DIR`；`xcodegen generate --quiet`；`xcodebuild -project Echoframe.xcodeproj -scheme Echoframe -configuration "${CONFIG:-Debug}" -derivedDataPath build -allowProvisioningUpdates -quiet build`。
  - `scripts/install.sh`：`CONFIG=Release scripts/build.sh`；`pkill -x Echoframe || true`；`ditto build/Build/Products/Release/Echoframe.app /Applications/Echoframe.app`；`open /Applications/Echoframe.app`。
  - `.gitignore` 追加：`Echoframe.xcodeproj/`、`Echoframe/Info.plist`、`build/`、`Packages/EchoframeCore/.build/`、`Config/Local.xcconfig`。

- [ ] **Step 8: 构建并验证签名**

  Run: `scripts/build.sh && codesign -dv build/Build/Products/Debug/Echoframe.app 2>&1 | grep -E 'Authority|TeamIdentifier'`
  Expected: 构建成功；`Authority=Apple Development: …`，`TeamIdentifier` 是 Step 1 的团队 ID（不能是 `not set`）。

- [ ] **Step 9: 运行验证**

  Run: `open build/Build/Products/Debug/Echoframe.app && sleep 2 && pgrep -x Echoframe`
  Expected: 打印进程号；Dock 里没有图标，屏幕上没有窗口。然后 `pkill -x Echoframe`。

- [ ] **Step 10: 提交（两次）**

  1. `DiskPolicy` + 测试 + `Package.swift` + 占位文件 + `scripts/test.sh`：`添加 EchoframeCore 包和磁盘阈值`
  2. `project.yml`、`Config/`、`Echoframe/AppDelegate.swift`、`scripts/build.sh`、`scripts/install.sh`、`.gitignore`：`添加菜单栏应用骨架和构建脚本`

---

### Task 2: MovieWriter 和"意外退出不丢片"验证（风险最高，先做）

**Files:**
- Create: `Packages/EchoframeCore/Sources/EchoframeCore/Recording/MovieWriter.swift`
- Create: `Packages/EchoframeCore/Sources/EchoframeCore/Output/EncodingSettings.swift`
- Create: `Packages/EchoframeCore/Sources/EchoframeTestSupport/SyntheticSamples.swift`
- Create: `Packages/EchoframeCore/Sources/CrashProbe/main.swift`
- Create（视 Step 9 结果）: `Packages/EchoframeCore/Sources/EchoframeCore/Recording/Remuxer.swift`
- Test: `Tests/EchoframeCoreTests/EncodingSettingsTests.swift`、`MovieWriterTests.swift`、`CrashRecoveryTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum EncodingSettings {
      public static let frameRate = 60
      public static let maxVideoBitrate = 50_000_000
      public static let maxPixelWidth = 4096, maxPixelHeight = 2304
      public static let audioSampleRate = 48_000, audioChannels = 2, audioBitrate = 192_000
      public static let fragmentInterval: TimeInterval = 5
      public static func videoBitrate(width: Int, height: Int) -> Int
      public static func videoOutputSettings(width: Int, height: Int) -> [String: Any]
      public static func audioOutputSettings() -> [String: Any]
  }
  public enum MovieContainer: String, Sendable { case mp4, mov }   // 决定 AVFileType 和扩展名
  public struct MovieWriterResult: Sendable { public let url: URL; public let duration: TimeInterval }
  public final class MovieWriter: @unchecked Sendable {
      public static let recordingContainer: MovieContainer      // Step 9 决定
      public init(url: URL, container: MovieContainer, width: Int, height: Int) throws
      public var hasStarted: Bool { get }
      public func appendVideo(_ sample: CMSampleBuffer)   // 第一帧以其 PTS 开始会话
      public func appendAudio(_ sample: CMSampleBuffer)   // 会话开始前或 PTS 早于起点的丢弃
      public func finish() async throws -> MovieWriterResult?  // 从没收到画面 → 删文件、返回 nil
  }
  // EchoframeTestSupport
  public func makeVideoSample(width: Int, height: Int, seconds: Double) -> CMSampleBuffer   // 32BGRA，纯色
  public func makeAudioSample(seconds: Double, frameCount: Int) -> CMSampleBuffer          // 48 kHz 立体声 Float32 静音
  ```
- 调用约定：`appendVideo` / `appendAudio` 必须在同一个串行队列上调用；输入 `isReadyForMoreMediaData == false` 时丢弃该样本。

- [ ] **Step 1: 写 EncodingSettings 测试**

  ```swift
  @Test func bitrateFor1080p() { #expect(EncodingSettings.videoBitrate(width: 1920, height: 1080) == 12_441_600) }
  @Test func bitrateIsCapped() { #expect(EncodingSettings.videoBitrate(width: 4096, height: 2304) == 50_000_000) }
  @Test func videoSettingsUseH264() {
      let s = EncodingSettings.videoOutputSettings(width: 1600, height: 1200)
      #expect(s[AVVideoCodecKey] as? AVVideoCodecType == .h264)
      #expect(s[AVVideoWidthKey] as? Int == 1600)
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
  ```

- [ ] **Step 2: 跑测试确认失败，实现 `EncodingSettings`，再跑确认通过**

  Run: `scripts/test.sh --filter EncodingSettings`
  Expected: 先编译失败；实现后 4 个通过。关键帧间隔 120 帧（2 秒）是本计划的决定。

- [ ] **Step 3: 写 MovieWriter 测试（文件写到 `FileManager.default.temporaryDirectory` 下的 UUID 子目录）**

  ```swift
  @Test func writesVideoAndAudioTracks() async throws {
      // 120 帧 @60fps（0…2 s），音频每 1024 帧一块覆盖 0…2 s，320×240，.mp4
      // finish 后：AVURLAsset 有 1 条 320×240 视频轨、1 条音频轨，时长 2.0 ± 0.05，result.duration 同样
  }
  @Test func dropsAudioBeforeFirstVideo() async throws {
      // 音频 0…2 s，视频从 1.0 s 到 2.0 s
      // 时长 1.0 ± 0.05；音频轨 timeRange.start >= 0，duration <= 1.05
  }
  @Test func noVideoMeansNoFile() async throws {
      // 只追加音频 → finish 返回 nil，且 url 处没有文件
  }
  @Test func videoOnlyIsPlayable() async throws {
      // 只追加 60 帧视频 → 时长 1.0 ± 0.05，有视频轨；AVAssetReader 读完所有视频样本，status == .completed
  }
  ```

- [ ] **Step 4: 跑测试确认失败**

  Run: `scripts/test.sh --filter MovieWriter`
  Expected: 编译失败，找不到 `MovieWriter` / `makeVideoSample`。

- [ ] **Step 5: 实现 `SyntheticSamples` 和 `MovieWriter`**

  `MovieWriter.init` 里设 `movieFragmentInterval = CMTime(seconds: EncodingSettings.fragmentInterval, preferredTimescale: 600)`，两个输入 `expectsMediaDataInRealTime = true`。`finish()`：没开始过 → `cancelWriting()`，删文件，返回 nil；否则两个输入 `markAsFinished()`，`endSession(atSourceTime: 最后一帧视频 PTS)`，`await finishWriting()`，`status == .failed` 时抛 `writer.error`。`duration` = 最后视频 PTS − 起始 PTS。

- [ ] **Step 6: 跑测试确认通过**

  Run: `scripts/test.sh --filter MovieWriter`
  Expected: 4 个通过。

- [ ] **Step 7: 写 CrashProbe 和崩溃恢复测试**

  `CrashProbe` 用法：`CrashProbe <输出路径> <mp4|mov>`。以 30 帧/秒按真实时间节奏追加 640×360 画面和对应静音音频，第 12 秒时 `kill(getpid(), SIGKILL)`。

  ```swift
  @Test(arguments: [MovieContainer.mp4, .mov])
  func fragmentsSurviveKill(_ container: MovieContainer) async throws {
      // 运行 CrashProbe（可执行文件路径：测试 bundle 所在目录下的 "CrashProbe"），等它退出
      // #expect(process.terminationReason == .uncaughtSignal)
      // AVURLAsset 能加载，时长 >= 7.0 秒
      // AVAssetReader 读完视频轨，status == .completed
  }
  ```

- [ ] **Step 8: 跑崩溃测试（约 30 秒）**

  Run: `scripts/test.sh --filter fragmentsSurviveKill`
  Expected: 记下 `.mp4` 和 `.mov` 各自是否通过。`.mov` 不通过说明探针或 MovieWriter 有问题，先修再继续。

- [ ] **Step 9: 按结果定录制容器**

  - **`.mp4` 通过**：`MovieWriter.recordingContainer = .mp4`，录制直接写最终的 `.mp4`。崩溃测试只保留 `.mp4` 参数。
  - **`.mp4` 不通过**：`MovieWriter.recordingContainer = .mov`；新增 `public enum Remuxer { public static func remuxToMP4(from: URL, to: URL) async throws }`（`AVAssetExportSession`，preset `AVAssetExportPresetPassthrough`，`outputFileType = .mp4`，成功后删源文件）和测试 `remuxProducesPlayableMP4`（用 MovieWriter 写 1 秒 `.mov` → 转换 → `.mp4` 存在、时长 1.0 ± 0.05、`.mov` 已删）。崩溃测试只保留 `.mov` 参数。
  - 在 `MovieWriter.swift` 顶部注释写明测试结果和选择。

- [ ] **Step 10: 跑全部测试**

  Run: `scripts/test.sh`
  Expected: 全部通过。

- [ ] **Step 11: 提交（三次）**

  1. `EncodingSettings` + 测试：`添加编码参数`
  2. `MovieWriter`、`SyntheticSamples` + 测试：`添加 MovieWriter 写入画面和声音`
  3. `CrashProbe`、崩溃测试、（如有）`Remuxer` + 测试：`验证意外退出后录像可播放`，正文写明选了哪种容器及原因。

---

### Task 3: 坐标换算和选区编辑

**Files:**
- Create: `Sources/EchoframeCore/Geometry/CaptureGeometry.swift`、`Sources/EchoframeCore/Geometry/SelectionEditing.swift`
- Test: `Tests/EchoframeCoreTests/CaptureGeometryTests.swift`、`SelectionEditingTests.swift`

**Interfaces:**
- Consumes: `EncodingSettings.maxPixelWidth/maxPixelHeight`
- Produces:
  ```swift
  public enum CaptureGeometry {
      public static let minimumSelectionPoints: CGFloat = 32
      /// AppKit 全局坐标（原点在主屏左下）→ 该显示器内坐标（原点左上，单位点）
      public static func displayLocalRect(fromGlobal rect: CGRect, screenFrame: CGRect) -> CGRect
      public static func globalRect(fromDisplayLocal rect: CGRect, screenFrame: CGRect) -> CGRect
      /// 原点和宽高各自四舍五入到 1/scale 点
      public static func pixelAligned(_ rect: CGRect, scale: CGFloat) -> CGRect
      /// 宽高 = 点数 × scale，向下取偶；超限时等比缩小后再取偶
      public static func outputPixelSize(for rect: CGRect, scale: CGFloat) -> (width: Int, height: Int)
      public static func isAcceptable(_ rect: CGRect) -> Bool   // 宽、高都 >= 32
  }
  public enum SelectionHandle: CaseIterable, Sendable { case topLeft, topRight, bottomLeft, bottomRight }
  public enum SelectionEditing {
      public static let clickTolerance: CGFloat = 3   // 按下到松开移动不超过 3 pt 视为点一下
      public static func rect(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect
      public static func resize(_ rect: CGRect, handle: SelectionHandle, to point: CGPoint, within bounds: CGRect) -> CGRect
      public static func move(_ rect: CGRect, by delta: CGVector, within bounds: CGRect) -> CGRect
  }
  ```
  `SelectionEditing` 用显示器内坐标（原点左上）；`SelectionView` 设 `isFlipped = true`，视图坐标即显示器内坐标。

- [ ] **Step 1: 写测试**

  ```swift
  @Test func displayLocalRectOnMainScreen() {
      let r = CaptureGeometry.displayLocalRect(fromGlobal: CGRect(x: 100, y: 682, width: 200, height: 100),
                                               screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982))
      #expect(r == CGRect(x: 100, y: 200, width: 200, height: 100))
  }
  @Test func displayLocalRectOnNegativeSecondaryScreen() {
      let r = CaptureGeometry.displayLocalRect(fromGlobal: CGRect(x: -1820, y: 1962, width: 300, height: 100),
                                               screenFrame: CGRect(x: -1920, y: 982, width: 1920, height: 1080))
      #expect(r == CGRect(x: 100, y: 0, width: 300, height: 100))
  }
  @Test func globalRectRoundTrips() { /* 上面两例反向换算回原值 */ }
  @Test func pixelAlignedSnapsToHalfPoints() {
      #expect(CaptureGeometry.pixelAligned(CGRect(x: 10.3, y: 20.8, width: 100.26, height: 50.74), scale: 2)
              == CGRect(x: 10.5, y: 21, width: 100.5, height: 50.5))
  }
  @Test func outputSizeAtScale2() { #expect(CaptureGeometry.outputPixelSize(for: CGRect(x: 0, y: 0, width: 800, height: 600), scale: 2) == (1600, 1200)) }
  @Test func outputSizeAtScale1() { #expect(CaptureGeometry.outputPixelSize(for: CGRect(x: 0, y: 0, width: 2560, height: 1440), scale: 1) == (2560, 1440)) }
  @Test func outputSizeRoundsDownToEven() { #expect(CaptureGeometry.outputPixelSize(for: CGRect(x: 0, y: 0, width: 801.5, height: 600.5), scale: 2) == (1602, 1200)) }
  @Test func outputSizeDownscales5K() { #expect(CaptureGeometry.outputPixelSize(for: CGRect(x: 0, y: 0, width: 2560, height: 1440), scale: 2) == (4096, 2304)) }
  @Test func outputSizeDownscalesTallSquare() { #expect(CaptureGeometry.outputPixelSize(for: CGRect(x: 0, y: 0, width: 3000, height: 3000), scale: 2) == (2304, 2304)) }
  @Test func tinySelectionIsRejected() {
      #expect(CaptureGeometry.isAcceptable(CGRect(x: 0, y: 0, width: 31, height: 200)) == false)
      #expect(CaptureGeometry.isAcceptable(CGRect(x: 0, y: 0, width: 32, height: 32)) == true)
  }

  let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
  @Test func dragRectIsNormalized() { #expect(SelectionEditing.rect(from: CGPoint(x: 300, y: 400), to: CGPoint(x: 100, y: 100), within: bounds) == CGRect(x: 100, y: 100, width: 200, height: 300)) }
  @Test func dragRectIsClampedToScreen() { #expect(SelectionEditing.rect(from: CGPoint(x: 900, y: 700), to: CGPoint(x: 1200, y: 900), within: bounds) == CGRect(x: 900, y: 700, width: 100, height: 100)) }
  @Test func resizeKeepsOppositeCorner() {
      let r = SelectionEditing.resize(CGRect(x: 100, y: 100, width: 200, height: 200), handle: .bottomRight, to: CGPoint(x: 500, y: 350), within: bounds)
      #expect(r == CGRect(x: 100, y: 100, width: 400, height: 250))
  }
  @Test func resizePastOppositeCornerFlips() {
      let r = SelectionEditing.resize(CGRect(x: 100, y: 100, width: 200, height: 200), handle: .topLeft, to: CGPoint(x: 400, y: 50), within: bounds)
      #expect(r == CGRect(x: 300, y: 50, width: 100, height: 250))
  }
  @Test func moveStopsAtEdges() {
      let r = SelectionEditing.move(CGRect(x: 800, y: 600, width: 150, height: 150), by: CGVector(dx: 200, dy: -700), within: bounds)
      #expect(r == CGRect(x: 850, y: 0, width: 150, height: 150))
  }
  ```

- [ ] **Step 2: 跑测试确认失败**

  Run: `scripts/test.sh --filter "CaptureGeometry|SelectionEditing"`
  Expected: 编译失败。

- [ ] **Step 3: 实现两个文件**

  `outputPixelSize`：先 `w = Int(rect.width * scale)`、`h` 同理，各自向下取偶；若 `w > 4096 || h > 2304`，`f = min(4096/w, 2304/h)`，`w = 偶(floor(w*f))`、`h = 偶(floor(h*f))`。

- [ ] **Step 4: 跑测试确认通过**

  Run: `scripts/test.sh --filter "CaptureGeometry|SelectionEditing"`
  Expected: 全部通过。

- [ ] **Step 5: 提交**：`添加选区坐标换算和编辑几何`

---

### Task 4: 文件命名、时长文字和通知文案

**Files:**
- Create: `Sources/EchoframeCore/Output/RecordingNaming.swift`、`DurationText.swift`、`OutcomeMessages.swift`
- Create: `Sources/EchoframeCore/State/StopReason.swift`
- Test: `RecordingNamingTests.swift`、`DurationTextTests.swift`、`OutcomeMessagesTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum StopReason: Equatable, Sendable { case user, quitting, diskFull, displayChanged, sleepOrLock, captureError(String) }
  public struct RecordingOutcome: Equatable, Sendable { public var fileURL: URL?; public var duration: TimeInterval; public var reason: StopReason }
  public enum RecordingNaming {
      public static let folderName = "声影"
      public static func outputDirectory(moviesDirectory: URL) -> URL
      public static func baseName(for date: Date, timeZone: TimeZone) -> String       // "Echoframe-20261209-153012"
      public static func uniqueFileURL(in directory: URL, baseName: String, pathExtension: String,
                                       fileExists: (URL) -> Bool) -> URL
  }
  public enum DurationText {
      public static func clock(_ seconds: TimeInterval) -> String     // 菜单栏："00:42"、"1:02:07"
      public static func spoken(_ seconds: TimeInterval) -> String    // 通知："42 秒"、"1 分 07 秒"、"1 小时 02 分 07 秒"
  }
  public struct OutcomeMessage: Equatable, Sendable { public var title: String; public var body: String; public var revealURL: URL? }
  public enum OutcomeMessages {
      public static func forOutcome(_ outcome: RecordingOutcome) -> OutcomeMessage
      public static let diskFullBeforeStart: OutcomeMessage
      public static func startFailed(_ detail: String) -> OutcomeMessage
      public static let hotKeyUnavailable: OutcomeMessage
  }
  ```
  秒数一律向下取整。

- [ ] **Step 1: 写测试**

  ```swift
  @Test func outputDirectoryIsShengying() {
      #expect(RecordingNaming.outputDirectory(moviesDirectory: URL(filePath: "/Users/u/Movies")).path == "/Users/u/Movies/声影")
  }
  @Test func baseNameUsesLocalTime() {
      let d = ISO8601DateFormatter().date(from: "2026-12-09T07:30:12Z")!
      #expect(RecordingNaming.baseName(for: d, timeZone: TimeZone(identifier: "Asia/Shanghai")!) == "Echoframe-20261209-153012")
  }
  @Test func uniqueFileURLAddsSuffix() {
      let dir = URL(filePath: "/tmp/x")
      let taken: Set<String> = ["Echoframe-20261209-153012.mp4", "Echoframe-20261209-153012-2.mp4"]
      let url = RecordingNaming.uniqueFileURL(in: dir, baseName: "Echoframe-20261209-153012", pathExtension: "mp4") { taken.contains($0.lastPathComponent) }
      #expect(url.lastPathComponent == "Echoframe-20261209-153012-3.mp4")
  }
  @Test func clockFormat() {
      #expect(DurationText.clock(0) == "00:00"); #expect(DurationText.clock(42.9) == "00:42")
      #expect(DurationText.clock(3599) == "59:59"); #expect(DurationText.clock(3727) == "1:02:07")
  }
  @Test func spokenFormat() {
      #expect(DurationText.spoken(42) == "42 秒"); #expect(DurationText.spoken(67) == "1 分 07 秒")
      #expect(DurationText.spoken(3727) == "1 小时 02 分 07 秒")
  }
  let file = URL(filePath: "/Users/u/Movies/声影/Echoframe-20261209-153012.mp4")
  @Test func savedByUser() {
      let m = OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .user))
      #expect(m == OutcomeMessage(title: "声影 · 已保存（1 分 07 秒）", body: "Echoframe-20261209-153012.mp4", revealURL: file))
  }
  @Test func savedWhenQuittingLooksTheSame() { /* reason .quitting → 与 savedByUser 相同 */ }
  @Test func stoppedForDiskFull() {
      let m = OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .diskFull))
      #expect(m.title == "声影 · 磁盘空间不足，已停止录制")
      #expect(m.body == "已保存 Echoframe-20261209-153012.mp4（1 分 07 秒）")
  }
  @Test func stoppedForOtherReasons() {
      #expect(OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .displayChanged)).title == "声影 · 屏幕设置有变化，已停止录制")
      #expect(OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .sleepOrLock)).title == "声影 · 屏幕锁定或睡眠，已停止录制")
      let e = OutcomeMessages.forOutcome(.init(fileURL: file, duration: 67, reason: .captureError("显示器不可用")))
      #expect(e.title == "声影 · 录制出错，已停止")
      #expect(e.body == "已保存 Echoframe-20261209-153012.mp4（1 分 07 秒）\n显示器不可用")
  }
  @Test func outcomeWithoutFile() {
      let m = OutcomeMessages.forOutcome(.init(fileURL: nil, duration: 0, reason: .user))
      #expect(m == OutcomeMessage(title: "声影 · 没有录到画面", body: "这次录制没有生成文件。", revealURL: nil))
  }
  @Test func fixedMessages() {
      #expect(OutcomeMessages.diskFullBeforeStart == OutcomeMessage(title: "声影 · 磁盘空间不足", body: "剩余空间不到 1 GB，没有开始录制。", revealURL: nil))
      #expect(OutcomeMessages.startFailed("x") == OutcomeMessage(title: "声影 · 无法开始录制", body: "x", revealURL: nil))
      #expect(OutcomeMessages.hotKeyUnavailable == OutcomeMessage(title: "声影 · 快捷键 ⌥⌘R 被占用", body: "可以从菜单栏图标开始录制。", revealURL: nil))
  }
  ```

- [ ] **Step 2: 跑测试确认失败**

  Run: `scripts/test.sh --filter "RecordingNaming|DurationText|OutcomeMessages"`
  Expected: 编译失败。

- [ ] **Step 3: 实现四个文件**（文案以测试为准，全部照抄）

- [ ] **Step 4: 跑测试确认通过**

  Run: 同 Step 2
  Expected: 全部通过。

- [ ] **Step 5: 提交**：`添加文件命名、时长和通知文案`

---

### Task 5: 录制状态机

**Files:**
- Create: `Sources/EchoframeCore/State/RecorderStateMachine.swift`
- Test: `RecorderStateMachineTests.swift`

**Interfaces:**
- Consumes: `StopReason`、`RecordingOutcome`、`OutcomeMessage`、`OutcomeMessages`（Task 4）
- Produces:
  ```swift
  public struct Selection: Equatable, Sendable {
      public var displayID: UInt32
      public var rectInDisplay: CGRect   // 显示器内坐标，点，原点左上，已 pixelAligned
      public var screenFrame: CGRect     // 开始时该屏的全局 frame，用于检测变化
      public var scale: CGFloat
  }
  public enum RecorderState: Equatable { case idle, selecting, recording(Selection), finishing(StopReason) }
  public enum RecorderEvent: Equatable {
      case toggle(hasPermission: Bool, hasDiskSpace: Bool)   // ⌥⌘R 或菜单开始/停止
      case selectionConfirmed(Selection)
      case selectionCancelled
      case stopRequested(StopReason)
      case recordingStartFailed(String)
      case finished(RecordingOutcome)
      case quitRequested
  }
  public enum RecorderAction: Equatable {
      case showPermissionPrompt, showSelection, hideSelection
      case startRecording(Selection), stopRecording(StopReason)
      case notify(OutcomeMessage), terminateApp
  }
  public struct RecorderStateMachine {
      public private(set) var state: RecorderState = .idle
      public init()
      public mutating func handle(_ event: RecorderEvent) -> [RecorderAction]
  }
  ```

- [ ] **Step 1: 写测试**（每个测试从 `.idle` 开始，必要时先发事件推进到目标状态；`sel` 为任意 `Selection`；表中 `.toggle(a, b)` 是 `.toggle(hasPermission: a, hasDiskSpace: b)` 的简写）

  | 测试名 | 起始状态 | 事件 | 期望动作 | 期望新状态 |
  |---|---|---|---|---|
  | `toggleWithoutPermissionPrompts` | idle | `.toggle(false, true)` | `[.showPermissionPrompt]` | idle |
  | `toggleWithoutDiskSpaceNotifies` | idle | `.toggle(true, false)` | `[.notify(OutcomeMessages.diskFullBeforeStart)]` | idle |
  | `toggleStartsSelection` | idle | `.toggle(true, true)` | `[.showSelection]` | selecting |
  | `toggleDuringSelectionCancels` | selecting | `.toggle(true, true)` | `[.hideSelection]` | idle |
  | `cancelSelection` | selecting | `.selectionCancelled` | `[.hideSelection]` | idle |
  | `confirmStartsRecording` | selecting | `.selectionConfirmed(sel)` | `[.hideSelection, .startRecording(sel)]` | recording(sel) |
  | `startFailureReturnsToIdle` | recording | `.recordingStartFailed("x")` | `[.notify(OutcomeMessages.startFailed("x"))]` | idle |
  | `toggleWhileRecordingStops` | recording | `.toggle(true, true)` | `[.stopRecording(.user)]` | finishing(.user) |
  | `systemStopWhileRecording` | recording | `.stopRequested(.diskFull)` | `[.stopRecording(.diskFull)]` | finishing(.diskFull) |
  | `togglesWhileFinishingAreIgnored` | finishing(.user) | `.toggle` ×3、`.stopRequested(.diskFull)` | `[]` 每次 | finishing(.user) |
  | `finishedNotifies` | finishing(.user) | `.finished(o)` | `[.notify(OutcomeMessages.forOutcome(o))]` | idle |
  | `quitWhenIdle` | idle | `.quitRequested` | `[.terminateApp]` | idle |
  | `quitWhileSelecting` | selecting | `.quitRequested` | `[.hideSelection, .terminateApp]` | idle |
  | `quitWhileRecordingSavesFirst` | recording | `.quitRequested` | `[.stopRecording(.quitting)]` | finishing(.quitting) |
  | `finishedAfterQuitTerminates` | finishing(.quitting) | `.finished(o)` | `[.notify(…), .terminateApp]` | idle |
  | `stopEventsOutsideRecordingAreIgnored` | idle、selecting | `.stopRequested(.displayChanged)` | `[]` | 不变 |

  表里未列出的组合一律返回 `[]`、状态不变（加一个 `unlistedEventsAreIgnored` 测试覆盖 idle 下的 `.selectionConfirmed` 和 `.finished`）。

- [ ] **Step 2: 跑测试确认失败**

  Run: `scripts/test.sh --filter RecorderStateMachine`
  Expected: 编译失败。

- [ ] **Step 3: 实现 `RecorderStateMachine`**（一个按 `(state, event)` 分支的 `switch`）

- [ ] **Step 4: 跑测试确认通过**

  Run: 同 Step 2
  Expected: 全部通过。

- [ ] **Step 5: 提交**：`添加录制状态机`

---

### Task 6: 图标图形、菜单栏图标和 App 图标

**Files:**
- Create: `Sources/EchoframeCore/Icon/EchoIcon.swift`、`Sources/IconGenerator/main.swift`
- Create: `Echoframe/MenuBar/StatusIconImage.swift`
- Create: `Echoframe/Resources/Assets.xcassets/Contents.json`、`AppIcon.appiconset/*`（生成）
- Modify: `project.yml`（sources 加 `Echoframe/Resources`）
- Test: `EchoIconTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum EchoIcon {
      public static let designSize: CGFloat = 18
      /// 把设计稿（18×18，y 向下）画进 rect。frameColor 画四个取景角；accentColor 画圆点和两道声波（第二道 55% 不透明）
      public static func draw(in ctx: CGContext, rect: CGRect, yAxisDown: Bool, frameColor: CGColor, accentColor: CGColor)
  }
  // App 内
  enum StatusIconImage {
      static func idle() -> NSImage                  // isTemplate = true，单色
      static func recording() -> NSImage             // NSImage(size:flipped:true){ 取景角用 NSColor.labelColor，强调色 systemRed }，isTemplate = false
  }
  ```
  图形参数照设计文档 4.1 的矢量：取景角路径 `M2 6V3.2Q2 2 3.2 2H6M12 2h2.8Q16 2 16 3.2V6M16 12v2.8q0 1.2-1.2 1.2H12M6 16H3.2Q2 16 2 14.8V12`，线宽 1.5、圆头；圆点中心 (6.6, 9) 半径 1.7；声波 `M9.6 6.4a3.6 3.6 0 0 1 0 5.2`、`M11.9 4.6a6.2 6.2 0 0 1 0 8.8`，线宽 1.4、圆头。

- [ ] **Step 1: 写测试**

  ```swift
  // 渲染到 72×72 的 RGBA 位图（rect = 0,0,72,72，yAxisDown: false 时由函数自己翻转），frame 绿、accent 红
  @Test func dotUsesAccentColor()   { /* 设计坐标 (6.6, 9) 对应像素是红色 */ }
  @Test func cornerUsesFrameColor() { /* 设计坐标 (2, 4) 对应像素是绿色 */ }
  @Test func rightMiddleIsEmpty()   { /* 设计坐标 (15.5, 9) 对应像素透明 */ }
  ```

- [ ] **Step 2: 跑测试确认失败，实现 `EchoIcon.draw`，再跑确认通过**

  Run: `scripts/test.sh --filter EchoIcon`
  Expected: 先编译失败，实现后 3 个通过。

- [ ] **Step 3: 实现 `IconGenerator` 并生成 App 图标**

  用法：`IconGenerator <appiconset 目录>`。1024 底图：边距 100、圆角半径为底板边长的 22.5%，自上而下渐变 `#2B3245` → `#161A24`；图形占底板 60% 居中，取景角白色，强调色 `#FF3B30`。缩放出 macOS 所需 10 张 PNG（16/32/128/256/512 的 1x、2x），写 `Contents.json`。

  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run --package-path Packages/EchoframeCore IconGenerator Echoframe/Resources/Assets.xcassets/AppIcon.appiconset && ls Echoframe/Resources/Assets.xcassets/AppIcon.appiconset | wc -l`
  Expected: `11`（10 张 PNG + Contents.json）。用 Read 工具打开 `icon_512x512@2x.png` 目视确认。

- [ ] **Step 4: 实现 `StatusIconImage`，构建**

  Run: `scripts/build.sh`
  Expected: 构建成功（图标在 Task 7 接到菜单栏后再目视检查）。

- [ ] **Step 5: 提交（两次）**

  1. `EchoIcon` + 测试 + `IconGenerator`：`添加声影图标图形和图标生成工具`
  2. `StatusIconImage`、`Assets.xcassets`、`project.yml`：`添加菜单栏图标和 App 图标`

---

### Task 7: 菜单栏、快捷键、权限、通知、登录项

**Files:**
- Create: `Echoframe/Preferences.swift`、`Echoframe/RecorderController.swift`
- Create: `Echoframe/MenuBar/StatusItemController.swift`
- Create: `Echoframe/System/HotKey.swift`、`Permissions.swift`、`LoginItem.swift`、`Notifier.swift`、`DiskSpace.swift`
- Modify: `Echoframe/AppDelegate.swift`

**Interfaces:**
- Consumes: `RecorderStateMachine`、`RecorderEvent`、`RecorderAction`（Task 5）；`OutcomeMessage`、`OutcomeMessages.hotKeyUnavailable`、`RecordingNaming`（Task 4）；`DiskPolicy`（Task 1）；`StatusIconImage`（Task 6）；`DurationText.clock`
- Produces:
  ```swift
  final class Preferences { var demoMode: Bool }                 // UserDefaults 键 "demoMode"，默认 true
  enum LoginItem { static var isEnabled: Bool; static func setEnabled(_ on: Bool) throws }   // SMAppService.mainApp
  final class HotKey { init?(handler: @escaping () -> Void) }     // ⌥⌘R：keyCode 15（kVK_ANSI_R），cmdKey | optionKey；注册失败返回 nil
  enum Permissions {
      static func hasScreenRecording() -> Bool                    // CGPreflightScreenCaptureAccess
      @MainActor static func presentScreenRecordingPrompt()       // 见 Step 3
  }
  enum DiskSpace { static func availableBytes(at url: URL) -> Int64 }   // volumeAvailableCapacityForImportantUsage；目录不存在时查其父目录
  @MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate { func post(_ message: OutcomeMessage) }
  @MainActor final class StatusItemController {
      init(preferences: Preferences, onToggle: @escaping () -> Void, onQuit: @escaping () -> Void)
      func showIdle()
      func showRecording(elapsed: TimeInterval)
  }
  @MainActor final class RecorderController {
      init(statusItem: StatusItemController, notifier: Notifier, preferences: Preferences)
      func send(_ event: RecorderEvent)     // 交给状态机，依次执行返回的动作
      func toggle()                         // 读权限和磁盘后发 .toggle
      var outputDirectory: URL { get }      // RecordingNaming.outputDirectory(~/Movies)
  }
  ```
  本任务里 `RecorderController` 对 `.showSelection`、`.hideSelection`、`.startRecording`、`.stopRecording` 只打印日志（`os.Logger`，subsystem `local.echoframe.app`），Task 8、9 再接上。

- [ ] **Step 1: 实现 `Preferences`、`LoginItem`、`HotKey`、`DiskSpace`**

- [ ] **Step 2: 实现 `StatusItemController`**

  菜单（`NSMenu`，`autoenablesItems = false`）：
  1. 空闲「开始录制…」/ 录制中「停止录制」，`keyEquivalent "r"`、`[.option, .command]`（仅显示），点击 → `onToggle`
  2. 分隔线
  3. 「演示模式」，勾选状态 = `preferences.demoMode`，录制中 `isEnabled = false`
  4. 「登录时打开」，勾选状态 = `LoginItem.isEnabled`（每次打开菜单时刷新，用 `NSMenuDelegate.menuWillOpen`），切换失败时恢复勾选状态
  5. 分隔线
  6. 「打开「影片/声影」文件夹」：目录不存在先创建，再 `NSWorkspace.shared.open`
  7. 分隔线
  8. 「退出声影」，`keyEquivalent "q"`，→ `onQuit`

  `showIdle()`：按钮图 `StatusIconImage.idle()`，无标题。`showRecording(elapsed:)`：图 `StatusIconImage.recording()`，标题 `DurationText.clock(elapsed)`，用等宽数字字体 `NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .regular)`。

- [ ] **Step 3: 实现 `Permissions.presentScreenRecordingPrompt` 和 `Notifier`**

  `presentScreenRecordingPrompt()`：先调一次 `CGRequestScreenCaptureAccess()`（首次会弹系统提示），再弹 `NSAlert`：
  - messageText：`声影需要屏幕录制权限`
  - informativeText：`录制画面和系统声音都需要这项权限。请在「系统设置 → 隐私与安全性 → 屏幕录制」里打开「声影」。打开后，可能需要退出并重新打开声影才会生效。`
  - 按钮：`打开系统设置`（打开 `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`）、`取消`
  - 弹出前 `NSApp.activate()`。

  `Notifier.post`：第一次调用时 `requestAuthorization(options: [.alert, .sound])`；内容 title/body 取自 `OutcomeMessage`，`revealURL` 放进 `userInfo["revealPath"]`；`willPresent` 返回 `[.banner, .sound]`；`didReceive` 里有 `revealPath` 就 `NSWorkspace.shared.activateFileViewerSelecting([url])`。没给通知权限时静默。

- [ ] **Step 4: 实现 `RecorderController`（日志版）并在 `AppDelegate` 组装**

  `applicationDidFinishLaunching`：建 `Preferences`、`Notifier`、`StatusItemController`（`onToggle` = `controller.toggle`，`onQuit` = `NSApp.terminate(nil)`，退出逻辑全部走 `applicationShouldTerminate`）、`RecorderController`；`HotKey(handler: controller.toggle)` 返回 nil 时 `notifier.post(OutcomeMessages.hotKeyUnavailable)`。`toggle()`：`hasPermission = Permissions.hasScreenRecording()`，`hasDiskSpace = DiskPolicy.hasEnoughSpace(availableBytes: DiskSpace.availableBytes(at: outputDirectory))`。`applicationShouldTerminate`：发 `.quitRequested`；动作里有 `.terminateApp` 才返回 `.terminateNow`，否则返回 `.terminateLater`，等之后的 `.terminateApp` 动作调用 `NSApp.reply(toApplicationShouldTerminate: true)`。

- [ ] **Step 5: 手动验收**

  Run: `scripts/install.sh`
  Expected（逐条确认）：
  - 菜单栏出现取景框声波图标，浅色和深色菜单栏下都清楚；Dock 里没有图标。
  - 菜单内容和顺序与 Step 2 一致；「演示模式」默认勾选；退出再打开后保持上次的勾选。
  - 「登录时打开」勾上后，系统设置 → 通用 → 登录项里出现「声影」；取消勾选后消失。
  - 「打开「影片/声影」文件夹」打开 `~/Movies/声影`。
  - 系统设置里关掉声影的屏幕录制权限后按 ⌥⌘R：弹出 Step 3 的说明窗口，「打开系统设置」跳到屏幕录制页。
  - 打开权限后按 ⌥⌘R：`log stream --predicate 'subsystem == "local.echoframe.app"'` 里看到 `showSelection` 动作。
  - 「退出声影」退出进程。

- [ ] **Step 6: 提交（三次）**

  1. `Preferences`、`LoginItem`、`HotKey`、`DiskSpace`：`添加偏好设置、登录项、全局快捷键和磁盘查询`
  2. `Permissions`、`Notifier`：`添加录屏权限引导和系统通知`
  3. `StatusItemController`、`RecorderController`、`AppDelegate`：`接上菜单栏菜单和录制状态机`

---

### Task 8: 框选遮罩

**Files:**
- Create: `Echoframe/Selection/OverlayWindow.swift`、`SelectionOverlayController.swift`、`SelectionView.swift`
- Modify: `Echoframe/RecorderController.swift`（接上 `.showSelection` / `.hideSelection`）

**Interfaces:**
- Consumes: `CaptureGeometry`、`SelectionEditing`、`SelectionHandle`、`Selection`（Task 3、5）
- Produces:
  ```swift
  /// 无边框、透明、层级 .screenSaver、collectionBehavior [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]、hasShadow = false
  final class OverlayWindow: NSPanel { init(frame: CGRect, acceptsMouse: Bool) }   // acceptsMouse = false 时 ignoresMouseEvents = true；acceptsMouse = true 时可成为 key window
  @MainActor final class SelectionOverlayController {
      init(onConfirm: @escaping (Selection) -> Void, onCancel: @escaping () -> Void)
      func show()     // 每块 NSScreen 一个 OverlayWindow + SelectionView
      func hide()
  }
  ```

- [ ] **Step 1: 实现 `OverlayWindow`**

- [ ] **Step 2: 实现 `SelectionView`（`isFlipped = true`）**

  - 整块画 45% 黑；有选区时把选区挖空（even-odd 路径），选区画 1.5 pt 白边、四角 7×7 白色手柄。
  - 选区左上角外侧显示 `"\(w) × \(h)"`，`w, h = CaptureGeometry.outputPixelSize(for: 选区, scale: window.backingScaleFactor)`。
  - 鼠标：按在手柄上 → `SelectionEditing.resize`；按在选区内 → `move`；按在其他地方 → 重新框选（`rect(from:to:within:)`）。松开时移动距离 ≤ `clickTolerance` 且原来没有选区 → 选区 = 整块屏幕（`bounds`）。松开后选区不满足 `CaptureGeometry.isAcceptable` → 清空选区，继续等待。
  - 有选区时选区下方居中两个按钮「取消 Esc」「● 开始 ↩」（选区太靠下时放到选区内底部）。
  - 键盘：Esc → `onCancel`；回车且有选区 → 确认。光标为十字（`NSCursor.crosshair`，`resetCursorRects`）。
  - 在一块屏幕上开始拖动后，清空其他屏幕上的选区。

- [ ] **Step 3: 实现 `SelectionOverlayController`，确认时构造 `Selection`**

  `rectInDisplay = CaptureGeometry.pixelAligned(选区, scale:)`，`displayID` 取 `screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]`，`screenFrame = screen.frame`，`scale = screen.backingScaleFactor`。`show()` 时 `NSApp.activate()`，让鼠标所在屏幕的窗口成为 key window。

- [ ] **Step 4: 接到 `RecorderController`**：`.showSelection` → `show()`；`.hideSelection` → `hide()`；确认 → `send(.selectionConfirmed)`；取消 → `send(.selectionCancelled)`。

- [ ] **Step 5: 手动验收**

  Run: `scripts/install.sh`
  Expected：
  - ⌥⌘R：所有屏幕变暗，十字光标；拖出的框内恢复亮度，尺寸标签在 Retina 屏上是点数的 2 倍，且是偶数。
  - 拖四角能调大小，框内拖动能整体移动且不出屏，框外拖动重新框选。
  - 点一下不拖：整块屏幕被选中。拖一个 20×20 的小框：被忽略。
  - Esc、「取消」、再按 ⌥⌘R 都能取消；回车、「开始」→ 日志里看到 `startRecording`，`rectInDisplay` 与框选位置一致。
  - **全屏验证**：Chrome 或 Safari 打开撒野摩托并进入全屏，按 ⌥⌘R，遮罩出现在全屏画面上，可以框选和确认。如果遮罩不出现，停下来报告（这是设计文档要求最先验证的风险之一）。
  - 有副屏时：两块屏都变暗，在副屏上框选，日志里的 `displayID` 是副屏的。

- [ ] **Step 6: 提交**：`添加框选遮罩`

---

### Task 9: 录制管线贯通

**Files:**
- Create: `Echoframe/Recording/CaptureSession.swift`、`Echoframe/Recording/RecordingFrameWindow.swift`
- Modify: `Echoframe/RecorderController.swift`

**Interfaces:**
- Consumes: `MovieWriter`、`MovieWriter.recordingContainer`、`Remuxer`（如有）、`EncodingSettings`（Task 2）；`CaptureGeometry`（Task 3）；`RecordingNaming`、`RecordingOutcome`（Task 4）；`OverlayWindow`（Task 8）
- Produces:
  ```swift
  final class CaptureSession: NSObject, SCStreamOutput, SCStreamDelegate {
      init(selection: Selection, showsCursor: Bool, excludedWindowNumbers: [CGWindowID],
           writer: MovieWriter, onError: @escaping @MainActor (String) -> Void)
      func start() async throws
      func stop() async
  }
  @MainActor final class RecordingFrameWindow {
      init(selectionGlobalRect: CGRect)    // 窗口 = 选区向外扩 4 pt；在选区外侧画 2 pt systemRed 虚线（6 实 4 空）
      var windowNumber: CGWindowID { get }
      func show(); func close()
  }
  ```

- [ ] **Step 1: 实现 `CaptureSession`**

  - `SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)` 取内容；按 `displayID` 找 `SCDisplay`，找不到就抛错，错误文字为 `显示器不可用`。
  - `SCContentFilter(display:excludingWindows:)`：排除 `windowID` 在 `excludedWindowNumbers` 里的 `SCWindow`。
  - `SCStreamConfiguration`：`sourceRect = selection.rectInDisplay`；`width/height = CaptureGeometry.outputPixelSize(for: rectInDisplay, scale: selection.scale)`；`minimumFrameInterval = CMTime(value: 1, timescale: 60)`；`showsCursor = showsCursor`；`capturesAudio = true`；`excludesCurrentProcessAudio = true`；`sampleRate = 48_000`；`channelCount = 2`；`pixelFormat = kCVPixelFormatType_32BGRA`；`queueDepth = 6`。
  - 画面和声音输出加到同一个串行队列（`DispatchQueue(label: "local.echoframe.capture")`）；画面只把附件里 `SCStreamFrameInfo.status == .complete` 的样本交给 `writer.appendVideo`。
  - `stream(_:didStopWithError:)` → 主线程 `onError(error.localizedDescription)`。

- [ ] **Step 2: 实现 `RecordingFrameWindow`**（基于 `OverlayWindow(acceptsMouse: false)`）

- [ ] **Step 3: 在 `RecorderController` 里接上开始和停止**

  `.startRecording(sel)`：
  1. 建保存目录；`url = RecordingNaming.uniqueFileURL(in:baseName:pathExtension:)`，`baseName` 用当前时间，扩展名取 `MovieWriter.recordingContainer.rawValue`；
  2. `(w, h) = CaptureGeometry.outputPixelSize(...)`，`writer = try MovieWriter(url:container:width:height:)`；
  3. 显示 `RecordingFrameWindow`（全局 rect = `CaptureGeometry.globalRect(fromDisplayLocal:screenFrame:)`）；
  4. `CaptureSession(selection:, showsCursor: preferences.demoMode, excludedWindowNumbers: [frame.windowNumber], writer:, onError: { send(.stopRequested(.captureError($0))) })`，`try await start()`；任何一步抛错 → 关窗口、`send(.recordingStartFailed(error.localizedDescription))`；
  5. 成功后记下开始时刻，起 1 秒定时器（`RunLoop.main`，`.common` 模式）调 `statusItem.showRecording(elapsed:)`；第一次立刻调用一次显示 `00:00`。

  `.stopRecording(reason)`：停定时器，`await capture.stop()`，关红框，`result = try await writer.finish()`；容器是 `.mov` 时 `Remuxer.remuxToMP4` 到同名 `.mp4`；`statusItem.showIdle()`；`send(.finished(RecordingOutcome(fileURL: result?.url（或转换后的 mp4）, duration: result?.duration ?? 0, reason: reason)))`。`finish` 抛错时 `fileURL` 为 nil。

- [ ] **Step 4: 手动验收（端到端）**

  Run: `scripts/install.sh`
  Expected：
  - ⌥⌘R → 框选 800×600 pt → 回车：菜单栏图标圆点和声波变红，时长从 00:00 走；选区外侧出现红色虚线框。
  - 在选区里播放一段带声音的网页视频 10 秒，再按 ⌥⌘R：图标恢复，弹出通知「声影 · 已保存（10 秒）」，点通知在访达里选中 `~/Movies/声影/Echoframe-….mp4`。
  - `mdls -name kMDItemPixelWidth -name kMDItemPixelHeight -name kMDItemCodecs <文件>`：1600 × 1200，编码含 H.264 和 AAC。
  - QuickTime 播放：有声音，没有红框，有鼠标指针（演示模式开）；文字清晰。
  - 关掉演示模式再录一段：视频里没有指针。
  - **全屏游戏帧率**：浏览器全屏打开撒野摩托，先不录看帧率（游戏内或 Chrome 的 FPS 计数），再框选整块屏幕录 1 分钟；帧率下降不超过 5%。超过就停下来报告。
  - 录制时活动监视器：1920×1080 像素选区下声影 CPU < 15%、内存 < 200 MB。

- [ ] **Step 5: 提交（两次）**

  1. `CaptureSession`、`RecordingFrameWindow`：`添加屏幕录制会话和录制范围红框`
  2. `RecorderController`：`接通开始和停止录制`

---

### Task 10: 演示模式的点击标记

**Files:**
- Create: `Echoframe/Recording/ClickHighlighter.swift`
- Modify: `Echoframe/RecorderController.swift`

**Interfaces:**
- Consumes: `OverlayWindow`（Task 8）；`RecorderController` 的开始/停止流程（Task 9）
- Produces:
  ```swift
  @MainActor final class ClickHighlighter {
      init(selectionGlobalRect: CGRect)   // 窗口正好盖住选区，OverlayWindow(acceptsMouse: false)
      func start()                        // 装全局 + 本地监听 [.leftMouseDown, .rightMouseDown]，显示窗口
      func stop()                         // 移除监听，关窗口
  }
  ```

- [ ] **Step 1: 实现 `ClickHighlighter`**

  点击位置取 `NSEvent.mouseLocation`（全局），不在选区内忽略。每次点击加一个 `CAShapeLayer` 圆：起始直径 16 pt、终止 36 pt，线宽 2.5 pt，描边为 `systemYellow`（左键）/ `systemBlue`（右键），填充同色 25% 不透明；0.4 秒内同时放大和淡出（`CABasicAnimation` 组，`easeOut`），结束后移除图层。

- [ ] **Step 2: 接到 `RecorderController`**

  `.startRecording`：`preferences.demoMode` 为真时，在 `CaptureSession.start()` 之前建 `ClickHighlighter` 并 `start()`；它的窗口**不放进** `excludedWindowNumbers`。`.stopRecording` 和开始失败时 `stop()`。

- [ ] **Step 3: 手动验收**

  Run: `scripts/install.sh`
  Expected：
  - 演示模式开：录一段，期间在选区内左键点 3 次、右键点 2 次、选区外点 2 次。屏幕上选区内出现黄圈 3 次、蓝圈 2 次，选区外没有；视频里同样位置出现同样的圈。点击仍然正常作用到下面的应用。
  - 演示模式关：同样操作，屏幕上和视频里都没有圈，也没有指针。
  - 录制中菜单里「演示模式」是灰的。

- [ ] **Step 4: 提交**：`添加演示模式的点击标记`

---

### Task 11: 出问题时自动停止并保存

**Files:**
- Create: `Echoframe/System/SystemEvents.swift`
- Modify: `Echoframe/RecorderController.swift`

**Interfaces:**
- Consumes: `DiskPolicy`、`DiskSpace`、`StopReason`、`Selection.screenFrame/scale/displayID`
- Produces:
  ```swift
  @MainActor final class SystemEvents {
      var onScreenParametersChanged: (() -> Void)?   // NSApplication.didChangeScreenParametersNotification
      var onSleepOrLock: (() -> Void)?               // NSWorkspace.willSleepNotification、screensDidSleepNotification、
                                                      // 分布式通知 "com.apple.screenIsLocked"
      func start(); func stop()
  }
  ```

- [ ] **Step 1: 实现 `SystemEvents`**

- [ ] **Step 2: 在 `RecorderController` 录制期间接上**

  - 开始录制成功后 `systemEvents.start()`，停止时 `stop()`。
  - `onScreenParametersChanged`：找 `displayID` 相同的 `NSScreen`；找不到，或 `frame != selection.screenFrame`，或 `backingScaleFactor != selection.scale` → `send(.stopRequested(.displayChanged))`。
  - `onSleepOrLock` → `send(.stopRequested(.sleepOrLock))`。
  - 磁盘：录制期间每 `DiskPolicy.checkInterval` 秒查一次，不够 → `send(.stopRequested(.diskFull))`。
  - `CaptureSession` 的 `onError` 在 Task 9 已接 `.captureError`；`MovieWriter` 的写入失败（`writer.status == .failed`，在追加时发现）也走同一路径：`MovieWriter` 增加 `public var onFailure: ((String) -> Void)?`，在追加时发现失败只回调一次。为此给 Task 2 的测试文件加一个测试 `failureIsReportedOnce`：写入目标目录在开始后被删除（`try FileManager.default.removeItem`）并继续追加 2 秒画面 → `onFailure` 恰好被调用 1 次（若删除目录不能让 AVAssetWriter 失败，改为向只读目录写入，构造时就抛错，并把测试改为 `initThrowsForUnwritableDirectory`）。

- [ ] **Step 3: 跑单元测试**

  Run: `scripts/test.sh`
  Expected: 全部通过。

- [ ] **Step 4: 手动验收**

  Run: `scripts/install.sh`
  Expected（每项都要：录制停止、文件能播放、收到对应标题的通知）：
  - 录制中 ⌃⌘Q 锁屏 →「声影 · 屏幕锁定或睡眠，已停止录制」。
  - 录制中在系统设置 → 显示器里改分辨率 →「声影 · 屏幕设置有变化，已停止录制」。
  - 有副屏时，在副屏上录制中拔掉副屏 → 同上或「录制出错」，文件能播放。
  - 录制中从菜单退出 → 先收到「已保存」通知，再退出。
  - 磁盘不足（用 `hdiutil create -size 1100m -fs APFS -volname EFTest /tmp/eftest.dmg && hdiutil attach /tmp/eftest.dmg`，临时把 `RecorderController.outputDirectory` 指到 `/Volumes/EFTest` 的调试构建；录制到剩余 < 1 GB）→「声影 · 磁盘空间不足，已停止录制」。验证后恢复代码、卸载并删除镜像。
  - 录制中用活动监视器强制退出声影 → 文件能在 QuickTime 打开，只缺最后约 5 秒。

- [ ] **Step 5: 提交（两次）**

  1. `MovieWriter.onFailure` + 测试：`MovieWriter 写入失败时回调`
  2. `SystemEvents`、`RecorderController`：`录制中遇到锁屏、显示器变化、磁盘不足时自动保存`

---

### Task 12: 按设计文档验收

**Files:**
- Create: `docs/superpowers/acceptance/2026-12-09-echoframe-v1.md`

- [ ] **Step 1: 跑全部单元测试并安装 Release 版**

  Run: `scripts/test.sh && scripts/install.sh`
  Expected: 测试全部通过，声影启动。

- [ ] **Step 2: 按设计文档第 6 节逐条实测**，每条在验收文档里记：测法、实测数值或现象、通过/不通过。音画同步：录一段在选区内播放的拍手视频，用 QuickTime 逐帧找到手合上那一帧，再对照音频波形峰值，偏差 < 50 ms。连续录 30 分钟测 3 次。

- [ ] **Step 3: 有不通过的项**：停下来，把不通过的项和现象报告给用户，不自行改设计。

- [ ] **Step 4: 提交**：`记录声影第一版验收结果`
