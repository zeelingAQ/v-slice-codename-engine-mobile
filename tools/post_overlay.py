#!/usr/bin/env python3
"""overlay 之后的收尾修正（Windows / Linux 通用）。

两件事：
1. 删掉 CNE 侧带过来的 hscript 角色/舞台脚本。
   V-Slice 会按名字自动加载 assets/scripts/{characters,stages}/*.hxc，
   这些脚本继承的是官方 Scripted*Character / ScriptedStage，
   会硬性要求 renderType 是 multianimateatlas / multisparrow / packer，
   而我们转换出来的 CNE 角色数据是 sparrow，直接抛
   "Render type mismatch for character (bf): expected multianimateatlas, got sparrow"。
2. 修正舞台 JSON 里 props[].assetPath。
   CNE 的 assetFolder 拼出来的路径不一定等于资源真实位置，
   这里按“文件名唯一匹配”自动纠正，找不到就留着不动。

用法: post_overlay.py <engine-root> [--dry-run]
"""
import difflib
import json
import os
import sys

IMG_EXT = ('.png', '.jpg', '.jpeg', '.astc', '.dds', '.ktx', '.webp')


def die(msg):
    print('[post] ' + msg, file=sys.stderr)
    sys.exit(1)


def strip_scripts(engine, dry):
    removed = 0
    for target in ('characters', 'stages'):
        for root, _dirs, files in os.walk(os.path.join(engine, 'assets')):
            if os.path.basename(os.path.dirname(root)) != 'scripts':
                continue
            if os.path.basename(root) != target:
                continue
            for f in files:
                if not f.endswith(('.hxc', '.hx')):
                    continue
                p = os.path.join(root, f)
                if not dry:
                    os.remove(p)
                removed += 1
    return removed


def build_image_index(engine):
    """返回 {相对 images/ 的路径: 完整路径}，以及 {basename: [相对路径...]}"""
    index = {}
    by_name = {}
    for root, _dirs, files in os.walk(os.path.join(engine, 'assets')):
        for f in files:
            if not f.lower().endswith(IMG_EXT):
                continue
            full = os.path.join(root, f)
            rel = os.path.relpath(full, engine).replace(os.sep, '/')
            marker = '/images/'
            if marker not in rel:
                continue
            key = rel.split(marker, 1)[1]
            key = key.rsplit('.', 1)[0]
            index[key] = rel
            by_name.setdefault(f.rsplit('.', 1)[0], []).append(key)
    return index, by_name


def pick_candidate(name, asset_path, by_name):
    """同名候选里挑一个：优先与 assetPath 尾部片段重合度高的。"""
    cands = by_name.get(name, [])
    if not cands:
        return None
    if len(cands) == 1:
        return cands[0]
    parts = [p for p in asset_path.split('/') if p]
    best, best_score = None, None
    for c in cands:
        cparts = c.split('/')
        trailing = 0
        for i in range(1, min(len(parts), len(cparts)) + 1):
            if parts[-i] == cparts[-i]:
                trailing = i
            else:
                break
        # 目录段越像越好：stages/school/xxx 应该落到 stages/school-evil/xxx，
        # 而不是名字一样但目录完全无关的 weeb/xxx。
        pdir = '/'.join(parts[:-1])
        cdir = '/'.join(cparts[:-1])
        ratio = difflib.SequenceMatcher(None, pdir, cdir).ratio()
        score = (trailing, ratio, -abs(len(cdir) - len(pdir)))
        if best_score is None or score > best_score:
            best, best_score = c, score
    return best


def fix_stage_paths(engine, dry):
    index, by_name = build_image_index(engine)
    if not index:
        die('资源里没找到任何图片，路径不对？')
    fixed = []  # (json相对路径, 旧值, 新值)
    for root, _dirs, files in os.walk(os.path.join(engine, 'assets')):
        if os.path.basename(os.path.dirname(root)) != 'data' or os.path.basename(root) != 'stages':
            continue
        for f in files:
            if not f.endswith('.json'):
                continue
            full = os.path.join(root, f)
            rel = os.path.relpath(full, engine).replace(os.sep, '/')
            with open(full, encoding='utf-8') as fh:
                try:
                    data = json.load(fh)
                except Exception:
                    continue
            props = data.get('props')
            if not isinstance(props, list):
                continue
            changed = False
            for prop in props:
                ap = prop.get('assetPath')
                if not ap or ap.startswith('#'):
                    continue
                if ap in index:
                    continue
                name = ap.split('/')[-1].rsplit('.', 1)[0]
                cand = pick_candidate(name, ap, by_name)
                if cand and cand != ap:
                    prop['assetPath'] = cand
                    fixed.append((rel, ap, cand))
                    changed = True
            if changed and not dry:
                with open(full, 'w', encoding='utf-8') as fh:
                    json.dump(data, fh, ensure_ascii=False, indent=2)
    return fixed


def main():
    if len(sys.argv) < 2:
        die('用法: post_overlay.py <engine-root> [--dry-run]')
    engine = os.path.abspath(sys.argv[1])
    dry = '--dry-run' in sys.argv
    if not os.path.isdir(os.path.join(engine, 'assets')):
        die('找不到 %s/assets' % engine)

    removed = strip_scripts(engine, dry)
    fixed = fix_stage_paths(engine, dry)

    print('[post] 删除冲突脚本: %d 个' % removed)
    print('[post] 修正舞台贴图路径: %d 处' % len(fixed))
    for rel, old, new in fixed[:60]:
        print('   %s: %s -> %s' % (rel.split('/')[-1], old, new))
    if len(fixed) > 60:
        print('   ... 其余 %d 处略' % (len(fixed) - 60))


if __name__ == '__main__':
    main()