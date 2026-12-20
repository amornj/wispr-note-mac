#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "$(uname -m)" != arm64 ]; then echo 'Apple Silicon is required.' >&2; exit 1; fi
xcodebuild -version
PYTHON="${PYTHON:-python3}"
if [ ! -x .venv/bin/python ]; then "$PYTHON" -m venv .venv; fi
.venv/bin/python -m pip install --disable-pip-version-check 'cmake==4.5.1' 'numpy==2.2.6'
export PATH="$PWD/.venv/bin:$PATH"
.venv/bin/python scripts/bootstrap.py "$@"
