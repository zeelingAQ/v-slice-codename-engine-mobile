#!/usr/bin/env python3
# 把引擎 hmm.json 里的同名依赖指向我们自维护的 fork。
#   python tools/point_libs.py C:\w\engine
#   flixel -> zeelingAQ/flixel-unified（兼容层：CNE 需要、官方 FunkinCrew 没有的 API）
#   lime   -> zeelingAQ/lime-unified  （仅 haxe 层补 AssetLibrary.tag / isCompressed，ndll 不变）
import json
import sys
import os

FLIXEL_URL = "https://github.com/zeelingAQ/flixel-unified.git"
FLIXEL_REF = "8decf6293c07bea137c8011c658290a314263b35"

LIME_URL = "https://github.com/zeelingAQ/lime-unified.git"
LIME_REF = "8a327c058e847fe17e176e11c32934e7bd3c82f1"

# CNE 的 flixel-animate 在 prepareDrawMatrix 里消费 frameOffset（每条 <anim x/y>），
# 上游 MaybeMaru 版本完全不消费 → 所有 CNE 角色动画偏移被丢掉（位置偏）。
ANIMATE_URL = "https://github.com/zeelingAQ/cne-flixel-animate.git"
ANIMATE_REF = "a5216eccdc652ee9732f36604994c9c597a36765"

TARGETS = [
    ("flixel", FLIXEL_URL, FLIXEL_REF),
    ("lime", LIME_URL, LIME_REF),
    ("flixel-animate", ANIMATE_URL, ANIMATE_REF),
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
