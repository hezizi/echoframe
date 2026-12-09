#!/bin/bash
# 生成 Xcode 项目并构建声影。CONFIG=Release 构建发布版，默认 Debug。
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate --quiet
xcodebuild -project Echoframe.xcodeproj -scheme Echoframe \
  -configuration "${CONFIG:-Debug}" -derivedDataPath build \
  -allowProvisioningUpdates -quiet build
