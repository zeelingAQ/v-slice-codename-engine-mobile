#!/usr/bin/env python3
"""把 CNE 的二进制资源搬到 V-Slice 的资源树里。

输入：
  CNE_ASSETS（默认 /home/user/cem/assets）
  OUT（run.sh 传进来）

输出：
  out/assets/shared/gameplay/songs/<id>/Inst.ogg|Voices.ogg
  out/assets/shared/gameplay/stages/<id>/<sprite>.png|.xml

只搬存在的文件，缺失的列进报告，不静默跳过。
"""
import os
import re
import shutil
import sys
import json

CNE = os.environ.get("CNE_ASSETS", "/home/user/cem/assets")
ROOT = sys.argv[1] if len(sys.argv) > 1 else "out"
SHARED = os.path.join(ROOT, "assets", "shared", "gameplay")

copied = []


def slugify(name):
    out = []
    last_dash = False
    for ch in name.lower():
        if ch.isalnum():
            out.append(ch)
            last_dash = False
        elif not last_dash and out:
            out.append("-")
            last_dash = True
    return "".join(out).rstrip("-") or name
missing = []


def copy(src, dst):
    if not os.path.isfile(src):
        missing.append(src)
        return False
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(src, dst)
    copied.append(dst)
    return True


def migrate_songs():
    songs_root = os.path.join(CNE, "songs")
    if not os.path.isdir(songs_root):
        return
    for song in sorted(os.listdir(songs_root)):
        src = os.path.join(songs_root, song, "song")
        if not os.path.isdir(src):
            continue
        dst_dir = os.path.join(SHARED, "songs", slugify(song))
        for name in ("Inst.ogg", "Voices.ogg"):
            copy(os.path.join(src, name), os.path.join(dst_dir, name))


def migrate_stages():
    """按转换器生成的 *-copy-plan.txt 搬运舞台精灵。"""
    stage_dir = os.path.join(ROOT, "assets", "shared", "data", "gameplay", "stages")
    if not os.path.isdir(stage_dir):
        return

    for name in sorted(os.listdir(stage_dir)):
        if not name.endswith("-copy-plan.txt"):
            continue
        stage_id = name[: -len("-copy-plan.txt")]
        with open(os.path.join(stage_dir, name), encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line or "->" not in line:
                    continue
                src_rel, dst_rel = [part.strip() for part in line.split("->", 1)]
                # 目标行形如 assets/shared/gameplay/stages/<stageId>/<sprite>
                dst_rel = dst_rel.replace("<stageId>", stage_id)
                for ext in (".png", ".xml"):
                    src = os.path.join(CNE, src_rel + ext)
                    src = os.path.normpath(src)
                    dst = os.path.join(ROOT, dst_rel + ext)
                    copy(src, dst)


def migrate_characters():
    """角色贴图按转换器给出的 sprite 名搬到 gameplay/characters/<id>/。"""
    json_dir = os.path.join(ROOT, "assets", "shared", "data", "gameplay", "characters")
    src_dir = os.path.join(CNE, "data", "characters")
    img_dir = os.path.join(CNE, "images", "characters")
    if not os.path.isdir(json_dir) or not os.path.isdir(img_dir):
        return

    for name in sorted(os.listdir(json_dir)):
        if not name.endswith(".json"):
            continue
        char_id = name[:-5]
        try:
            with open(os.path.join(json_dir, name), encoding="utf-8") as handle:
                data = json.load(handle)
        except Exception:
            continue

        sprite = (data.get("cne") or {}).get("sprite") or char_id
        dst_dir = os.path.join(SHARED, "characters", char_id)
        src_path = os.path.join(img_dir, sprite)

        if os.path.isdir(src_path):
            # Adobe Animate 图集：Animation.json + spritemap*.json/png 整目录搬
            for name in sorted(os.listdir(src_path)):
                copy(os.path.join(src_path, name), os.path.join(dst_dir, sprite, name))
        else:
            # 普通 sparrow：png 加帧 xml 都要，缺 xml 就没有动画帧
            for ext in (".png", ".xml"):
                copy(os.path.join(img_dir, sprite + ext), os.path.join(dst_dir, sprite + ext))


def main():
    os.makedirs(SHARED, exist_ok=True)
    migrate_songs()
    migrate_stages()
    migrate_characters()

    print(f"[assets] copied={len(copied)} missing={len(missing)}")
    if missing:
        print("[assets] 缺失清单（前 20 条）:")
        for path in missing[:20]:
            print("  - " + path)
        if len(missing) > 20:
            print(f"  ... 其余 {len(missing) - 20} 条")


if __name__ == "__main__":
    main()