#!/bin/bash
# Bundle everything a result needs into one tarball: arms.log, engine/server logs, the
# kernel log of this boot, the memory/CPU identity, and the configs used.
#   ./collect.sh <label>
set -u
HERE=$(cd "$(dirname "$0")" && pwd); KIT=$(dirname "$HERE")
LABEL=${1:?label}
OUT="$KIT/results/$LABEL.tar.gz"
STAGE=$(mktemp -d)
mkdir -p "$STAGE/logs"
cp -f "$KIT/results/arms.log" "$STAGE/" 2>/dev/null
cp -f /tmp/serve-*.log /tmp/engine-*.log "$STAGE/logs/" 2>/dev/null
cp -f /tmp/cfg-*.json "$STAGE/" 2>/dev/null
{
  echo "== label: $LABEL"; date -Is; echo
  echo "== cpu"; lscpu | grep -E "^Model name|^CPU\(s\)|Thread|Core|Socket|MHz"
  echo; echo "== memory"; sudo -n dmidecode -t memory 2>/dev/null | grep -E "Speed|Manufacturer|Part Number|Size|Rank" | head -40 || echo "dmidecode needs root"
  echo; echo "== gpus"; nvidia-smi --query-gpu=index,name,memory.total,driver_version --format=csv
  echo; echo "== kernel"; uname -r
  echo; echo "== last 200 kernel lines"; dmesg 2>/dev/null | tail -200 || sudo -n dmesg | tail -200
} > "$STAGE/env.txt" 2>&1
cp -f "$KIT"/cpu-bench/CPU-BENCH-*.md "$STAGE/" 2>/dev/null
cp -f "$KIT"/cpu-bench/*.json "$STAGE/" 2>/dev/null
tar czf "$OUT" -C "$STAGE" . && rm -rf "$STAGE"
echo "wrote $OUT ($(du -h "$OUT" | cut -f1))"
