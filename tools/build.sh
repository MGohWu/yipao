#!/usr/bin/env bash
# 薄壳，真正的活都在 build.py 里，这样 macOS / Git Bash / Linux 都是一个行为。
set -euo pipefail
exec python3 "$(dirname "$0")/build.py" "$@"
