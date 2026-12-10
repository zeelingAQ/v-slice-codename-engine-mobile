#!/usr/bin/env python3
"""overlay 之后的收尾**校验**（Windows / Linux 通用，纯只读，不改任何文件）。

背景：CNE 的内容现在都活在 cne- 命名空间里（cne-bf / cne-limo / cne-bopeebo），
官方 V-Slice 数据与 scripts/{characters,stages}/*.hxc 一律保持原样。
所以这里不再删脚本、不再改 assetPath，只把「万一没对上」的情况当场抓出来，
免得又白等半小时出个必崩的包。

检查项：
  1. 官方 hxc 脚本还在（数量 >= 40），且没有 cne- 前缀的 hxc 混进去；
  2. 每个 cne-* 角色的 assetPath 能取到（sparrow 要 png+xml，atlas 要 Animation.json）；
  3. 每个 cne-* 舞台的 props[].assetPath：cne/ 前缀的必须存在，
     其余允许指向官方周库资源（weeb/、christmas/ 这些）；
  4. 每个 cne-* 曲目要有 <id>-chart.json / <id>-metadata.json，
     且 metadata 里的角色与舞台引用都指向存在的 cne- id。

用法: verify_assets.py <engine-root>
"""
import json
import os
import sys

try:
    sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    sys.stderr.reconfigure(encoding='utf-8', errors='replace')
except Exception:
    pass

IMG_EXT = ('.png', '.jpg', '.jpeg', '.webp')


def find_dirs(root, name):
    out = []
    for cur, dirs, _files in os.walk(root):
        for d in list(dirs):
            if d == name:
                out.append(os.path.join(cur, d))
    return out


def has_image(stem):
    return any(os.path.isfile(stem + e) for e in IMG_EXT)


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else '.'
    root = os.path.abspath(root)
    problems = []
    notes = []

    img_roots = find_dirs(root, 'images')
    print('[check] images 根 %d 个' % len(img_roots))

    hxc = 0
    cne_hxc = 0
    for s in find_dirs(root, 'scripts'):
        for cur, _d, files in os.walk(s):
            for f in files:
                if not f.endswith('.hxc'):
                    continue
                if f.startswith('cne-'):
                    cne_hxc += 1
                elif os.path.basename(cur) in ('characters', 'stages'):
                    hxc += 1
    print('[check] 官方角色/舞台脚本 %d 个，cne- 前缀脚本 %d 个' % (hxc, cne_hxc))
    if hxc < 40:
        problems.append('官方 hxc 脚本不足（%d），overlay 可能又覆盖了官方 assets' % hxc)
    if cne_hxc:
        problems.append('出现 cne- 前缀的 hxc 脚本 %d 个，命名空间没清干净' % cne_hxc)

    chars, stages, songs = [], [], []
    for d in find_dirs(root, 'data'):
        for name, bucket in (('characters', chars), ('stages', stages), ('songs', songs)):
            sub = os.path.join(d, name)
            if os.path.isdir(sub):
                bucket.append(sub)
    print('[check] data 目录: characters %d / stages %d / songs %d' % (len(chars), len(stages), len(songs)))
    if not chars or not stages or not songs:
        problems.append('找不到 data/{characters,stages,songs}，engine-root 传错了？')

    char_ids = set()
    checked = 0
    for cdir in chars:
        for f in sorted(os.listdir(cdir)):
            if not f.endswith('.json') or not f.startswith('cne-'):
                continue
            char_ids.add(f[:-5])
            try:
                data = json.load(open(os.path.join(cdir, f), encoding='utf-8'))
            except Exception as e:
                problems.append('角色 JSON 读不了 %s: %s' % (f, e))
                continue
            ap = data.get('assetPath') or ''
            rtype = data.get('renderType')
            plain = ap.split(':', 1)[1] if ':' in ap else ap
            hit = False
            for img in img_roots:
                stem = os.path.join(img, *plain.split('/'))
                if rtype in ('animateatlas', 'multianimateatlas'):
                    if os.path.isfile(os.path.join(stem, 'Animation.json')):
                        hit = True
                        break
                elif has_image(stem) and os.path.isfile(stem + '.xml'):
                    hit = True
                    break
            if not hit:
                problems.append('角色取不到图: %s (%s) -> %s' % (f, rtype, ap))
            checked += 1
    print('[check] cne 角色 %d 个（id %d 个）' % (checked, len(char_ids)))

    stage_ids = set()
    for sdir in stages:
        for f in sorted(os.listdir(sdir)):
            if not f.endswith('.json') or not f.startswith('cne-'):
                continue
            stage_ids.add(f[:-5])
            data = json.load(open(os.path.join(sdir, f), encoding='utf-8'))
            if isinstance(data.get('name'), str) and not data['name'].startswith('cne-'):
                problems.append('舞台 name 未加前缀: %s -> %s' % (f, data['name']))
            for prop in data.get('props') or []:
                ap = prop.get('assetPath')
                if not isinstance(ap, str) or not ap or ap.startswith('#'):
                    continue
                plain = ap.split(':', 1)[1] if ':' in ap else ap
                ok = any(has_image(os.path.join(img, *plain.split('/'))) for img in img_roots)
                if not ok and plain.startswith('cne/'):
                    problems.append('舞台贴图缺失: %s -> %s' % (f, ap))
                elif not ok:
                    notes.append('舞台 %s 依赖官方资源 %s' % (f, ap))
    print('[check] cne 舞台 %d 个' % len(stage_ids))

    song_count = 0
    for sdir in songs:
        for d in sorted(os.listdir(sdir)):
            if not d.startswith('cne-'):
                continue
            song_count += 1
            full = os.path.join(sdir, d)
            if not os.path.isdir(full):
                continue
            for n in (d + '-chart.json', d + '-metadata.json'):
                if not os.path.isfile(os.path.join(full, n)):
                    problems.append('曲目 %s 缺 %s' % (d, n))
            mpath = os.path.join(full, d + '-metadata.json')
            if not os.path.isfile(mpath):
                continue
            meta = json.load(open(mpath, encoding='utf-8'))
            pd = meta.get('playData') or {}
            for role in ('opponent', 'player', 'girlfriend'):
                v = (pd.get('characters') or {}).get(role)
                if isinstance(v, str) and v.startswith('cne-') and v not in char_ids:
                    problems.append('曲目 %s 的 %s 指向不存在的角色 %s' % (d, role, v))
            st = pd.get('stage')
            if isinstance(st, str) and st.startswith('cne-') and st not in stage_ids:
                problems.append('曲目 %s 的舞台 %s 不存在' % (d, st))
    print('[check] cne 曲目 %d 个' % song_count)

    # 音频：曲目 id 变了，assets/songs/<id> 下的 Inst 必须跟着改过名，
    # 否则游戏去找 cne-xxx/Inst.ogg 会空，而老名字又会覆盖官方音频。
    song_roots = [d for d in find_dirs(root, 'songs') if os.path.basename(os.path.dirname(d)) == 'assets']
    audio_missing = []
    for sdir in song_roots:
        for d in sorted(os.listdir(sdir)):
            if not d.startswith('cne-') or not os.path.isdir(os.path.join(sdir, d)):
                continue
            inst = os.path.join(sdir, d, 'Inst.ogg')
            if not os.path.isfile(inst):
                audio_missing.append(os.path.join(d, 'Inst.ogg'))
    if audio_missing:
        problems.append('cne 曲目缺音频: %s' % ', '.join(audio_missing[:10]))
    print('[check] cne 曲目音频检查: 缺 %d 个' % len(audio_missing))

    if notes:
        print('[check] 提示 %d 条（官方资源依赖，正常）' % len(notes))
        for n in notes[:8]:
            print('   ', n)

    if problems:
        print('[check] 失败 %d 项:' % len(problems))
        for x in problems[:40]:
            print('   ', x)
        sys.exit(1)
    print('[check] 全部通过')


if __name__ == '__main__':
    main()