#!/usr/bin/env python3
"""把 CNE 转换出来的内容挪进 cne- 命名空间，官方 V-Slice 数据/脚本一律不碰。

原因：
  官方 assets/preload/scripts/{characters,stages}/*.hxc 按 id 自动加载并硬绑 renderType。
  只要 CNE 角色还叫 "bf" / "dad"，就会盖住官方同名 data，
  官方脚本与数据对不上（Render type mismatch / Super constructor not called），
  官方歌曲也会被顶掉读不出来。

规则：
  角色  bf      -> cne-bf      sparrow: cne/characters/bf/bf
                               atlas:   shared:cne/characters/gf/gf
  舞台  limo    -> cne-limo    贴图 cne/stages/limo/...
  歌曲  bopeebo -> cne-bopeebo
  没有可用图集（只有 png 没 xml 之类）的角色不导出，让官方版本继续用。

用法: namespace_cne.py <overlay-root>
"""
import difflib
import json
import os
import shutil
import sys

CHARS_SUB = 'preload/data/characters'
STAGES_SUB = 'preload/data/stages'
SONGS_SUB = 'preload/data/songs'
IMG_CHARS = 'shared/images/characters'
IMG_STAGES = 'shared/images/stages'


def p(*parts):
    return os.path.join(*parts)


def load(path):
    with open(path, encoding='utf-8') as fh:
        return json.load(fh)


def save(path, data):
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump(data, fh, ensure_ascii=False, indent=2)


def strip_lib(key):
    return key.split(':', 1)[1] if ':' in key else key


def find_sheet(folder):
    hits = []
    for root, _dirs, files in os.walk(folder):
        names = set(files)
        for f in files:
            stem, ext = os.path.splitext(f)
            if ext.lower() not in ('.png', '.jpg', '.jpeg'):
                continue
            if stem + '.xml' not in names:
                continue
            rel = os.path.relpath(os.path.join(root, stem), folder).replace(os.sep, '/')
            hits.append(rel)
    if not hits:
        return None
    hits.sort(key=lambda r: (r.count('/'), len(r)))
    return hits[0]


def main():
    root = os.path.abspath(sys.argv[1])
    chars_dir = p(root, *CHARS_SUB.split('/'))
    stages_dir = p(root, *STAGES_SUB.split('/'))
    songs_dir = p(root, *SONGS_SUB.split('/'))

    char_ids = sorted(f[:-5] for f in os.listdir(chars_dir) if f.endswith('.json'))
    stage_ids = sorted(f[:-5] for f in os.listdir(stages_dir) if f.endswith('.json'))
    song_ids = sorted(d for d in os.listdir(songs_dir) if os.path.isdir(p(songs_dir, d)))
    print('[ns] 角色 %d / 舞台 %d / 歌曲 %d' % (len(char_ids), len(stage_ids), len(song_ids)))

    char_img_root = p(root, *IMG_CHARS.split('/'))
    stage_img_root = p(root, *IMG_STAGES.split('/'))
    cne_char_img = os.path.join(os.path.dirname(char_img_root), 'cne', 'characters')
    cne_stage_img = os.path.join(os.path.dirname(stage_img_root), 'cne', 'stages')
    os.makedirs(cne_char_img, exist_ok=True)
    os.makedirs(cne_stage_img, exist_ok=True)
    for name in char_ids:
        src = p(char_img_root, name)
        if not os.path.isdir(src):
            continue
        dst = p(cne_char_img, name)
        if os.path.isdir(dst):
            shutil.rmtree(dst)
        shutil.move(src, dst)
    for name in stage_ids:
        src = p(stage_img_root, name)
        if not os.path.isdir(src):
            continue
        dst = p(cne_stage_img, name)
        if os.path.isdir(dst):
            shutil.rmtree(dst)
        shutil.move(src, dst)
    print('[ns] 图片 -> shared/images/cne/{characters,stages}')

    char_map = {}
    dropped = []
    for cid in char_ids:
        old = p(chars_dir, cid + '.json')
        data = load(old)
        rtype = data.get('renderType')
        folder = p(cne_char_img, cid)
        if rtype == 'sparrow':
            sheet = find_sheet(folder) if os.path.isdir(folder) else None
            if sheet is None:
                os.remove(old)
                char_map[cid] = cid
                dropped.append(cid)
                continue
            data['assetPath'] = 'cne/characters/%s/%s' % (cid, sheet)
        elif rtype in ('animateatlas', 'multianimateatlas'):
            rel = strip_lib(data.get('assetPath') or '')
            data['assetPath'] = 'shared:cne/' + rel
        else:
            rel = strip_lib(data.get('assetPath') or '')
            data['assetPath'] = 'cne/' + rel
        save(old, data)
        os.rename(old, p(chars_dir, 'cne-' + cid + '.json'))
        char_map[cid] = 'cne-' + cid
    print('[ns] 角色改完，未导出（回退官方）: %s' % dropped)

    stage_map = {s: 'cne-' + s for s in stage_ids}
    for sid in stage_ids:
        old = p(stages_dir, sid + '.json')
        data = load(old)
        if isinstance(data.get('name'), str):
            data['name'] = 'cne-' + sid
        chars = data.get('characters') or {}
        for key in list(chars.keys()):
            mapped = char_map.get(key, key)
            if mapped != key:
                chars[mapped] = chars.pop(key)
        data['characters'] = chars
        for prop in data.get('props') or []:
            ap = prop.get('assetPath')
            if not isinstance(ap, str) or not ap or ap.startswith('#'):
                continue
            rest = ap[len('stages/'):] if ap.startswith('stages/') else ap
            if rest.split('/')[0] in stage_ids:
                prop['assetPath'] = 'cne/stages/' + rest
        save(old, data)
        os.rename(old, p(stages_dir, 'cne-' + sid + '.json'))
    print('[ns] 舞台改完')

    index = set()
    by_name = {}
    for r, _d, files in os.walk(cne_stage_img):
        for f in files:
            if not f.lower().endswith(('.png', '.jpg', '.jpeg')):
                continue
            rel = os.path.relpath(p(r, f), os.path.join(root, 'shared', 'images')).replace(os.sep, '/')
            key = rel.rsplit('.', 1)[0]
            index.add(key)
            by_name.setdefault(f.rsplit('.', 1)[0], []).append(key)
    fixed = 0
    for f in sorted(os.listdir(stages_dir)):
        if not f.startswith('cne-'):
            continue
        full = p(stages_dir, f)
        data = load(full)
        touched = False
        for prop in data.get('props') or []:
            ap = prop.get('assetPath')
            if not isinstance(ap, str) or not ap.startswith('cne/stages/') or ap in index:
                continue
            parts = ap.split('/')
            cands = by_name.get(parts[-1]) or []
            best, best_score = None, None
            for c in cands:
                cparts = c.split('/')
                trailing = 0
                for i in range(1, min(len(parts), len(cparts)) + 1):
                    if parts[-i] == cparts[-i]:
                        trailing = i
                    else:
                        break
                ratio = difflib.SequenceMatcher(None, '/'.join(parts[:-1]), '/'.join(cparts[:-1])).ratio()
                score = (trailing, ratio)
                if best_score is None or score > best_score:
                    best, best_score = c, score
            if best and best != ap:
                prop['assetPath'] = best
                touched = True
                fixed += 1
        if touched:
            save(full, data)
    print('[ns] 舞台贴图纠偏: %d 处' % fixed)

    for song in song_ids:
        src = p(songs_dir, song)
        for f in sorted(os.listdir(src)):
            if f.startswith(song + '-'):
                os.rename(p(src, f), p(src, 'cne-' + f))
        for f in sorted(os.listdir(src)):
            if not f.endswith('.json'):
                continue
            full = p(src, f)
            try:
                data = load(full)
            except Exception:
                continue
            pd = data.get('playData')
            if isinstance(pd, dict):
                cs = pd.get('characters') or {}
                for role in ('opponent', 'player', 'girlfriend'):
                    v = cs.get(role)
                    if isinstance(v, str):
                        cs[role] = char_map.get(v, v)
                pd['characters'] = cs
                st = pd.get('stage')
                if isinstance(st, str):
                    pd['stage'] = stage_map.get(st, st)
                save(full, data)
        os.rename(src, p(songs_dir, 'cne-' + song))
    print('[ns] 歌曲改完')

    problems = []
    for f in sorted(os.listdir(chars_dir)):
        data = load(p(chars_dir, f))
        rel = data.get('assetPath') or ''
        rtype = data.get('renderType')
        plain = strip_lib(rel)
        stem = p(root, 'shared', 'images', *plain.split('/'))
        if rtype in ('animateatlas', 'multianimateatlas'):
            if not os.path.isfile(p(stem, 'Animation.json')):
                problems.append('atlas 缺 Animation.json: %s -> %s' % (f, rel))
        else:
            if not (os.path.isfile(stem + '.png') or os.path.isfile(stem + '.jpg')):
                problems.append('图缺失: %s -> %s' % (f, rel))
    for f in sorted(os.listdir(stages_dir)):
        data = load(p(stages_dir, f))
        for prop in data.get('props') or []:
            ap = prop.get('assetPath')
            if not isinstance(ap, str) or not ap.startswith('cne/'):
                continue
            stem = p(root, 'shared', 'images', *ap.split('/'))
            if not (os.path.isfile(stem + '.png') or os.path.isfile(stem + '.jpg')):
                problems.append('舞台贴图缺失: %s -> %s' % (f, ap))
    print('[ns] 自检问题: %d' % len(problems))
    for x in problems[:20]:
        print('   ', x)


if __name__ == '__main__':
    main()