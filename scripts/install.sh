#!/bin/bash
# 构建 Release 版，装到 /Applications 并打开。
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG=Release scripts/build.sh
pkill -x Echoframe || true
ditto build/Build/Products/Release/Echoframe.app /Applications/Echoframe.app
open /Applications/Echoframe.app
