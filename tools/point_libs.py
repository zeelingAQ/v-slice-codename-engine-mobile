#!/usr/bin/env python3
# 把引擎 hmm.json 里的同名依赖指向我们自维护的 fork。
#   python tools/point_libs.py C:\w\engine
#   flixel -> zeelingAQ/flixel-unified（兼容层：CNE 需要、官方 FunkinCrew 没有的 API）
#   lime   -> zeelingAQ/lime-unified  （仅 haxe 层补 AssetLibrary.tag / isCompressed，ndll 不变）
import json
import sys
import os

FLIXEL_URL = "https://github.com/zeelingAQ/flixel-unified.git"
FLIXEL_REF = "a63ae27e97642bba5fb12979c2971a339956ce44"

LIME_URL = "https://github.com/zeelingAQ/lime-unified.git"
LIME_REF = "0f737569afa56f7c8dc3b660f9a360c4486304dc"

TARGETS = [
    ("flixel", FLIXEL_URL, FLIXEL_REF),
    ("lime", LIME_URL, LIME_REF),
]


def main():
    if len(sys.argv) < 2:
        print("usage: point_libs.py <engine dir>")
        return 1
    engine = sys.argv[1]
    path = os.path.join(engine, "hmm.json")
    with open(path, "r", encoding="utf-8-sig") as f:
        data = json.load(f)

    hit = {}
    for dep in data.get("dependencies", []):
        for name, url, ref in TARGETS:
            if dep.get("name") == name:
                dep["type"] = "git"
                dep["url"] = url
                dep["ref"] = ref
                dep.pop("version", None)
                dep.pop("dir", None)
                hit[name] = True
                print(f"[point] {name} -> {url} @ {ref[:7]}")

    missing = [n for n, _, _ in TARGETS if n not in hit]
    for n in missing:
        print(f"[point] 警告：hmm.json 里没有 {n} 条目")

    if not hit:
        print("[point] hmm.json 里没有 flixel/lime 条目，未改动")
        return 1

    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    return 0


if __name__ == "__main__":
    sys.exit(main())
