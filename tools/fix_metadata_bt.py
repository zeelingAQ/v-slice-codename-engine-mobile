#!/usr/bin/env python3
"""
CNE 的歌曲 metadata 里 timeChanges[].bt 是单个数字（例："bt": 0），
V-Slice 的 Song 解析器要求它是 Array<Int>，类型不符会让整个 metadata 解析失败，
结果 Freeplay 里所有 cne-* 歌都变成 "Could not find song data"。
这里递归扫引擎目录，把标量 bt 规范成数组。
"""
import glob
import json
import os
import sys


def collect(root: str) -> list:
    found = set()
    for base in (root, os.path.join(root, 'assets'), os.path.join(root, 'mods')):
        if not os.path.isdir(base):
            continue
        for path in glob.glob(os.path.join(base, '**', '*-metadata.json'), recursive=True):
            found.add(os.path.normpath(path))
    return sorted(found)


def normalize(root: str) -> int:
    paths = collect(root)
    print('metadata candidates:', len(paths))
    fixed = 0
    errors = 0
    for path in paths:
        try:
            with open(path, encoding='utf-8') as fp:
                data = json.load(fp)
        except Exception as exc:
            errors += 1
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
            print('fixed:', path)
    print('metadata bt normalized:', fixed, 'unreadable:', errors)
    return fixed


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print('usage: fix_metadata_bt.py <engine_root>')
        sys.exit(2)
    normalize(sys.argv[1])
