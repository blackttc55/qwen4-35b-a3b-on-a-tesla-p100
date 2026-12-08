# Z790 test runbook — 12100F first, then 14600K, DDR5-8000 sticks

Nothing needs the 14600K to post to be useful: the **12100F arm is the baseline that makes the
14600K arm interpretable**. Two CPUs, one set of sticks, same harness.

## The design (read this before changing anything)

The whole run is only worth something if the two CPUs can be compared with **one** variable between
them. That means:

1. **Common memory point.** Run *both* CPUs at the same memory speed first — **DDR5-6000 CL32** is the
   safe common denominator (the 12100F's IMC will not do 8000; it typically tops out 6400–7000 on two
   DIMMs, the 14600K 7400–7800). This arm isolates the **CPU** with memory held constant.
2. **Each CPU at its own maximum.** 12100F at whatever it trains (call it 6400), 14600K at 7200 or
   better. This arm is the **real-world** number you actually get to keep.
3. **JEDEC control** (5600, XMP off) on both. If the JEDEC and the tuned arms differ by <3%, the memory
   tuning was noise and you can stop chasing 7200.

Record the exact speed + primaries + SA/VDDQ with every arm, or the tok/s numbers are unattributable.
`collect.sh` grabs `dmidecode` memory strings, but XMP-set primaries are **not** visible there — write
them in `results/arms.log` by hand (one line per arm).

## Before the first run

- BIOS: latest for the board; microcode **0x12B+**; **Intel Default** profile; MCE/OC off; XMP is fine.
- Memory: 2 DIMMs only (A2/B2), airflow over the sticks, VDD/VDDQ 1.40–1.45 for 7200, higher for 7600+.
- Validate memory *before* benchmarking: TM5/Karhu ~30 min, y-cruncher 2.5b, then `memlat.c` soak. Consumer
  DDR5 has no end-to-end ECC — an unstable stick gives plausible garbage and fake tok/s.
- Clock sanity: `lscpu` before/after each CPU swap, and note package power / peak temp for the run.

## Order of arms

**Step 1 — characterise the box (10 min per CPU), no model needed:**
```bash
cd cpu-bench && gcc -O2 -march=native -o memlat memlat.c &&
python3 cpu_bench.py --label 12100F-6000      # emits CPU-BENCH-12100F-6000.md + JSON
```
Then the same with the 14600K. Diff the two `CPU-BENCH-*.md` files — triad, latency, sgemm, zstd,
AES, and the llama.cpp CPU-only decode/prefill row are all in there.

**Step 2 — the Strata arms.** One command each; everything lands in `results/arms.log`:
```bash
./scripts/run-arm.sh <label> configs/<cfg>.json <cache> 3 PORT=8091 [k=v ...]
```
Arms that matter (keep the same order for both CPUs — interleaving beats batch-then-batch):

| # | config | cache | why |
|---|---|---|---|
| 1 | `gtx1070-iq4xs.json` | `855` | the arm where the CPU is the bottleneck (≈50% residency) → biggest CPU delta |
| 2 | `gtx1070-iq4xs.json` | `600` | same, with headroom (the arm that never froze) |
| 3 | `gtx1070-q4km.json` | `auto` | lowest residency (~35%) → most CPU-exposed |
| 4 | `gtx1070-iq2xs.json` | `2400` | high residency (82%) → CPU barely matters; the control |
| 5 | `p100-q4km.json` | `4600` | GPU-bound control: should not move at all (±1%) |

For the P100 arms use `PORT=8082` (the 1070 uses 8091; the two bench harnesses differ by port).

**Step 3 — llama.cpp, same model, on the same box** (the gist's exact pair is in
`~/Downloads/qwen4-uncensored/`; transfer it too):
```bash
llama-server -m Qwen4-35B-A3B-Uncensored-Target-Q4_K_M.gguf \
  -md mtp-Qwen4-35B-A3B-Uncensored-Q8_0.gguf --spec-type draft-mtp -ngld 99 --spec-draft-n-max 1 \
  -ngl 99 -cmoe --moe-cache-mib 2000 --moe-cache-cpu-share 0.99 \
  -ot per_layer_token_embd=CPU -fa on -c 2048 -ub 256 -b 256 -t 10 -tb 10 \
  --load-mode mmap -np 1 --host 127.0.0.1 --port 8090
```
Their 1660 Super got 41.1/41.6 with this; our 1070 got 31.7/34.4. This arm says how much of the gap
was the CPU.

**Step 4 — collect:** `./scripts/collect.sh 12100F-6000` → one tarball with arms.log, env, kernel log,
and the CPU-bench output. Send that back and the numbers go straight into the comparison tables.

## What to transfer to that box

`MANIFEST.txt` lists it with sizes. In short: this kit, the Strata binary + `terminal/` tree, the three
packs, the trunk40 views, the PLE shard, the MTP drafter. Everything is already on this box, so a USB
stick or an rsync over the LAN is the fastest path.

## Pre-registered predictions

`prereg.md` — written before the swap, so the results cannot be read backwards afterwards.
