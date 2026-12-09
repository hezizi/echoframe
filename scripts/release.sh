#!/bin/bash
# 构建 Release 版并打包成 dist/Echoframe-<版本>.dmg，用来上传到 GitHub Releases。
# 版本号取自 Config/Base.xcconfig 的 MARKETING_VERSION。
# 没有 Developer ID 签名和公证，用匿名签名：别人下载后第一次打开会被系统拦下，打开方法见 DMG 里的说明和 README。
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(sed -n 's/^MARKETING_VERSION *= *//p' Config/Base.xcconfig)
if [ -z "$version" ]; then
  echo "Config/Base.xcconfig 里没有 MARKETING_VERSION" >&2
  exit 1
fi

CONFIG=Release scripts/build.sh
app=build/Build/Products/Release/Echoframe.app

built=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
if [ "$built" != "$version" ]; then
  echo "构建出的版本是 $built，和 MARKETING_VERSION $version 不一致" >&2
  exit 1
fi
codesign --verify --deep --strict "$app"

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/Echoframe.app"

# 去掉调试符号（里面有构建机上的源码路径），再用匿名签名替换个人团队签名（证书里有邮箱和姓名）。
# 匿名签名每次构建都不同，用户更新后要重新打开屏幕录制权限。
exe="$staging/Echoframe.app/Contents/MacOS/Echoframe"
strip -S -x "$exe"
codesign --force --sign - "$staging/Echoframe.app"
codesign --verify --strict "$staging/Echoframe.app"
if codesign -dvv "$staging/Echoframe.app" 2>&1 | grep -q '^Authority='; then
  echo "签名里还有证书信息" >&2
  exit 1
fi
if grep -aqF "$HOME" "$exe"; then
  echo "程序里还有本机路径 $HOME" >&2
  exit 1
fi

cat > "$staging/打不开时看这里.txt" <<'EOF'
声影没有经过苹果公证，第一次打开会提示无法验证开发者。

1. 把「声影」拖进「应用程序」文件夹。
2. 双击打开，看到提示后点「完成」。
3. 打开 系统设置 → 隐私与安全性，拉到最下面，点「仍要打开」，再输入密码确认。

也可以在终端里运行下面这行，然后正常双击打开：

xattr -dr com.apple.quarantine /Applications/Echoframe.app

更新到新版后，屏幕录制权限需要重新打开：
在 系统设置 → 隐私与安全性 → 屏幕录制 里，把「声影」先关掉再打开，然后退出并重新打开声影。
EOF

# 用 dmgbuild 写 Finder 窗口布局和背景图，第一次运行时装进 build/dmgbuild-venv。
dmgbuild=build/dmgbuild-venv/bin/dmgbuild
if [ ! -x "$dmgbuild" ]; then
  python3 -m venv build/dmgbuild-venv
  build/dmgbuild-venv/bin/pip install --quiet --disable-pip-version-check dmgbuild==2.0.0
fi

mkdir -p dist
dmg="dist/Echoframe-$version.dmg"
rm -f "$dmg"
"$dmgbuild" -s scripts/dmg-settings.py \
  -D app="$staging/Echoframe.app" \
  -D readme="$staging/打不开时看这里.txt" \
  -D background=scripts/dmg/background.png \
  "声影 $version" "$dmg" >/dev/null

echo "已生成 $dmg"
shasum -a 256 "$dmg"
