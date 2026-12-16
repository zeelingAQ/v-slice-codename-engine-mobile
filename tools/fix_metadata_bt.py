#!/usr/bin/env python3
"""
CNE 的歌曲 metadata 里 timeChanges[].bt 是单个数字（例："bt": 0），
V-Slice 的 Song 解析器要求它是 Array<Int>，类型不符会让整个 metadata 解析失败，
结果 Freeplay 里所有 cne-* 歌都变成 "Could not find song data"。这里把标量 bt 规范成数组。
"""
import glob
import json
import os
import sys

def normalize(root: str) -> int:
    patterns = [
        os.path.join(root, 'assets', 'data', 'songs', '*', '*-metadata.json'),
        os.path.join(root, 'mods', '*', 'data', 'songs', '*', '*-metadata.json'),
        os.path.join(root, 'mods', '*', 'songs', '*', '*-metadata.json'),
    ]
    fixed = 0
    for pattern in patterns:
        for path in glob.glob(pattern):
            try:
                with open(path, encoding='utf-8') as fp:
                    data = json.load(fp)
            except Exception as exc:
                print('skip (unreadable):', path, exc)
                continue
            changes = data.get('timeChanges')
            touched = False
            if isinstance(changes, list):
                for tc in changes:
                    if isinstance(tc, dict) and 'bt' in tc and not isinstance(tc['bt'], list):
                        tc['bt'] = []
                        touched = True
            if touched:
                with open(path, 'w', encoding='utf-8') as fp:
                    json.dump(data, fp, ensure_ascii=False, indent=2)
                fixed += 1
    return fixed

if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('usage: fix_metadata_bt.py <engine_root>')
        sys.exit(2)
    count = normalize(sys.argv[1])
    print('metadata bt normalized:', count)
