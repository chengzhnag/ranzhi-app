#!/usr/bin/env bash
# 把 keystore 文件转成 base64 字符串，用于填入 GitHub Secrets 的 KEYSTORE_BASE64。
# 用法：
#   chmod +x scripts/keystore_to_base64.sh
#   ./scripts/keystore_to_base64.sh /path/to/ranzhi-release.jks
#
# 脚本会把结果写入 keystore_base64.txt 并复制到剪贴板（若系统支持），
# 请复制粘贴到 GitHub 仓库 Settings → Secrets and variables → Actions → New repository secret。
# ⚠️ 输出的是敏感信息，用完请删除 keystore_base64.txt！

set -e

if [ -z "$1" ]; then
  echo "用法: $0 <keystore.jks 路径>"
  exit 1
fi

KEYSTORE_PATH="$1"
if [ ! -f "$KEYSTORE_PATH" ]; then
  echo "错误: 找不到文件 $KEYSTORE_PATH"
  exit 1
fi

OUT="keystore_base64.txt"
base64 -w 0 "$KEYSTORE_PATH" > "$OUT"
echo "已生成 $OUT（内容即为 KEYSTORE_BASE64 的值）"

# macOS 复制到剪贴板
if command -v pbcopy >/dev/null 2>&1; then
  pbcopy < "$OUT"
  echo "已复制到剪贴板（macOS）"
# Linux 部分发行版
elif command -v xclip >/dev/null 2>&1; then
  xclip -selection clipboard < "$OUT"
  echo "已复制到剪贴板（Linux）"
fi

echo "⚠️ 用完请删除: rm -f $OUT"
