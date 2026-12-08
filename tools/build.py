"""dispatch 打包流水线 → 等它跑完 → 把 IPA 下到当前目录。

    python3 tools/build.py                # 默认 macos-26-intel
    python3 tools/build.py xcode-27       # 要 iOS 27 SDK / Duo 侧边控件形态时

只依赖标准库。需要 GH_TOKEN（classic PAT，勾 repo + workflow）。
受限网络里 github.com 的 git 通道可能不通，但 api.github.com 通就能用。
"""
from __future__ import annotations

import json
import os
import sys
import time
import urllib.error
import urllib.request
import zipfile

REPO = os.environ.get("GH_REPO", "MGohWu/yipao")
WORKFLOW = "build-ipa.yml"
TOKEN = os.environ.get("GH_TOKEN", "")
API = "https://api.github.com"


def call(method: str, path: str, payload: dict | None = None) -> dict:
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("Authorization", "token " + TOKEN)
    req.add_header("Accept", "application/vnd.github+json")
    if data:
        req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=60) as resp:
        body = resp.read()
        return json.loads(body.decode()) if body else {}


def no_redirect(url: str) -> str:
    """artifact 的 zip_url 要先拿 302 的 Location，再用无鉴权连接去下载。"""

    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *args, **kwargs):
            return None

    opener = urllib.request.build_opener(NoRedirect)
    req = urllib.request.Request(url)
    req.add_header("Authorization", "token " + TOKEN)
    try:
        opener.open(req, timeout=60)
    except urllib.error.HTTPError as exc:
        if exc.code in (301, 302, 303, 307, 308):
            return exc.headers["Location"]
        raise
    raise RuntimeError("预期 302，没拿到跳转地址")


def main() -> int:
    if not TOKEN:
        print("先把 GH_TOKEN 设上")
        return 2
    label = sys.argv[1] if len(sys.argv) > 1 else "macos-26-intel"

    # `--run <id>`：直接接管一次已经投出去的 run（比如脚本自己认错了 run）。
    if "--run" in sys.argv:
        run_id = sys.argv[sys.argv.index("--run") + 1]
        print(f"接管 run {run_id}")
        return wait_and_download(run_id)

    head = call("GET", f"/repos/{REPO}/git/ref/heads/main")["object"]["sha"]
    print(f"main head: {head[:8]}  runner: {label}")

    # 先记下现有的 run id。**不能只按 head_sha 认领**：同一个提交重投时，
    # 上一次（比如排队被平台取消的那个）head_sha 一模一样，会认错成旧的。
    before = {item["id"] for item in
              call("GET", f"/repos/{REPO}/actions/runs?event=workflow_dispatch&per_page=20")["workflow_runs"]}

    call("POST", f"/repos/{REPO}/actions/workflows/{WORKFLOW}/dispatches",
         {"ref": "main", "inputs": {"runner_label": label}})

    run = None
    for _ in range(30):
        time.sleep(4)
        runs = call("GET", f"/repos/{REPO}/actions/runs?event=workflow_dispatch&per_page=20")["workflow_runs"]
        for item in runs:
            if item["id"] in before:
                continue
            if item["head_sha"] == head and item["path"].endswith(WORKFLOW):
                run = item
                break
        if run:
            break
    if not run:
        print("没找到属于这次提交的 run；去网页上确认一下（列表可能还在显示旧 run）")
        return 1

    return wait_and_download(run["id"])


def wait_and_download(run_id: int) -> int:
    import re
    print(f"run {run_id}  https://github.com/{REPO}/actions/runs/{run_id}")

    last = ""
    deadline = time.time() + 45 * 60
    while time.time() < deadline:
        info = call("GET", f"/repos/{REPO}/actions/runs/{run_id}")
        state = f"{info['status']} {info['conclusion'] or '-'}"
        if state != last:
            print(f"[{time.strftime('%H:%M:%S')}] {state}")
            last = state
        if info["status"] == "completed":
            break
        time.sleep(20)

    if info.get("conclusion") != "success":
        print("\n没成功，各步骤状态：")
        for job in call("GET", f"/repos/{REPO}/actions/runs/{run_id}/jobs")["jobs"]:
            print(f"JOB: {job['name']} | {job['status']} | {job['conclusion']}")
            for step in job.get("steps", []):
                print(f"  {step['number']:>2} {step['name'][:40]:<40} {step['status']} {step['conclusion'] or ''}")
        return 1

    arts = call("GET", f"/repos/{REPO}/actions/runs/{run_id}/artifacts")["artifacts"]
    if not arts:
        print("跑完了但没有 artifact")
        return 1
    art = arts[0]
    print(f"artifact: {art['name']} ({art['size_in_bytes']} bytes)")

    location = no_redirect(art["archive_download_url"])
    zip_path = os.path.abspath(art["name"] + ".zip")
    with urllib.request.urlopen(location, timeout=600) as resp, open(zip_path, "wb") as fh:
        while chunk := resp.read(1 << 20):
            fh.write(chunk)

    with zipfile.ZipFile(zip_path) as zf:
        ipas = [n for n in zf.namelist() if n.lower().endswith(".ipa")]
        zf.extractall(".")
    print(f"解出: {', '.join(ipas) or '(没找到 .ipa)'}")

    version = ""
    try:
        text = open("ios/project.yml", encoding="utf-8").read()
        version = re.search(r'MARKETING_VERSION:\s*"([^"]+)"', text).group(1)
    except Exception:
        pass
    if ipas and version:
        target = f"Leap跑-{version}-unsigned.ipa"
        os.replace(ipas[0], target)
        print(f"已重命名为 {target} ({os.path.getsize(target)} 字节)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
