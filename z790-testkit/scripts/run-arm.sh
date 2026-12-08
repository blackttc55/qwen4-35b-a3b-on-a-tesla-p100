#!/bin/bash
# One measured arm on the Z790 box.
#
#   ./run-arm.sh <label> <config.json> <expert-cache> <spec> [PORT=nnnn] [KEY=VAL ...]
#
# e.g. ./run-arm.sh iq4-12100f-6400 gtx1070-iq4xs auto 3 PORT=8091 \
#        pcie=0.15 cache_mib=1024
#
# Environment (override as needed):
#   STRATA_PY        python that can `-m serve.server`   (default: strata venv)
#   STRATA_TERMINAL  the Strata source tree's terminal/   (default: 0.2.29 checkout)
#   STRATA_DATA      where pack-*/ and mtp-* live          (default: ~/.local/share/strata-qwen)
#
# Everything is appended to results/arms.log; the engine+server logs stay in /tmp.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
KIT=$(dirname "$HERE")
PY=${STRATA_PY:-$HOME/.local/share/strata-qwen/venv/bin/python}
TERM_DIR=${STRATA_TERMINAL:-$HOME/Projects/Strata-0.2.29/terminal}
DATA=${STRATA_DATA:-$HOME/.local/share/strata-qwen}
PORT=8091

LABEL=${1:?label}; CFG=${2:?config.json}; CACHE=${3:?expert-cache}; SPEC=${4:?spec}; shift 4
declare -A KV
for a in "$@"; do
  case $a in
    PORT=*) PORT=${a#PORT=} ;;
    *=*) KV[${a%%=*}]=${a#*=} ;;
    *) echo "ignoring arg: $a" ;;
  esac
done

mkdir -p "$KIT/results"
CFGOUT=/tmp/cfg-$LABEL.json
PAIRS=(); for k in "${!KV[@]}"; do PAIRS+=("$k=${KV[$k]}"); done
"$PY" - "$CFG" "$CFGOUT" "$LABEL" "$CACHE" "$SPEC" ${PAIRS[@]+"${PAIRS[@]}"} <<'PY' || exit 1
import json, sys, os
src, out, label, cache, spec = sys.argv[1:6]
kv = sys.argv[6:]
c = json.load(open(os.path.expanduser(src)))
a = c['args']
a[a.index('--expert-cache')+1] = cache
a[a.index('--spec')+1] = spec
c['log'] = f"/tmp/engine-{label}.log"
for item in kv:
    if not item: continue
    k, v = item.split('=', 1)
    if k == 'prefill':  a[a.index('--prefill')+1] = v
    elif k == 'pcie':   a[a.index('--pcie-frac')+1] = v
    elif k == 'vram':   a[a.index('--vram-reserve-mib')+1] = v
    elif k == 'ctx':    a[a.index('--max-context')+1] = v
    else:               c.setdefault('env', {})[k] = v
json.dump(c, open(out, 'w'), indent=2)
PY

fuser -k $PORT/tcp 2>/dev/null; sleep 3
( cd "$TERM_DIR" && PYTHONUNBUFFERED=1 setsid nohup "$PY" -m serve.server --engine strata \
    --config "$CFGOUT" --host 127.0.0.1 --port "$PORT" --offline --no-api-key \
    > "/tmp/serve-$LABEL.log" 2>&1 < /dev/null & )

for _ in $(seq 1 60); do
  sleep 4
  curl -s -m 2 "http://127.0.0.1:$PORT/health" 2>/dev/null | grep -q '"loaded": true' && break
done
if ! curl -s -m 3 "http://127.0.0.1:$PORT/health" | grep -q '"loaded": true'; then
  echo "ARM $LABEL | FAILED TO LOAD (see /tmp/serve-$LABEL.log)" | tee -a "$KIT/results/arms.log"
  tail -5 "/tmp/serve-$LABEL.log" | sed 's/^/    /' | tee -a "$KIT/results/arms.log"
  exit 1
fi

CACHED=$(grep -o 'filling the GPU.s expert cache ([0-9]* experts, [0-9.]* GiB' "/tmp/serve-$LABEL.log" | tail -1)
FREE=$(nvidia-smi --query-gpu=index,memory.free --format=csv,noheader,nounits | tr '\n' ' ')

echo "ARM $LABEL | port $PORT | cache=$CACHE spec=$SPEC | $CACHED | free(MiB) $FREE" | tee -a "$KIT/results/arms.log"

if [ "$PORT" = "8091" ]; then
  OUT=$(timeout 1200 "$PY" "$HERE/bench_strata.py" "$LABEL" 2>&1 | tail -3)
else
  OUT=$(PORT=$PORT timeout 1200 "$PY" "$HERE/bench-0177.py" "$LABEL" 2>&1 | tail -4)
fi
echo "$OUT" | tee -a "$KIT/results/arms.log"
grep -oE "expert cache [0-9.]+% hit" "/tmp/serve-$LABEL.log" 2>/dev/null | tail -2 | sed 's/^/    /' | tee -a "$KIT/results/arms.log"
fuser -k $PORT/tcp 2>/dev/null; sleep 3
