#!/usr/bin/env python3
"""
把 cne-on-vslice/out/assets/shared（NovaFlare 布局）改成 FunkinCrew/Funkin 上游布局的 overlay。

上游布局（Funkin.assets 子模块内）：
  assets/preload/data/songs/<id>/<id>-metadata.json
  assets/preload/data/songs/<id>/<id>-chart.json      # 所有难度合并在一个文件里
  assets/preload/data/stages/<id>.json
  assets/preload/data/characters/<id>.json
  assets/songs/<id>/*.ogg
  assets/shared/images/stages/<id>/*.png
  assets/shared/images/characters/<id>/*.png

用法： python3 tools/export_upstream.py --src <out/assets/shared> --dst <overlay>
"""

import argparse
import json
import os
import shutil
from collections import OrderedDict

META_VERSION = "2.2.4"
CHART_VERSION = "2.0.0"
DIFF_ORDER = ["easy", "normal", "hard"]


def load(path):
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)


def dump(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))


def norm_metadata(meta, diffs):
    meta = OrderedDict(meta)
    meta["version"] = META_VERSION
    meta.setdefault("timeFormat", "ms")
    meta.setdefault("charter", None)
    meta.setdefault("timeChanges", [{"t": 0, "bpm": 100}])
    if not meta.get("timeChanges"):
        meta["timeChanges"] = [{"t": 0, "bpm": 100}]

    play = meta.get("playData") or {}
    play["songVariations"] = []
    play["noteStyle"] = play.get("noteStyle") or "funkin"
    play["stage"] = play.get("stage") or "stage"

    chars = play.get("characters") or {}
    chars.setdefault("player", "bf")
    chars.setdefault("girlfriend", "gf")
    chars.setdefault("opponent", "dad")
    chars.setdefault("altInstrumentals", [])
    chars.setdefault("opponentVocals", [])
    chars.setdefault("playerVocals", [])
    play["characters"] = chars

    play["difficulties"] = diffs
    ratings = play.get("ratings") or {}
    play["ratings"] = {d: ratings.get(d, 0) for d in diffs}
    meta["playData"] = play
    meta.setdefault("generatedBy", "cne2vslice")
    return meta


def export_song(src_song_dir, out_root):
    sid = os.path.basename(src_song_dir.rstrip("/"))
    variants = {}
    for name in os.listdir(src_song_dir):
        if not name.endswith(".json"):
            continue
        if name.endswith("-metadata.json"):
            meta = load(os.path.join(src_song_dir, name))
            continue
        diff = name[len(sid) + 1 : -len(".json")]
        variants[diff] = load(os.path.join(src_song_dir, name))

    if not variants:
        return None

    diffs = [d for d in DIFF_ORDER if d in variants] or sorted(variants.keys())
    merged_notes = OrderedDict()
    merged_speed = OrderedDict()
    events = []
    for d in diffs:
        chart = variants[d]
        raw_notes = chart.get("notes")
        if isinstance(raw_notes, dict):
            # 单难度文件里 notes 已经按难度分键，取本难度那一份
            arr = raw_notes.get(d)
            if arr is None and raw_notes:
                arr = next(iter(raw_notes.values()))
            raw_notes = arr or []
        merged_notes[d] = raw_notes
        speed = chart.get("scrollSpeed", 1.0)
        if isinstance(speed, dict):
            speed = speed.get("default", speed.get("normal", 1.0))
        merged_speed[d] = speed
        if not events and chart.get("events"):
            events = chart["events"]
    # 上游 events 是 [{t, e:{...}}]，CNE 转出来的是 [{t, e:{...}}] 或 [{t, name,...}]
    fixed_events = []
    for ev in events:
        if "e" in ev:
            fixed_events.append(ev)
        else:
            name = ev.get("name") or ev.get("event") or "Unknown"
            value = ev.get("value", {})
            fixed_events.append({"t": ev.get("t", 0), "e": {"e": name, "v": value}})
    events = fixed_events

    chart_out = OrderedDict()
    chart_out["version"] = CHART_VERSION
    chart_out["scrollSpeed"] = merged_speed
    chart_out["events"] = events
    chart_out["notes"] = merged_notes
    chart_out["generatedBy"] = "cne2vslice"

    dump(os.path.join(out_root, "preload/data/songs", sid, f"{sid}-chart.json"), chart_out)
    dump(os.path.join(out_root, "preload/data/songs", sid, f"{sid}-metadata.json"), norm_metadata(meta, diffs))
    return sid


def copy_tree(src, dst):
    if not os.path.isdir(src):
        return 0
    n = 0
    for root, _dirs, files in os.walk(src):
        rel = os.path.relpath(root, src)
        target = os.path.join(dst, rel) if rel != "." else dst
        os.makedirs(target, exist_ok=True)
        for f in files:
            shutil.copy2(os.path.join(root, f), os.path.join(target, f))
            n += 1
    return n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True, help="out/assets/shared")
    ap.add_argument("--dst", required=True, help="overlay 输出目录")
    args = ap.parse_args()

    src = args.src
    dst = args.dst
    g = os.path.join(src, "data/gameplay")   # JSON 数据
    media_root = os.path.join(src, "gameplay")  # 图片/音频

    if os.path.isdir(dst):
        shutil.rmtree(dst)

    songs = []
    song_root = os.path.join(g, "songs")
    for sid in sorted(os.listdir(song_root)):
        p = os.path.join(song_root, sid)
        if os.path.isdir(p) and export_song(p, dst):
            songs.append(sid)

    stages = []
    stage_root = os.path.join(g, "stages")
    if os.path.isdir(stage_root):
        for name in sorted(os.listdir(stage_root)):
            if name.endswith(".json"):
                data = load(os.path.join(stage_root, name))
                data["version"] = load(os.path.join(stage_root, name)).get("version", "1.0.2")
                dump(os.path.join(dst, "preload/data/stages", name), data)
                stages.append(name[:-5])

    chars = []
    char_root = os.path.join(g, "characters")
    if os.path.isdir(char_root):
        for name in sorted(os.listdir(char_root)):
            if name.endswith(".json"):
                data = load(os.path.join(char_root, name))
                cid = name[:-5]
                # 上游 assetPath 形如 "shared:characters/dad"；
                # 图集放在 characters/<id>/<id>/ 的（animate atlas 那一批）用嵌套路径。
                nested = os.path.join(media_root, "characters", cid, cid)
                data["assetPath"] = f"shared:characters/{cid}/{cid}" if os.path.isdir(nested) else f"shared:characters/{cid}"
                dump(os.path.join(dst, "preload/data/characters", name), data)
                chars.append(name[:-5])

    # 媒体：舞台/角色图进 shared/images，歌曲音频进 songs/
    media = 0
    media += copy_tree(os.path.join(media_root, "stages"), os.path.join(dst, "shared/images/stages"))
    media += copy_tree(os.path.join(media_root, "characters"), os.path.join(dst, "shared/images/characters"))
    media += copy_tree(os.path.join(media_root, "songs"), os.path.join(dst, "songs"))

    print(f"songs={len(songs)} stages={len(stages)} characters={len(chars)} media={media}")
    print("overlay:", dst)


if __name__ == "__main__":
    main()