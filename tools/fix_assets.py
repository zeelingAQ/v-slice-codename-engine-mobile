#!/usr/bin/env python3
"""overlay 之后的收尾修正（Windows / Linux 通用）。

三件事：

1. 删掉冲突的 hscript 脚本。
   V-Slice 会按名字自动加载 assets/scripts/{characters,stages}/*.hxc，
   这些脚本继承 Scripted*Character / ScriptedStage，硬性要求
   renderType 是 multianimateatlas / multisparrow / packer。
   CNE 转出来的角色是 sparrow，直接抛
   "Render type mismatch for character (bf): expected multianimateatlas, got sparrow"。

2. 修角色数据的 assetPath。
   sparrow 角色走 Paths.getSparrowAtlas(assetPath) -> image(key) -> 'images/<key>.png'，
   这条链路**不解析库前缀**（只有 atlas 角色会 getLibrary/stripLibrary），
   所以 "shared:characters/bf" 会被拼成 'images/shared:characters/bf.png'，
   必然取不到图（角色变成透明）。
   这里按真实文件改写成 'characters/bf/bf' 这种不带库前缀、png+xml 都存在的键。
   找不到 png+xml 的（例如只有 png 没 xml），把数据挪走，回退官方版本。

3. 修舞台 JSON 里 props[].assetPath，并按需清掉 sparrow 角色目录里已无用的官方 atlas。

用法: fix_assets.py <engine-root> [--dry-run]
"""
import json
import os
import shutil
import sys

# Windows 控制台默认 cp1252，直接 print 中文会 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

IMG_EXT = ('.png', '.jpg', '.jpeg', '.astc', '.dds', '.ktx', '.webp')
SPARROW_XML = '.xml'


def die(msg):
    print('[fix] ' + msg, file=sys.stderr)
    sys.exit(1)


def posix(p):
    return p.replace(os.sep, '/')


def strip_scripts(engine, dry):
    """删掉 assets/**/scripts/{characters,stages}/*.hxc"""
    removed = []
    for root, _dirs, files in os.walk(os.path.join(engine, 'assets')):
        parent = os.path.basename(os.path.dirname(root))
        if parent != 'scripts':
            continue
        if os.path.basename(root) not in ('characters', 'stages'):
            continue
        for f in files:
            if f.endswith(('.hxc', '.hx')):
                p = os.path.join(root, f)
                if not dry:
                    os.remove(p)
                removed.append(posix(os.path.relpath(p, engine)))
    return removed


IMAGE_ROOTS = ('assets/shared/images', 'assets/images', 'assets/preload/images')


def data_dirs(engine, name):
    """找出 assets 下所有 <...>/data/<name> 目录。

    引擎源码树里数据在 assets/preload/data/<name>，
    而导出后的包会把它改名为 assets/data/<name>，两种都要覆盖。
    """
    out = []
    for root, dirs, _files in os.walk(os.path.join(engine, 'assets')):
        if os.path.basename(root) != 'data':
            continue
        if name in dirs:
            out.append(os.path.join(root, name))
    return out


def images_root_candidates(engine, rel):
    """某个库相对路径对应的图片目录"""
    out = []
    for base in IMAGE_ROOTS:
        p = os.path.join(engine, *(base.split('/') + rel.split('/')))
        if os.path.isdir(p):
            out.append(p)
    return out


def find_sparrow_sheet(folders):
    """在目录里找 png+xml 同名的组合，返回相对 images 的键（如 characters/bf/bf）"""
    sheets = []
    for folder in folders:
        for root, _dirs, files in os.walk(folder):
            names = set(files)
            for f in sorted(files):
                stem, ext = os.path.splitext(f)
                if ext.lower() not in ('.png', '.jpg', '.jpeg'):
                    continue
                if stem + SPARROW_XML not in names:
                    continue
                sheets.append(os.path.join(root, stem))
        if sheets:
            break
    if not sheets:
        return None
    # 优先文件名与目录同名的，其次目录层级最浅的
    def rank(p):
        stem = os.path.basename(p)
        parent = os.path.basename(os.path.dirname(p))
        return (0 if stem == parent else 1, p.count(os.sep), len(p))
    best = sorted(sheets, key=rank)[0]
    marker = os.sep + 'images' + os.sep
    idx = best.find(marker)
    rel = best[idx + len(marker):] if idx >= 0 else best
    return posix(rel)


def strip_library(key):
    if ':' in key:
        return key.split(':', 1)[1]
    return key


def fix_character_paths(engine, dry):
    """改写 sparrow 角色的 assetPath；无解的挪到 disabled 目录。返回 (改写列表, 回退列表)"""
    dirs = data_dirs(engine, 'characters')
    changed, dropped = [], []
    for chars_dir in dirs:
      for f in sorted(os.listdir(chars_dir)):
        if not f.endswith('.json'):
            continue
        full = os.path.join(chars_dir, f)
        try:
            with open(full, encoding='utf-8') as fh:
                data = json.load(fh)
        except Exception:
            continue
        if data.get('renderType') != 'sparrow':
            continue
        old = data.get('assetPath') or ''
        rel = strip_library(old)
        # 已经是「png + xml 同名」的正确写法就直接跳过（保证脚本可重复执行）
        already = False
        for base in IMAGE_ROOTS:
            stem = os.path.join(engine, *(base.split('/') + rel.split('/')))
            if os.path.isfile(stem + '.png') and os.path.isfile(stem + '.xml'):
                already = True
                break
        if already:
            continue
        folders = images_root_candidates(engine, rel)
        key = find_sparrow_sheet(folders)
        if key is None:
            # 没有可用的 sparrow 图集，回退官方数据
            if not dry:
                aside = os.path.join(engine, 'assets', '_cne_disabled_characters')
                os.makedirs(aside, exist_ok=True)
                shutil.move(full, os.path.join(aside, f))
            dropped.append((f[:-5], old))
            continue
        if key != old:
            data['assetPath'] = key
            if not dry:
                with open(full, 'w', encoding='utf-8') as fh:
                    json.dump(data, fh, ensure_ascii=False, indent=2)
            changed.append((f[:-5], old, key))
    return changed, dropped


def drop_unused_atlas(engine, dry):
    """sparrow 角色目录里，官方 atlas（Animation.json / spritemap*）已无用，删掉省体积"""
    removed = []
    for chars_dir in data_dirs(engine, 'characters'):
      for f in sorted(os.listdir(chars_dir)):
        if not f.endswith('.json'):
            continue
        with open(os.path.join(chars_dir, f), encoding='utf-8') as fh:
            try:
                data = json.load(fh)
            except Exception:
                continue
        if data.get('renderType') != 'sparrow':
            continue
        rel = strip_library(data.get('assetPath') or '')
        if not rel:
            continue
        folder_rel = os.path.dirname(rel)
        for base in IMAGE_ROOTS:
            folder = os.path.join(engine, *(base.split('/') + folder_rel.split('/')))
            if not os.path.isdir(folder):
                continue
            for root, _dirs, files in os.walk(folder):
                for name in files:
                    if name == 'Animation.json' or name.startswith('spritemap'):
                        p = os.path.join(root, name)
                        if not dry:
                            os.remove(p)
                        removed.append(posix(os.path.relpath(p, engine)))
    return removed


def build_image_index(engine):
    index = {}
    by_name = {}
    for root, _dirs, files in os.walk(os.path.join(engine, 'assets')):
        for f in files:
            if not f.lower().endswith(IMG_EXT):
                continue
            rel = posix(os.path.relpath(os.path.join(root, f), engine))
            marker = '/images/'
            if marker not in rel:
                continue
            key = rel.split(marker, 1)[1].rsplit('.', 1)[0]
            index[key] = rel
            by_name.setdefault(f.rsplit('.', 1)[0], []).append(key)
    return index, by_name


def pick_candidate(name, asset_path, by_name):
    import difflib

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
    fixed = []
    for root, _dirs, files in os.walk(os.path.join(engine, 'assets')):
        if os.path.basename(root) != 'stages' or os.path.basename(os.path.dirname(root)) != 'data':
            continue
        for f in files:
            if not f.endswith('.json'):
                continue
            full = os.path.join(root, f)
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
                    fixed.append((f, ap, cand))
                    changed = True
            if changed and not dry:
                with open(full, 'w', encoding='utf-8') as fh:
                    json.dump(data, fh, ensure_ascii=False, indent=2)
    return fixed


def main():
    if len(sys.argv) < 2:
        die('用法: fix_assets.py <engine-root> [--dry-run]')
    engine = os.path.abspath(sys.argv[1])
    dry = '--dry-run' in sys.argv
    if not os.path.isdir(os.path.join(engine, 'assets')):
        die('找不到 %s/assets' % engine)

    scripts = strip_scripts(engine, dry)
    changed, dropped = fix_character_paths(engine, dry)
    atlas = drop_unused_atlas(engine, dry)
    stages = fix_stage_paths(engine, dry)

    print('[fix] 删除冲突脚本: %d 个' % len(scripts))
    print('[fix] 修正角色 assetPath: %d 个' % len(changed))
    for name, old, new in changed[:40]:
        print('   %-22s %s -> %s' % (name, old, new))
    if len(changed) > 40:
        print('   ... 其余 %d 个略' % (len(changed) - 40))
    print('[fix] 回退官方角色数据: %d 个 %s' % (len(dropped), [d[0] for d in dropped]))
    print('[fix] 删除无用官方 atlas: %d 个文件' % len(atlas))
    print('[fix] 修正舞台贴图路径: %d 处' % len(stages))
    for name, old, new in stages[:40]:
        print('   %s: %s -> %s' % (name, old, new))
    if len(stages) > 40:
        print('   ... 其余 %d 处略' % (len(stages) - 40))


if __name__ == '__main__':
    main()