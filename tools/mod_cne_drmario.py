#!/usr/bin/env python3
"""把 GameBanana 的 CNE mod（Dr Mario with Lyrics）转成 cne- 命名空间的 V-Slice 数据。

输入：CNE mod 根目录（含 data/ images/ songs/）
输出：直接写进 repo 的 overlay/ 下，全部带 cne- 前缀，官方数据不动。

用法: mod_cne_drmario.py <mod_root> <repo_root> [--dry]
"""
import json
import os
import re
import shutil
import sys
import xml.etree.ElementTree as ET

MOD = os.path.abspath(sys.argv[1])
REPO = os.path.abspath(sys.argv[2])
DRY = '--dry' in sys.argv
OV = os.path.join(REPO, 'overlay')

D_CHAR = os.path.join(OV, 'preload', 'data', 'characters')
D_STAGE = os.path.join(OV, 'preload', 'data', 'stages')
D_SONG = os.path.join(OV, 'preload', 'data', 'songs')
I_CHAR = os.path.join(OV, 'shared', 'images', 'cne', 'characters')
I_STAGE = os.path.join(OV, 'shared', 'images', 'cne', 'stages')
A_SONG = os.path.join(OV, 'songs')


def safe(name):
    return re.sub(r'[^A-Za-z0-9_.-]+', '-', name)


def slug(name):
    s = re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')
    return s


def load(path):
    with open(path, encoding='utf-8-sig') as fh:
        return json.load(fh)


def dump(path, data):
    if DRY:
        return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as fh:
        json.dump(data, fh, ensure_ascii=False, indent=2)


def mkdir(path):
    if not DRY:
        os.makedirs(path, exist_ok=True)


def copy(src, dst):
    if DRY:
        return
    mkdir(os.path.dirname(dst))
    shutil.copy2(src, dst)


def num(v, d=0.0):
    try:
        return float(v)
    except Exception:
        return d


# ---------------- 角色 ----------------
CHAR_MAP = {
    'DrMario': ('cne-dr-mario', 'bf', True),
    'DrMarioPixel': ('cne-dr-mario-pixel', 'bf', True),
    'RedGerm': ('cne-red-germ', 'dad', False),
    'drmariodance': ('cne-dr-mario-dance', 'bf', True),
}

LOOPED = {'idle'}

# CNE 的 x/y 是精灵左上角，V-Slice 的 position 是脚底中心。
# 官方 mainStage 与 CNE 默认坐标之差就是这套锚点，平移即可保持构图。
CNE2VSLICE_ANCHORS = {'bf': (989.5, 885.0), 'dad': (335.0, 885.0), 'gf': (751.5, 787.0)}
CNE_DEFAULT_POS = {'bf': (770.0, 100.0), 'dad': (100.0, 100.0), 'gf': (400.0, 130.0)}


def shift_to_vslice(side, pos):
    ax, ay = CNE2VSLICE_ANCHORS[side]
    ox, oy = CNE_DEFAULT_POS[side]
    return [round(ax + pos[0] - ox, 2), round(ay + pos[1] - oy, 2)]



def convert_char(xml_path, cid, icon, flip):
    root = ET.parse(xml_path).getroot()
    sprite = root.get('sprite')
    if not sprite:
        print('  [skip]', cid, '没有 sprite 属性')
        return
    sprite_file = safe(sprite)
    scale = num(root.get('scale'), 1)
    aa = (root.get('antialiasing') or 'true').lower() == 'true'
    anims = []
    for a in root.findall('anim'):
        name = a.get('name')
        prefix = a.get('anim') or name
        anims.append({
            'name': name,
            'prefix': prefix,
            'offsets': [num(a.get('x')), num(a.get('y'))],
            'frameRate': int(num(a.get('fps'), 24)) or 24,
            'looped': name in LOOPED,
            'flipX': False,
            'flipY': False,
            'animType': 'framelabel',
            'frameIndices': None,
        })
    data = {
        'version': '1.0.0',
        'name': cid,
        'renderType': 'sparrow',
        'assetPath': 'cne/characters/%s/%s' % (cid, sprite_file),
        'scale': scale,
        'isPixel': not aa,
        'flipX': flip,
        'startingAnimation': 'idle',
        'healthIcon': {'id': icon},
        'animations': anims,
    }
    dump(os.path.join(D_CHAR, cid + '.json'), data)
    for ext in ('.png', '.xml'):
        src = os.path.join(MOD, 'images', 'characters', sprite + ext)
        if os.path.isfile(src):
            copy(src, os.path.join(I_CHAR, cid, sprite_file + ext))
    print('  [char]', cid, sprite, len(anims), 'anims')


# ---------------- 舞台 ----------------
def convert_stage(xml_path, sid, charmap):
    root = ET.parse(xml_path).getroot()
    folder = (root.get('folder') or '').rstrip('/')
    zoom = num(root.get('zoom'), 0.9)
    camx = num(root.get('startCamPosX'), 0)
    characters = {}
    props = []
    copies = []
    for el in list(root):
        tag = el.tag.lower()
        if tag in ('dad', 'boyfriend', 'girlfriend', 'gf', 'bf'):
            key = charmap.get(tag)
            if not key:
                continue
            characters[key] = {
                'scroll': [1, 1],
                'position': [num(el.get('x')), num(el.get('y'))],
                'cameraOffsets': [num(el.get('camxoffset')), num(el.get('camyoffset'))],
                'scale': num(el.get('scale'), 1) or 1,
                'flipX': tag in ('dad',),
                'zIndex': 0,
                'alpha': 1,
                'angle': 0,
            }
            continue
        if tag != 'sprite':
            continue
        sprite = el.get('sprite')
        if not sprite:
            continue
        sx = num(el.get('scalex'), num(el.get('scale'), 1)) or 1
        sy = num(el.get('scaley'), num(el.get('scale'), 1)) or 1
        copies.append((safe(sprite), sprite))
        props.append({
            'name': el.get('name') or sprite,
            'assetPath': 'cne/stages/%s/%s' % (sid, safe(sprite)),
            'position': [num(el.get('x')), num(el.get('y'))],
            'scale': [sx, sy] if sx != sy else sx,
            'scroll': [num(el.get('scrollx'), 1), num(el.get('scrolly'), 1)],
            'zIndex': len(props),
            'isPixel': (el.get('antialiasing') or 'true').lower() == 'false',
            'danceEvery': 1 if (el.get('type') or '').lower() == 'beat' else 0,
            'alpha': 1,
            'angle': 0,
            'flipX': False,
            'flipY': False,
            'animations': [],
            'blend': '',
        })
    # 坐标原样保留：CNE 的 x/y 是精灵左上角，交给运行期 CneStageBinder 用真实
    # characterOrigin 换算成 feet 锚点（见 patches/0001、0003）。
    for side in list(characters.keys()):
        if side in CNE2VSLICE_ANCHORS:
            c = characters[side]
            c['cne'] = {'rawPosition': list(c['position']), 'anchor': 'topleft'}
    for side in ('bf', 'dad', 'gf'):
        if side not in characters:
            characters[side] = {
                'position': list(CNE2VSLICE_ANCHORS[side]),
                'cameraOffsets': [0, 0],
                'scale': 1, 'zIndex': 0, 'scroll': [1, 1], 'alpha': 1, 'angle': 0,
            }
    data = {
        'name': sid,
        'version': '1.0.2',
        'cameraZoom': zoom,
        'characters': characters,
        'props': props,
        'cne': {
            'positionBasis': 'cne',
            'assetFolder': folder + '/',
            'cameraStart': [camx, 400],
            'characterAnchor': 'topleft',
            'declaredCne': True,
            'source': '%s.xml' % sid,
        },
    }
    dump(os.path.join(D_STAGE, sid + '.json'), data)
    # 图片：png 必带，xml 有就带
    for stem, raw_stem in copies:
        for ext in ('.png', '.xml'):
            src = os.path.join(MOD, 'images', folder, raw_stem + ext)
            if os.path.isfile(src):
                copy(src, os.path.join(I_STAGE, sid, stem + ext))
    print('  [stage]', sid, 'props', len(props), 'chars', list(characters))


# ---------------- 曲目 ----------------
def convert_song(song_dir, song_id, meta_bpm, chars, stage, scroll):
    charts_dir = os.path.join(song_dir, 'charts')
    diff_files = [f for f in sorted(os.listdir(charts_dir)) if f.endswith('.json')]
    notes_out = {}
    for f in diff_files:
        diff = f[:-5].lower()
        raw = load(os.path.join(charts_dir, f))
        song = raw.get('song', raw)
        notes = []
        for line in song.get('strumLines') or []:
            lane_offset = 0 if (line.get('type') == 1) else 4
            for n in line.get('notes') or []:
                item = {'t': round(num(n.get('time')), 2), 'd': int(num(n.get('id'))) + lane_offset}
                sl = num(n.get('sLen'))
                if sl:
                    item['l'] = round(sl, 2)
                notes.append(item)
        notes.sort(key=lambda x: (x['t'], x['d']))
        notes_out[diff] = notes
        print('  [chart]', song_id, diff, len(notes), 'notes')
    chart = {
        'version': '2.0.0',
        'scrollSpeed': scroll,
        'events': [],
        'notes': notes_out,
        'generatedBy': 'cne-mod converter (Dr Mario)',
    }
    dump(os.path.join(D_SONG, song_id, song_id + '-chart.json'), chart)
    diffs = list(notes_out.keys())
    md = {
        'version': '2.2.4',
        'songName': song_id.replace('cne-', '').replace('-', ' ').title(),
        'artist': 'brentalfloss',
        'charter': 'CNE mod',
        'offsets': {},
        'playData': {
            'songVariations': [],
            'difficulties': diffs,
            'characters': {
                'player': chars[0],
                'girlfriend': chars[2],
                'opponent': chars[1],
                'altInstrumentals': [],
                'opponentVocals': [],
                'playerVocals': [],
            },
            'stage': stage,
            'noteStyle': 'funkin',
            'ratings': {d: 0 for d in diffs},
        },
        'generatedBy': 'cne-mod converter',
        'timeChanges': [{'t': 0, 'b': 0, 'bpm': meta_bpm, 'bt': [4, 4, 4, 4]}],
    }
    dump(os.path.join(D_SONG, song_id, song_id + '-metadata.json'), md)
    inst = os.path.join(song_dir, 'song', 'Inst.ogg')
    if os.path.isfile(inst):
        copy(inst, os.path.join(A_SONG, song_id, 'Inst.ogg'))
        print('  [audio]', song_id, round(os.path.getsize(inst) / 1048576, 2), 'MB')


def main():
    print('[mod]', MOD)
    for xml in sorted(os.listdir(os.path.join(MOD, 'data', 'characters'))):
        if not xml.endswith('.xml'):
            continue
        base = xml[:-4]
        if base not in CHAR_MAP:
            continue
        cid, icon, flip = CHAR_MAP[base]
        convert_char(os.path.join(MOD, 'data', 'characters', xml), cid, icon, flip)

    stage_char_map = {'dad': 'cne-red-germ', 'girlfriend': 'gf', 'gf': 'gf', 'boyfriend': 'cne-dr-mario', 'bf': 'cne-dr-mario'}
    for xml, sid in (('DrMarioMain.xml', 'cne-drmario-main'), ('pixelverses.xml', 'cne-pixelverses')):
        path = os.path.join(MOD, 'data', 'stages', xml)
        if os.path.isfile(path):
            convert_stage(path, sid, stage_char_map)

    meta = load(os.path.join(MOD, 'songs', 'Dr Mario with Lyrics', 'meta.json'))
    bpm = num(meta.get('bpm'), 75)
    jobs = [
        ('Dr Mario with Lyrics', 'cne-dr-mario-with-lyrics', ['cne-dr-mario', 'cne-red-germ', 'gf'], 'cne-drmario-main', {'hard': 3}),
        ('Dr. Mario - Versus Victory', 'cne-dr-mario-versus-victory', ['cne-dr-mario', 'cne-red-germ', 'gf'], 'cne-pixelverses', {'hard': 3}),
    ]
    for folder, sid, chars, stage, scroll in jobs:
        convert_song(os.path.join(MOD, 'songs', folder), sid, bpm, chars, stage, scroll)


if __name__ == '__main__':
    main()