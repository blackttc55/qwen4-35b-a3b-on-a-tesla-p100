#!/bin/bash
# Serve Qwen4-35B-A3B on one Tesla P100 (Strata 0.1.77, sm_60 build).
#
#   ./serve.sh [config] [port]
#
# Defaults: configs/strata-qwen-q4-077.json , port 8081.
# The server must run from the STRATA SOURCE TREE's terminal/ dir (it imports serve.server).
set -euo pipefail

CFG=${1:-$HOME/.local/share/strata-qwen/strata-qwen-q4-077.json}
PORT=${2:-8081}
TERMINAL=$HOME/Projects/Strata-0.2.29/terminal
PY=$HOME/.local/share/strata-qwen/venv/bin/python

cd "$TERMINAL"
exec env PYTHONUNBUFFERED=1 STRATA_DECODE_TIMING=1 "$PY" -m serve.server \
  --engine strata --config "$CFG" --host 127.0.0.1 --port "$PORT" \
  --offline --no-api-key
