"""把本地工作区同步到远端 main（走 Git Data API，不需要 git 通道）。

换了台机器、或者一直在云电脑上跑、本地 clone 落后十几个版本时用。
默认**只报告差异**，加 `--write` 才落盘。

    GH_TOKEN=... python3 tools/sync_pull.py             # 只看差什么
    GH_TOKEN=... python3 tools/sync_pull.py --write     # 真写

行尾按 `.gitattributes` 比对（用 `git hash-object --path`，和自己 commit 时存的
blob 一模一样），所以 Windows 检出不会被误判成「全部不同」。
远端独有的文件、本地独有的文件都会列出来，但**不删任何东西**。
"""
from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import urllib.request

REPO = os.environ.get("GH_REPO", "MGohWu/yipao")
TOKEN = os.environ.get("GH_TOKEN", "")
API = "https://api.github.com"
SKIP_DIRS = {".git", "node_modules", "__pycache__", ".workbuddy"}


def call(path: str) -> dict:
    req = urllib.request.Request(API + path)
    req.add_header("Authorization", "token " + TOKEN)
    req.add_header("Accept", "application/vnd.github+json")
    with urllib.request.urlopen(req, timeout=120) as resp:
        return json.loads(resp.read().decode())


def blob_sha(root: str, rel: str) -> str | None:
    out = subprocess.run(["git", "hash-object", "--path", rel, "--", rel],
                         cwd=root, capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else None


def local_files(root: str) -> list[str]:
    try:
        out = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"],
                             cwd=root, capture_output=True, text=True)
        if out.returncode == 0:
            return [p for p in out.stdout.splitlines() if p.strip()]
    except Exception:
        pass
    files = []
    for base, dirs, names in os.walk(root):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for n in names:
            files.append(os.path.relpath(os.path.join(base, n), root).replace("\\", "/"))
    return files


def main() -> int:
    if not TOKEN:
        print("先把 GH_TOKEN 设上")
        return 2
    write = "--write" in sys.argv
    root = os.getcwd()

    head = call(f"/repos/{REPO}/git/ref/heads/main")["object"]["sha"]
    tree = call(f"/repos/{REPO}/git/trees/{head}?recursive=1")
    remote = {e["path"]: e["sha"] for e in tree["tree"] if e["type"] == "blob"}
    print(f"远端 head {head[:8]}，{len(remote)} 个文件")

    local = {p: blob_sha(root, p) for p in local_files(root)}
    changed = [p for p in local if local[p] and p in remote and remote[p] != local[p]]
    missing = [p for p in remote if p not in local]
    extra = [p for p in local if p not in remote and local[p]]
    todo = sorted(set(changed + missing))

    print(f"内容不同 {len(changed)} / 本地缺 {len(missing)} / 远端没有 {len(extra)}")
    for p in todo[:40]:
        print("  ~", p)
    if len(todo) > 40:
        print(f"  … 还有 {len(todo) - 40} 个")

    if not write:
        print("\n只报告，没动文件。确认无误后加 --write 落盘。")
        return 0

    for i, path in enumerate(todo, 1):
        data = call(f"/repos/{REPO}/git/blobs/{remote[path]}")
        raw = base64.b64decode(data["content"])
        target = os.path.join(root, path)
        os.makedirs(os.path.dirname(target) or ".", exist_ok=True)
        with open(target, "wb") as fh:
            fh.write(raw)
        if i % 25 == 0 or i == len(todo):
            print(f"  写入 {i}/{len(todo)}")
    print(f"完成：{len(todo)} 个文件已对齐到远端。")
    if extra:
        print(f"注意：{len(extra)} 个本地文件远端没有（未删除，自己判断要不要清）：")
        for p in extra[:10]:
            print("  +", p)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
