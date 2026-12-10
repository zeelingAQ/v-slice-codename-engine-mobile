#!/usr/bin/env bash
# 按引擎目录下的 hmm.json 手动安装全部依赖（不建局部 .haxelib 仓库），
# 绕开 hmm / haxelib git 的浅克隆问题：haxelib git 会 --depth 1 克隆后 checkout 指定 SHA，
# 在 macOS/Linux 上会报 "unable to read tree"，因此改成自己 clone --filter=blob:none + haxelib dev。
#   ./tools/install_deps.sh /path/to/engine [retry]
set -euo pipefail

ENGINE="${1:?用法: install_deps.sh <engine-root> [retry]}"
RETRY="${2:-2}"
REPO_DIR="${DEPS_DIR:-$HOME/hmm-libs}"
mkdir -p "$REPO_DIR"

python3 - "$ENGINE" "$REPO_DIR" "$RETRY" <<'PY'
import json, os, subprocess, sys, time

engine, repo_dir, retry = sys.argv[1], sys.argv[2], int(sys.argv[3])
deps = json.load(open(os.path.join(engine, "hmm.json")))["dependencies"]
print(f"依赖总数: {len(deps)}")
failed = []

def run(cmd, cwd=None):
    return subprocess.run(cmd, cwd=cwd, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT).returncode

for d in deps:
    name = d["name"]
    if d.get("type") == "haxelib":
        ok = False
        for i in range(1, retry + 1):
            print(f"[haxelib] {name} {d.get('version')} 第{i}次", flush=True)
            if run(["haxelib", "--global", "install", name, str(d.get("version", "")), "--quiet"]) == 0:
                ok = True
                break
            time.sleep(3)
        if not ok:
            failed.append(f"{name}(haxelib)")
        continue

    target = os.path.join(repo_dir, name, "git")
    ok = False
    for i in range(1, retry + 1):
        print(f"[git] {name} {str(d.get('ref'))[:12]} 第{i}次", flush=True)
        subprocess.run(["rm", "-rf", target])
        os.makedirs(os.path.dirname(target), exist_ok=True)
        if run(["git", "clone", "--filter=blob:none", "--quiet", d["url"], target]) == 0:
            if run(["git", "-C", target, "checkout", "--quiet", str(d.get("ref", "HEAD"))]) == 0:
                ok = True
                break
        time.sleep(3)
    if not ok:
        failed.append(f"{name}(git)")

for d in deps:
    if d.get("type") == "haxelib":
        continue
    path = os.path.join(repo_dir, d["name"], "git")
    if d.get("dir"):
        path = os.path.join(path, d["dir"])
    if not os.path.isdir(path):
        continue
    if run(["haxelib", "--global", "dev", d["name"], path, "--quiet"]) != 0:
        failed.append(f"{d['name']}(dev)")

print("---- 依赖安装结果 ----")
subprocess.run(["haxelib", "--global", "list"])
if failed:
    print("依赖安装失败: " + ", ".join(failed))
    sys.exit(1)
print("全部依赖安装完成")
PY