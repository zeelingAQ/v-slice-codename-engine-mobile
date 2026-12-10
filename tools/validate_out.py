#!/usr/bin/env python3
"""校验转换产物是否符合 V-Slice 的数据契约（离线可跑，不需要编译引擎）。"""
import json
import os
import sys

STRUMLINE = 4
ROOT = "out"
errors = []
warnings = []


def load(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def check_chart(path):
    data = load(path)
    if data.get("version") != "2.0.0":
        errors.append(f"{path}: chart version 应为 2.0.0，实际 {data.get('version')}")
    if not isinstance(data.get("events"), list):
        errors.append(f"{path}: events 必须是数组")
    notes = data.get("notes")
    if not isinstance(notes, dict) or not notes:
        errors.append(f"{path}: notes 必须是非空对象（difficulty -> notes）")
        return
    for diff, rows in notes.items():
        if not isinstance(rows, list):
            errors.append(f"{path}: notes.{diff} 必须是数组")
            continue
        for row in rows:
            if set(row.keys()) - {"t", "d", "l", "k"}:
                errors.append(f"{path}: 音符出现未知字段 {row}")
                break
            if not (0 <= row["d"] < STRUMLINE * 2):
                errors.append(f"{path}: 音符 d={row['d']} 越界（应为 0..7）")
                break
            if row["t"] < 0:
                errors.append(f"{path}: 音符 t 为负")
                break
        times = [row["t"] for row in rows]
        if times != sorted(times):
            warnings.append(f"{path}: notes.{diff} 未按时间排序")


def check_metadata(path):
    data = load(path)
    if data.get("version") != "2.2.8":
        errors.append(f"{path}: metadata version 应为 2.2.8，实际 {data.get('version')}")
    if data.get("timeFormat") != "ms":
        errors.append(f"{path}: timeFormat 应为 ms")

    changes = data.get("timeChanges")
    if not isinstance(changes, list) or not changes:
        errors.append(f"{path}: timeChanges 不能为空")
    else:
        if changes[0].get("t") != 0:
            errors.append(f"{path}: 首个 timeChange 必须 t=0")
        if changes[0].get("bpm", 0) <= 0:
            errors.append(f"{path}: bpm 必须为正数")

    play = data.get("playData") or {}
    for key in ("difficulties", "characters", "stage", "noteStyle"):
        if key not in play:
            errors.append(f"{path}: playData 缺少 {key}")
    chars = play.get("characters") or {}
    for key in ("player", "girlfriend", "opponent"):
        if not chars.get(key):
            errors.append(f"{path}: playData.characters 缺少 {key}")


def check_stage(path):
    data = load(path)
    if data.get("version") != "1.0.2":
        errors.append(f"{path}: stage version 应为 1.0.2，实际 {data.get('version')}")

    cne = data.get("cne") or {}
    basis = cne.get("positionBasis")
    if basis not in ("cne", "vslice"):
        errors.append(f"{path}: cne.positionBasis 必须是 cne 或 vslice")

    for prop in data.get("props", []):
        pos = prop.get("position")
        if not isinstance(pos, list) or len(pos) != 2:
            errors.append(f"{path}: prop {prop.get('name')} position 非法")
        scroll = prop.get("scroll")
        if not isinstance(scroll, list) or len(scroll) != 2:
            errors.append(f"{path}: prop {prop.get('name')} scroll 非法")

    chars = data.get("characters") or {}
    for key in ("bf", "dad", "gf"):
        if key not in chars:
            errors.append(f"{path}: characters 缺少 {key}")
            continue
        raw = (chars[key].get("cne") or {}).get("rawPosition")
        if not isinstance(raw, list) or len(raw) != 2:
            errors.append(f"{path}: characters.{key} 缺少 cne.rawPosition")


def main():
    global ROOT
    root = sys.argv[1] if len(sys.argv) > 1 else "out"
    ROOT = root
    songs = os.path.join(root, "assets", "shared", "data", "gameplay", "songs")
    stages = os.path.join(root, "assets", "shared", "data", "gameplay", "stages")

    chart_count = meta_count = stage_count = char_count = 0
    if os.path.isdir(songs):
        for song in sorted(os.listdir(songs)):
            folder = os.path.join(songs, song)
            if not os.path.isdir(folder):
                continue
            for name in sorted(os.listdir(folder)):
                path = os.path.join(folder, name)
                if name.endswith("-cne-notetypes.json"):
                    continue
                if name.endswith("-metadata.json"):
                    check_metadata(path)
                    meta_count += 1
                elif name.endswith(".json"):
                    check_chart(path)
                    chart_count += 1

    chars = os.path.join(root, "assets", "shared", "data", "gameplay", "characters")
    if os.path.isdir(chars):
        for name in sorted(os.listdir(chars)):
            if name.endswith(".json"):
                check_character(os.path.join(chars, name))
                char_count += 1

    if os.path.isdir(stages):
        for name in sorted(os.listdir(stages)):
            if name.endswith(".json"):
                check_stage(os.path.join(stages, name))
                stage_count += 1

    print(f"charts={chart_count} metadata={meta_count} stages={stage_count} characters={char_count}")
    for warning in warnings:
        print(f"  [warn] {warning}")
    for error in errors:
        print(f"  [error] {error}")

    if errors:
        sys.exit(1)
    print("validate OK")


def check_character(path):
    with open(path, encoding="utf-8") as handle:
        data = json.load(handle)

    name = os.path.basename(path)
    for key in ("version", "name", "assetPath", "renderType", "animations"):
        if key not in data:
            errors.append(f"{name}: 缺字段 {key}")

    if data.get("version") != "1.0.2":
        errors.append(f"{name}: version 应为 1.0.2，实际 {data.get('version')}")
    if data.get("renderType") not in ("sparrow", "packer", "multisparrow", "animateatlas", "multianimateatlas", "custom"):
        errors.append(f"{name}: renderType 非法 {data.get('renderType')}")

    asset = data.get("assetPath") or ""
    if not asset or "/" in asset or "." in asset:
        errors.append(f"{name}: assetPath 应为裸资源名（相对 gameplay/characters/<id>），实际 {asset}")

    anims = data.get("animations") or []
    if not anims:
        errors.append(f"{name}: animations 为空")
    for anim in anims:
        if not anim.get("name") or not anim.get("prefix"):
            errors.append(f"{name}: 动画缺 name/prefix")
        rate = anim.get("frameRate")
        if not isinstance(rate, int) or rate <= 0:
            errors.append(f"{name}: 动画 {anim.get('name')} 的 frameRate 非法")
        indices = anim.get("frameIndices")
        if indices is not None and (not isinstance(indices, list) or any(not isinstance(i, int) for i in indices)):
            errors.append(f"{name}: 动画 {anim.get('name')} 的 frameIndices 非法")

    for offset_key in ("offsets", "cameraOffsets"):
        value = data.get(offset_key)
        if value is not None and (not isinstance(value, list) or len(value) != 2):
            errors.append(f"{name}: {offset_key} 必须是两元素数组")

    # 贴图必须真的落盘，否则运行期只会白块
    sprite = ((data.get("cne") or {}).get("sprite")) or data.get("name")
    base = os.path.join(ROOT, "assets", "shared", "gameplay", "characters", data.get("name", ""), sprite)
    if data.get("renderType") == "animateatlas":
        if not os.path.exists(os.path.join(base, "Animation.json")):
            warnings.append(f"{name}: 缺图集 {os.path.relpath(base, ROOT)}/Animation.json")
    elif not os.path.exists(base + ".png"):
        warnings.append(f"{name}: 缺贴图 {os.path.relpath(base + '.png', ROOT)}")


if __name__ == "__main__":
    main()