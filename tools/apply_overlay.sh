#!/usr/bin/env bash
# 把本仓库的补丁、CNE 兼容层和转换数据叠到上游 FunkinCrew/Funkin 源码树上（Linux / macOS 版，供 Android CI 使用）。
#   ./tools/apply_overlay.sh /path/to/engine
set -euo pipefail

ENGINE="${1:?用法: apply_overlay.sh <engine-root>}"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE="$(cd "$ENGINE" && pwd)"

[ -f "$ENGINE/project.hxp" ] || { echo "找不到 $ENGINE/project.hxp" >&2; exit 1; }
echo "[overlay] 引擎: $ENGINE"

for p in "$REPO"/patches/*.patch; do
  git -C "$ENGINE" apply --ignore-whitespace --whitespace=nowarn "$p" || { echo "补丁打不上: $(basename "$p")" >&2; exit 1; }
  echo "  [patch] $(basename "$p")"
done

# 整树拷贝（与 Windows 的 apply_overlay.ps1 对齐）：CNE 原生类树 + 按目录 import.hx + shim
while IFS= read -r f; do
  rel="${f#$REPO/source/}"
  mkdir -p "$ENGINE/source/$(dirname "$rel")"
  cp "$f" "$ENGINE/source/$rel"
done < <(find "$REPO/source" -type f -name "*.hx")
echo "  [layer] source/ 整树 $(find "$REPO/source" -type f -name "*.hx" | wc -l) 个文件"

for sub in preload shared songs; do
  [ -d "$REPO/overlay/$sub" ] || continue
  mkdir -p "$ENGINE/assets/$sub"
  cp -r "$REPO/overlay/$sub/." "$ENGINE/assets/$sub/"
  echo "  [assets] assets/$sub"
done

echo "[overlay] 完成"