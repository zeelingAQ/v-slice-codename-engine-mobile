#!/usr/bin/env bash
# 用真实引擎源码做一次全工程类型检查（不改动 nfe 仓库的最终状态）。
#
# 前置（本机已做过，换机器要重来）：
#   1. 在 nfe 根目录装依赖：haxelib git hmm <url> <commit> && haxelib run hmm install
#   2. 下载编辑器布局：tools/origin-editor-layouts.json 里列出的 95 个 xml/css，
#      解到某个目录（下面用 ORIGIN_ASSETS），否则 OriginEditorMacro 会直接报错。
#
# 用法：./tools/verify_engine.sh [nfe 路径] [布局目录]
set -uo pipefail

NFE="${1:-/home/user/nfe}"
ASSETS="${2:-/tmp/origin_assets}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
HAXE_BIN="${HAXE_BIN:-/home/user/tools/haxe_20250509143529_e0b355c}"
NEKO_BIN="${NEKO_BIN:-/home/user/tools/neko-2.3.0-linux64}"

export PATH="$HAXE_BIN:$NEKO_BIN:$PATH"
export LD_LIBRARY_PATH="$NEKO_BIN:${LD_LIBRARY_PATH:-}"

HXML="$NFE/export/release/linux/haxe/release.hxml"
if [ ! -f "$HXML" ]; then
  echo "缺少 $HXML，先在 $NFE 里跑一次 haxelib run lime build linux（会生成 hxml）" >&2
  exit 1
fi

TOUCHED=(
  "source-originFunkin/funkin/play/stage/Stage.hx"
  "source-originFunkin/funkin/modding/module/ModuleHandler.hx"
  "source-originFunkin/funkin/data/stage/StageData.hx"
  "source-originFunkin/funkin/data/character/CharacterData.hx"
)

BACKUP="$(mktemp -d)"
cleanup() {
  for f in "${TOUCHED[@]}"; do
    if [ -f "$BACKUP/$(basename "$f")" ]; then
      cp "$BACKUP/$(basename "$f")" "$NFE/$f"
    fi
  done
  rm -rf "$BACKUP"
}
trap cleanup EXIT

for f in "${TOUCHED[@]}"; do cp "$NFE/$f" "$BACKUP/$(basename "$f")"; done

for p in "$ROOT"/patches/*.patch; do
  git -C "$NFE" apply "$p" || { echo "补丁打不上: $p" >&2; exit 1; }
  echo "[patch] $(basename "$p")"
done

echo "[haxe] 全工程类型检查（--no-output，不产出二进制）"
cd "$NFE"
haxe "$HXML" -D ORIGIN_ASSETS_PATH="$ASSETS" -cp "$ROOT/source" --no-output
STATUS=$?

if [ $STATUS -eq 0 ]; then
  echo "[ok] 引擎 + CNE 模块类型检查通过"
else
  echo "[fail] 类型检查有错误，见上面的输出" >&2
fi
exit $STATUS