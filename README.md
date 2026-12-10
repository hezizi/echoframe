<p align="center">
  <img src="Echoframe/Resources/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="128" height="128" alt="声影图标">
</p>

# 声影 Echoframe

macOS 菜单栏录屏小工具。按 ⌥⌘R，拖一个框，回车，就能把这块画面连同电脑里正在播放的声音录成 MP4。

macOS 自带的录屏（⌘⇧5）录不到系统声音，要录就得装虚拟声卡或者开 OBS。声影只做"框选 + 系统声音 + 直接出 MP4"这一件事，不用任何设置。

- 录游戏：只录画面和声音，60 帧。
- 录操作演示：录进鼠标指针，每次点击会出现一个圆圈，看的人知道你点了哪里。

## 系统要求

- Apple Silicon 的 Mac，macOS 27 及以上

## 下载安装

1. 在 [Releases](https://github.com/hezizi/echoframe/releases) 下载最新的 `Echoframe-版本号.dmg`，双击打开。
2. 把「声影」拖进「应用程序」文件夹。
3. 第一次打开会提示无法验证开发者，因为声影没有经过苹果公证。点「完成」，然后打开 系统设置 → 隐私与安全性，拉到最下面点「仍要打开」，输入密码确认。

   也可以在终端里运行这行，然后正常双击打开：

   ```bash
   xattr -dr com.apple.quarantine /Applications/Echoframe.app
   ```

更新时下载新的 DMG，同样拖进「应用程序」替换旧版，第一次打开同样要点「仍要打开」。声影不会自动检查更新。

1.0.1 及更早的版本用的是匿名签名，每个版本的签名都不同；之后的版本改用固定的开发者证书签名。所以**从 1.0.1 及更早的版本更新时，屏幕录制权限需要重新打开一次**，以后再更新就不用了：系统设置里「声影」的开关可能还显示为打开，但已经失效。把它关掉再打开，然后退出并重新打开声影。如果还是一直提示要权限，在终端里清掉旧的授权，再按 ⌥⌘R 重新授权：

```bash
tccutil reset ScreenCapture io.github.hezizi.echoframe
```

## 从源码安装

需要完整的 Xcode（App Store 免费下载）和 Homebrew。

1. 打开 Xcode → Settings → Accounts，登录 Apple ID，出现 "Personal Team" 即可。
2. 查出个人团队的 10 位 ID：

   ```bash
   security find-identity -v -p codesigning
   ```

   输出形如 `Apple Development: … (XXXXXXXXXX)`。如果列表是空的，第一次构建时 Xcode 会自动创建证书，之后再查。

3. 把团队 ID 写进本地配置（这个文件不进 git）：

   ```bash
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   然后把 `Config/Local.xcconfig` 里的 `XXXXXXXXXX` 换成你的团队 ID。

4. 安装 XcodeGen：

   ```bash
   brew install xcodegen
   ```

5. 构建并安装到「应用程序」，装好后会自动打开：

   ```bash
   scripts/install.sh
   ```

之后改了代码，再跑一次 `scripts/install.sh` 就是更新。用固定的个人团队签名，屏幕录制权限在重新编译后不会丢。

## 第一次使用

1. 菜单栏会出现一个取景框图标（四个角，中间一个圆点带两道声波）。Dock 里没有声影。
2. 按 ⌥⌘R，系统会弹出屏幕录制权限提示。
3. 到「系统设置 → 隐私与安全性 → 屏幕录制」里打开「声影」。如果系统提示，退出声影再重新打开。
4. 再按 ⌥⌘R，屏幕变暗、光标变成十字，就可以开始录了。

以后如果权限被关掉，按 ⌥⌘R 会弹出声影的说明窗口，点「打开系统设置」直接跳到对应页面。

macOS 大约每月会弹窗问一次是否继续允许声影录屏，点允许即可。

## 录制

### 开始

1. 按 **⌥⌘R**，或者点菜单栏图标 →「开始录制…」。
2. 所有屏幕变暗。在要录的屏幕上拖一个框：
   - 框里恢复原来的亮度，左上角显示录出来的视频尺寸（像素）。
   - 拖四个角调整大小，最小 32×32。
   - 在框里拖动可以整体移动，在框外拖会重新框一个。
   - **点一下不拖**，选中整块屏幕。
3. 按 **回车** 或点「● 开始」开始录制。按 **Esc**、点「取消」或再按一次 ⌥⌘R 取消。

开始录制后，焦点会回到你原来在用的应用，用键盘玩的游戏可以直接接着玩。

### 录制中

- 菜单栏图标的圆点和声波变红，旁边显示已录时长。
- 选区外侧有一圈红色虚线，提示录制范围。这圈虚线不会录进视频。整屏录制时没有虚线。
- 录电脑里播放的所有声音，声影自己的声音除外。不录麦克风。
- 没有时长上限。

### 停止

再按 **⌥⌘R**，或者点菜单栏图标 →「停止录制」。右上角会弹出通知「声影 · 已保存（时长）」，点通知会在访达里选中这个文件。

## 演示模式

菜单里的「演示模式」开关，默认打开：

| | 打开（录操作演示） | 关闭（录游戏） |
|---|---|---|
| 鼠标指针 | 录进视频 | 不录 |
| 点击标记 | 选区内每次点击出现一个圆圈：左键黄色，右键蓝色 | 没有 |

圆圈画在屏幕上，你看到的就是视频里的样子，点击照常作用到下面的应用。录制中不能切换，录游戏前记得先关掉。

## 菜单

| 菜单项 | 作用 |
|---|---|
| 开始录制… / 停止录制 ⌥⌘R | 同快捷键 |
| 演示模式 | 见上一节，退出后保持上次的设置 |
| 登录时打开 | 开机登录后自动启动声影 |
| 打开「影片/声影」文件夹 | 在访达里打开保存位置 |
| 退出声影 ⌘Q | 录制中退出会先保存，再退出 |

## 录好的视频

- 位置：`~/Movies/声影/`，访达里显示为「影片/声影」。
- 文件名：`Echoframe-20261209-153012.mp4`，是开始录制的时间。
- 格式：H.264 视频 + AAC 立体声，QuickTime、微信、浏览器都能直接播放。
- 尺寸：等于选区在屏幕上的实际像素。Retina 屏上是框选点数的 2 倍，文字很清楚。选区超过 4096×2304 像素时会等比缩小。

录制时先写成 `.mov`，停止后不重新编码、直接转成 `.mp4`，转换不到一秒。

## 出问题时

| 情况 | 声影会怎样 |
|---|---|
| 录制中锁屏或电脑睡眠 | 停止并保存，通知「屏幕锁定或睡眠，已停止录制」 |
| 录制中改了显示器分辨率 | 停止并保存，通知「屏幕设置有变化，已停止录制」 |
| 录制中拔掉了所在的显示器 | 停止并保存，通知写明原因 |
| 磁盘剩余不到 1 GB | 不开始录制；录制中则停止并保存 |
| 写文件出错 | 停止并保存已录的部分，通知写明原因 |
| 声影崩溃或被强制退出 | 不会弹通知。保存文件夹里会留下一个 `.mov`，能播放，只缺最后几秒 |
| 关机或注销时正在保存 | 等保存完再退出 |
| 刚开始就停止，还没录到画面 | 通知「没有录到画面」，不留文件 |

## 已知限制

- Netflix 这类有版权保护的视频，录出来那块是黑的，这是系统的限制。
- 微信、邮件等通知的提示音也会被录进去。录之前打开勿扰模式可以避开。
- 选区只能在一块屏幕内，不能跨屏。
- 不录麦克风，不能暂停，没有剪辑功能。剪头尾可以用 QuickTime（编辑 → 修剪）。
- ⌥⌘R 不能自定义。如果被其他应用占用，声影启动时会发通知，这时可以从菜单栏开始录制。

## 开发

```bash
scripts/test.sh      # 单元测试（Swift 包 EchoframeCore）
scripts/build.sh     # 生成 Xcode 项目并构建 Debug 版；CONFIG=Release 构建发布版
scripts/install.sh   # 构建 Release 版，装到 /Applications 并打开
scripts/release.sh   # 构建 Release 版，打包成 dist/Echoframe-版本号.dmg
```

DMG 打开后的窗口布局由 [dmgbuild](https://github.com/dmgbuild/dmgbuild) 写入，配置在 `scripts/dmg-settings.py`。`scripts/release.sh` 第一次运行时会联网把它装进 `build/dmgbuild-venv`。窗口背景图 `scripts/dmg/background*.png` 由程序生成，改了图案或布局后重新生成：

```bash
cd Packages/EchoframeCore && swift run DMGBackgroundGenerator ../../scripts/dmg
```

背景里的图标位置要和 `scripts/dmg-settings.py` 的 `icon_locations` 保持一致。

发新版：

1. 改 `Config/Base.xcconfig` 里的 `MARKETING_VERSION`，`CURRENT_PROJECT_VERSION` 加 1，提交。
2. 运行 `scripts/release.sh`。
3. 打 tag（如 `v1.0.0`）并推送，在 GitHub 上新建 Release，选这个 tag，把 DMG 拖进附件。

`Echoframe.xcodeproj` 由 XcodeGen 根据 `project.yml` 生成，不进 git。想用 Xcode 调试时，先跑一次 `scripts/build.sh` 或 `xcodegen generate`，再打开它。

目录结构：

```
Packages/EchoframeCore/   不依赖界面的逻辑，全部有单元测试
  Geometry/               选区坐标换算、拖框和调角
  Output/                 文件命名、编码参数、通知文案、磁盘阈值
  Recording/              MovieWriter（写视频）、Remuxer（MOV 转 MP4）
  State/                  录制状态机
  Permission/             没有屏幕录制权限时的提示步骤
  Icon/                   图标图形（菜单栏和 App 图标共用）
Echoframe/                AppKit 应用
  MenuBar/                菜单栏图标和菜单
  Selection/              框选遮罩
  Recording/              ScreenCaptureKit 录制、红框、点击圆圈
  System/                 快捷键、权限、通知、登录项、系统事件
docs/superpowers/         设计文档、实现计划、验收记录
```

调试时可以看声影的日志：

```bash
/usr/bin/log stream --level info --predicate 'subsystem == "io.github.hezizi.echoframe"'
```

写视频出错时，日志里会有完整的错误链和最近 30 次写入的记录。
