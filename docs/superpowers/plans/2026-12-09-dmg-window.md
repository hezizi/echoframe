# DMG 安装窗口 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 双击 DMG 打开一个深色、带取景角和声波引导的安装窗口，图标名字在浅色、深色模式下都看得清。

**Architecture:** Swift 可执行目标 `DMGBackgroundGenerator` 按 `EchoIcon` 的画法画 1x/2x 背景 PNG，提交进仓库；`scripts/release.sh` 改用 dmgbuild（装在 `build/dmgbuild-venv`）按 `scripts/dmg-settings.py` 写窗口布局并打包。

**Tech Stack:** Swift 6 / CoreGraphics / CoreText，Python 3 + dmgbuild 2.0.0，hdiutil。

**Spec:** `docs/superpowers/specs/2026-12-09-dmg-window-design.md`

## Global Constraints

- 背景色沿用图标底板渐变 #2B3245 → #161A24；取景角白色，圆点和声波 #FF3B30。
- 文案原样：顶部"把「声影」拖进「应用程序」"，底部"装好后按 ⌥⌘R 开始录制"。
- DMG 内容不变：Echoframe.app、Applications 链接、打不开时看这里.txt；卷名"声影 <版本>"，文件名 `dist/Echoframe-<版本>.dmg`。
- dmgbuild 固定 2.0.0，只装进 `build/dmgbuild-venv`。
- release.sh 原有的签名、strip、本机路径检查保持不动。

## Review Focus

- 浅色模式下图标名字（黑字）落在光带上，可读 —— 任务 3 挂载截图检查。
- 深色模式下图标名字（白字）同样可读 —— 任务 3 挂载截图检查。
- 视网膜屏背景清晰、不模糊 —— 任务 3 检查 DMG 里的背景是多分辨率 TIFF。
- 第一次在新机器上跑 release.sh（venv 不存在）能自动建好 —— 任务 2 删掉 venv 后重跑。
- 光带位置和 Finder 实际画名字的位置对齐（名字中线在图标中心下方约 80 点） —— 任务 3 截图比对，偏了回任务 1 调坐标。

---

### Task 1: 背景图生成器

**Files:**
- Create: `Packages/EchoframeCore/Sources/DMGBackgroundGenerator/main.swift`
- Modify: `Packages/EchoframeCore/Package.swift`（加 `.executableTarget(name: "DMGBackgroundGenerator", dependencies: ["EchoframeCore"])`）
- Create（生成物，提交）: `scripts/dmg/background.png`（640×560）、`scripts/dmg/background@2x.png`（1280×1120）

**Interfaces:**
- Produces: `swift run DMGBackgroundGenerator <输出目录>` 写出上述两张 PNG；布局常量（背景 640×560，窗口可视区约 640×500，图标 120，声影中心 (170,200)，应用程序中心 (470,200)，说明文件中心 (540,360)，坐标原点左上）与任务 2 的 dmg-settings.py 一致。

- [ ] **Step 1:** 写生成器：渐变底；白色取景角框住声影的图标和名字（和 `EchoIcon` 同款圆角折线）；两图标之间红点 + 4 道逐渐变淡的声波弧；顶部标题、底部提示用 CoreText 绘制（PingFang SC）；名字那一行画柔边横向光带（#6E7790，黑字白字对比度都约 4.5）。
- [ ] **Step 2:** 运行 `cd Packages/EchoframeCore && swift run DMGBackgroundGenerator ../../scripts/dmg`，预期打印已生成两张图；用 Read 看 PNG 确认画面。
- [ ] **Step 3:** `scripts/test.sh` 通过（包结构变动不影响已有测试）。

### Task 2: release.sh 改用 dmgbuild

**Files:**
- Create: `scripts/dmg-settings.py`
- Modify: `scripts/release.sh`（替换 `ln -s /Applications` 和 `hdiutil create` 两段）

**Interfaces:**
- Consumes: 任务 1 的 PNG 和布局常量。
- Produces: `dmgbuild -s scripts/dmg-settings.py -D app=<路径> -D readme=<路径> -D background=<png> "声影 <版本>" <dmg>`。

- [ ] **Step 1:** dmg-settings.py：`format='UDZO'`，`filesystem='APFS'`，files = app + readme，`symlinks={'Applications': '/Applications'}`，`icon_locations` 按任务 1 坐标，`window_rect=((200,300),(640,528))`（屏幕左下原点；高度含标题栏约 28），`icon_size=120`，`text_size=13`，隐藏工具栏/侧边栏/状态栏/路径栏。背景用 PNG 时 dmgbuild 自动合成 @2x，否则在 release.sh 里先 `tiffutil -cathidpicheck` 合成 TIFF。
- [ ] **Step 2:** release.sh：`build/dmgbuild-venv/bin/dmgbuild` 不存在就 `python3 -m venv` 并 `pip install dmgbuild==2.0.0`。
- [ ] **Step 3:** `rm -rf build/dmgbuild-venv && scripts/release.sh`，预期打印"已生成 dist/Echoframe-<版本>.dmg"和 sha256。

### Task 3: 挂载检查并调整

- [ ] **Step 1:** `hdiutil attach` 打开 DMG，在浅色、深色模式下各截图。
- [ ] **Step 2:** 对照 Review Focus 检查；光带不对齐或观感不好时改任务 1/2 的坐标，重新生成重打包。
- [ ] **Step 3:** README 开发部分注明 release.sh 第一次会联网安装 dmgbuild，以及背景图怎么重新生成。
- [ ] **Step 4:** 按类型拆分提交：设计文档；背景生成器 + 图片；release.sh + dmg-settings.py + README。
