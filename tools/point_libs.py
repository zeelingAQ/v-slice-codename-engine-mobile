#!/usr/bin/env python3
# 把引擎 hmm.json 里的同名依赖指向我们自维护的 fork。
#   python tools/point_libs.py C:\w\engine
import json
import sys
import os

FLIXEL_URL = "https://github.com/zeelingAQ/flixel-unified.git"
FLIXEL_REF = "04bbb0cd9a92e8ed26b247bf5e0dd34157c4484a"

def main():
    if len(sys.argv) < 2:
        print("usage: point_libs.py <engine dir>")
        return 1
    engine = sys.argv[1]
    path = os.path.join(engine, "hmm.json")
    with open(path, "r", encoding="utf-8-sig") as f:
        data = json.load(f)

    changed = False
    for dep in data.get("dependencies", []):
        if dep.get("name") == "flixel":
            dep["type"] = "git"
            dep["url"] = FLIXEL_URL
            dep["ref"] = FLIXEL_REF
            dep.pop("version", None)
            changed = True
            print(f"[point] flixel -> {FLIXEL_URL} @ {FLIXEL_REF[:7]}")

    if not changed:
        print("[point] hmm.json 里没有 flixel 条目，未改动")
        return 1

    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    return 0

if __name__ == "__main__":
    sys.exit(main())
