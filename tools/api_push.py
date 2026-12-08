"""把一个或多个本地文件写进远端 main（Git Data API），不碰历史。

用途：受限网络里 github.com:443 的 git 通道会被拦，只有 api.github.com 通。
这种时候还能改仓库——本项目的改动长期就是这么推上去的。

    GH_TOKEN=... python3 tools/api_push.py "提交说明" 路径1 路径2 ...
    GH_TOKEN=... python3 tools/api_push.py "删掉废弃文件" --delete docs/old.md
    GH_TOKEN=... python3 tools/api_push.py "整个目录" tools/

路径相对仓库根目录；给目录会自动展开里面所有文件。行尾按 .gitattributes 归一化
（走 git hash-object，和正常 commit 存的东西一模一样），不会把 CRLF 混进仓库。
"""
from __future__ import annotations

import base64
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

REPO = os.environ.get("GH_REPO", "MGohWu/yipao")
TOKEN = os.environ.get("GH_TOKEN", "")
API = "https://api.github.com"


def call(method: str, path: str, payload: dict | None = None) -> dict:
    """带重试：本项目的网络里 502/503 和 429 很常见，一次失败不代表逻辑错。"""
    data = json.dumps(payload).encode() if payload is not None else None
    last = ""
    for attempt in range(6):
        req = urllib.request.Request(API + path, data=data, method=method)
        req.add_header("Authorization", "token " + TOKEN)
        req.add_header("Accept", "application/vnd.github+json")
        if data:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                body = resp.read()
                return json.loads(body.decode()) if body else {}
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:500]
            last = f"{method} {path} -> {exc.code}\n{detail}"
            if exc.code in (429, 500, 502, 503, 504) and attempt < 5:
                time.sleep(2 + attempt * 2)
                continue
            raise SystemExit(last)
        except urllib.error.URLError as exc:
            last = f"{method} {path} -> {exc.reason}"
            if attempt < 5:
                time.sleep(2 + attempt * 2)
                continue
            raise SystemExit(last)
    raise SystemExit(last or f"{method} {path} -> 未知错误")


def repo_root() -> str:
    out = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit("当前目录不在 git 仓库里")
    return out.stdout.strip()


def norm(p: str) -> str:
    """统一成仓库相对路径。注意只能剥开头的 './'，不能 lstrip('./')——那会把 .gitignore 剥成 gitignore。"""
    p = p.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p.lstrip("/")


def index_mode(root: str, rel: str) -> str:
    """用 git 索引里的模式（100644 / 100755），Windows 检出也能把 build.sh 的可执行位带上。"""
    out = subprocess.run(["git", "ls-files", "-s", "--", rel], cwd=root,
                         capture_output=True, text=True).stdout.strip()
    return out.split()[0] if out else "100644"


def blob_of(root: str, rel: str) -> str:
    """按 .gitattributes 归一化后写进本地对象库，返回 blob sha。"""
    out = subprocess.run(["git", "hash-object", "-w", "--path", rel, "--", rel],
                         cwd=root, capture_output=True, text=True)
    if out.returncode != 0:
        raise SystemExit(f"hash-object 失败: {rel}\n{out.stderr}")
    return out.stdout.strip()


def main() -> int:
    if not TOKEN:
        print("先把 GH_TOKEN 设上")
        return 2
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return 2
    message, rest = args[0], args[1:]

    deletes, paths = [], []
    it = iter(rest)
    for item in it:
        if item == "--delete":
            deletes.append(next(it))
        else:
            paths.append(item)

    root = repo_root()
    os.chdir(root)

    files: list[str] = []
    for p in paths:
        p = norm(p)
        if os.path.isdir(p):
            for base, _, names in os.walk(p):
                for n in sorted(names):
                    files.append(os.path.join(base, n).replace("\\", "/"))
        elif os.path.isfile(p):
            files.append(p)
        else:
            raise SystemExit(f"找不到: {p}")

    head = call("GET", f"/repos/{REPO}/git/ref/heads/main")["object"]["sha"]
    base_tree = call("GET", f"/repos/{REPO}/git/commits/{head}")["tree"]["sha"]
    print(f"远端 head {head[:8]}")

    entries, expect = [], {}
    for rel in files:
        sha = blob_of(root, rel)
        raw = subprocess.run(["git", "cat-file", "blob", sha], cwd=root,
                             capture_output=True).stdout
        blob = call("POST", f"/repos/{REPO}/git/blobs",
                    {"content": base64.b64encode(raw).decode(), "encoding": "base64"})
        entries.append({"path": rel, "mode": "100644", "type": "blob", "sha": blob["sha"]})
        expect[rel] = blob["sha"]
        print(f"  blob {rel}  {len(raw)}B")
    for rel in deletes:
        entries.append({"path": norm(rel), "mode": index_mode(root, rel),
                        "type": "blob", "sha": None})
        print(f"  del  {rel}")

    if not entries:
        print("没有要提交的东西")
        return 1

    tree = call("POST", f"/repos/{REPO}/git/trees", {"base_tree": base_tree, "tree": entries})
    commit = call("POST", f"/repos/{REPO}/git/commits",
                  {"message": message, "tree": tree["sha"], "parents": [head]})
    call("PATCH", f"/repos/{REPO}/git/refs/heads/main", {"sha": commit["sha"], "force": False})
    print(f"已提交 {commit['sha'][:8]}  {message.splitlines()[0]}")

    remote = {e["path"]: e["sha"] for e in
              call("GET", f"/repos/{REPO}/git/trees/{commit['sha']}?recursive=1")["tree"]
              if e["type"] == "blob"}
    bad = [p for p, s in expect.items() if remote.get(p) != s]
    gone = [p for p in deletes if norm(p) in remote]
    if bad or gone:
        print("⚠ 校验没过：", bad + gone)
        return 1
    print(f"校验通过：{len(expect)} 个文件与本地一致")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
