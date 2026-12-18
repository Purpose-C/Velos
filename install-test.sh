#!/bin/zsh
# 编译并安装「Velos 测试版」，然后打开。旧的测试版移到废纸篓，正式版不动（但会先退出，免得两个版本抢快捷键）
# 用法：./install-test.sh
set -euo pipefail
cd "${0:A:h}"

APP="/Applications/Velos 测试版.app"

# 开编译优化：不开的话长截图会卡、会拼出重复的内容
VELOS_OPTIMIZE=1 ./build.sh debug
codesign --verify --deep --strict build/Velos.app

pkill -x Velos 2>/dev/null && sleep 0.5 || true
if [[ -d "$APP" ]]; then mv "$APP" "$HOME/.Trash/Velos 测试版（旧版 $(date +%Y%m%d-%H%M%S)）.app"; fi
ditto build/Velos.app "$APP"
open "$APP"
echo "✓ 已安装并打开：$APP"
