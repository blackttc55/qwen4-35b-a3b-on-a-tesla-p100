# Qwen4-35B-A3B on a Tesla P100 (16 GB) — Strata 0.1.77, SM60

**89 tok/s chat / 100 tok/s code decode, 817 tok/s prefill — on a single 2016 Pascal card with no
tensor cores, at its factory 1328 MHz ceiling.**

Qwen4-35B-A3B is a 35B-parameter MoE (3B active, 256 experts top-8) shipped as 32 GB of GGUF. This
page documents serving it from one **Tesla P100-PCIE-16GB** with [Strata](https://strata.run)'s
`q4_lite` engine built for **sm_60**, including the exact build, the full JSON config, every measured
arm, and the rejected knobs.

| | |
|---|---|
| Model | `Qwen4-35B-A3B-abliterated-UD-Q4_K_M` (35.5 GB on disk) + 2026-12-07 MTP draft head |
| Engine | Strata **0.1.77** (`v0.2.29`), `q4_lite` geometry, CUDA 12.9, **sm_60 only** |
| Card | Tesla P100-PCIE-16GB, GP100, sm_60, 16 GiB HBM2, 1328 MHz / 715 MHz (firmware max) |
| Decode | **89.2 chat / 99.6 code tok/s** (Q4_K_M, warm mean, 256-token generations, T=0) |
| Prefill | **817 @18K · 721 @156K tok/s** |
| Resident experts | 3,803 / 10,240 in 6.97 GiB of VRAM — **37% residency is enough** (see the quant sweep) |
| Context | 262,144 tokens (`--kv int8`, 32,768 KV cells resident) |
| Host | i9-9820X (10C/20T), 64 GiB DDR4-2400, CachyOS kernel 7.3.8, driver 580.196.07 |

---

## TL;DR

```
GPU: Tesla P100 16 GB, sm_60, 1328 MHz (max), 209–241 W of 250 W, 51–53 °C
Chat  89.2 tok/s      Code  99.6 tok/s      Draft acceptance 67% / 81%   (Q4_K_M)
Prefill 817 tok/s @18K, 721 @156K             Load time 30 s
```

That is **+10% chat / +10% code over the IQ4_XS configuration** this box served before the sweep, on the
same engine and the same card — the quant family, not the bytes, decided it. Against a GTX 1070 on the
same engine (59–61 / 65–67 tok/s with the best 2-bit) it is **~1.5×**, and against llama.cpp on the same
P100 (48.4 / 45.9 tok/s) it is **~2.1×**.

---

## Hardware

| | |
|---|---|
| GPU | **Tesla P100-PCIE-16GB** — GP100, sm_60, 16,384 MiB HBM2 (4096-bit), BAR1 16 GiB, ECC **off** |
| Bus | `65:00.0`, PCIe 3.0 x16 (the x16 slot) |
| Clocks | **1328 MHz SM / 715 MHz mem — both are the firmware/VBIOS maximum**, not a soft cap |
| Power | 250 W limit (max `-pl`); observed 209–241 W under decode load |
| Display GPU | GTX 1070 (sm_61) on `17:00.0`, untouched, not used by the model |
| CPU | Intel i9-9820X, 10C/20T, 4.4 GHz all-core, 3.0 GHz mesh |
| RAM | 64 GiB DDR4-2400, 4×16 GiB, quad-channel, ~43 GB/s triad measured |
| OS | CachyOS, kernel **7.3.8-1-cachyos** |
| Driver | NVIDIA **580.196.07** (last branch with Pascal support) |
| CUDA | 12.9.86 (`nvcc`), host compiler **g++-14** (nvcc 12.9 refuses newer) |
| Python | 3.14.10 in the Strata venv |

> **Note on the second card.** This box normally runs two P100s in a layer split. On the 2026-12-08
> boot the second card (`18:00.0`) was **not enumerated** — absent from `lspci`, and
> `echo 1 > /sys/bus/pci/rescan` did not bring it back. Every number on this page is therefore
> **single-card**. The two-card split remains ~15–20% faster on prefill-heavy work.

---

## Why an sm_60 build exists at all

`STRATA_GEOMETRY=q4_lite` is a **compile-time** shape (2048 embd / 40 layers / 16:2 heads / 32 GDN
value heads / 256 experts top-8 / ff 512 / hc_lr 256) and `CMAKE_CUDA_ARCHITECTURES` is likewise
baked in. The shipped P100 binary carries **0 `sm_61` symbols**, so it cannot run on GP104 (there is
no PTX to JIT either); conversely an sm_61 build is **useless on the P100**. Two separate binaries
are the only way to cover both cards:

| build | arch | runs on | cubins |
|---|---|---|---|
| `q4lite-0.1.77-sm61` | 61 | GTX 1070 (GP104) | 59 `sm_61` |
| **`q4lite-0.1.77-p100`** | **60** | **Tesla P100 (GP100)** | **60 `sm_60`, 0 `sm_61`** |

Verify any build before trusting it:

```console
$ cuobjdump --list-elf strata | sed 's/.*sm_/sm_/' | sort | uniq -c
     60 sm_60.cubin
```

---

## Build

```bash
# 1. source (engine version 0.1.77 == Strata release v0.2.29)
cd ~/Projects && git clone https://github.com/kuraneko1/Strata.git Strata-0.2.29
cd Strata-0.2.29 && git checkout v0.2.29          # commit 3f72fa282

# 2. build (scripts/build-q4lite-0177-sm60.sh)
CUDA=$HOME/Projects/Strata-build/cuda-12.9.2-glibc244
HOSTCC=/usr/bin/g++-14
mkdir -p ~/Projects/Strata-build/q4lite-0.1.77-p100
cd ~/Projects/Strata-build/q4lite-0.1.77-p100
export NVCC_PREPEND_FLAGS="-ccbin $HOSTCC"

cmake -G Ninja ~/Projects/Strata-0.2.29/engine \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_CUDA_ARCHITECTURES=60 \
  -DCMAKE_CUDA_COMPILER="$CUDA/bin/nvcc" \
  -DCMAKE_CUDA_HOST_COMPILER="$HOSTCC" \
  -DSTRATA_GEOMETRY=q4_lite -DSTRATA_ENABLE_CUDA=ON \
  -DSTRATA_ENABLE_HIP=OFF -DSTRATA_ENABLE_SYCL=OFF \
  -DSTRATA_EXPERIMENTAL_SM60=ON -DSTRATA_BUILD_TESTS=OFF \
  -DSTRATA_BUILD_SPLIT=OFF -DSTRATA_BUILD_INKLING=ON \
  -DSTRATA_BUILD_INKLING2=ON -DSTRATA_BUILD_LING32=OFF \
  -DSTRATA_BUILD_HY4=OFF -DSTRATA_BUILD_HY4_FLASH=OFF \
  -DSTRATA_AMD_COMMUNITY_TUNING=ON

ninja -j12 strata        # 151 targets, ~7 min from a fresh tree
./strata --version       # strata 0.1.77
```

Notes that cost time to learn:

- **`-j12`, not `-j$(nproc)`.** ptxas on `native_mmvq` is the long pole and memory-hungry; 20 parallel
  nvcc jobs on 64 GiB is a bad trade.
- **g++-14 is mandatory.** nvcc 12.9 refuses any host compiler newer than GCC 14; this distro
  defaults to 16. `NVCC_PREPEND_FLAGS="-ccbin /usr/bin/g++-14"` and
  `CMAKE_CUDA_HOST_COMPILER=/usr/bin/g++-14` both, plus `CUDAHOSTCXX`.
- **`STRATA_EXPERIMENTAL_SM60=ON` + arch 60.** The sm_60 code paths (Q8 dense store, MTP stage-0 /
  Q8, Q4-OPT kernels) are behind the experimental flag and are worth **+7.2% decode** (SM60 perf set)
  and **+7.3% decode** (`STRATA_Q4_OPT`) — measured, not assumed.
- Binary is 123 MB with 60 fatbin entries.

---

## Model files

| piece | size | note |
|---|---:|---|
| trunk view (`qwen4-abl-trunk40.gguf`) | 19 GB | 40-block view of the UD-IQ4_XS shards |
| pack (`pack-qwen4-abl`) | 18 GB | pre-sliced native int8 expert blocks |
| MTP drafter (`mtp-qwen4-rt-20261207`) | 1.9 GB | 2026-12-07 weight sync, runtime layout |
| PLE table | — | read from **shard 2** via `--ple-gguf` |

Host RAM while serving: ~22 GiB RSS (experts are streamed from the pack; the pack stays in page
cache).

---

## Configuration

Live config: [`configs/strata-qwen-q4-077.json`](configs/strata-qwen-q4-077.json)

```json
{
  "exe": "…/Strata-build/q4lite-0.1.77-p100/strata",
  "model_name": "Qwen4-35B-A3B-abliterated-UD-IQ4_XS",
  "drafting": "mtp", "mtp": true,
  "gpu": [1], "parallel": 1, "port": 8081,
  "reasoning_budget_tokens": 512,
  "env": {
    "CUDA_DEVICE_ORDER": "PCI_BUS_ID",
    "STRATA_NO_ARENA_THP": "1",
    "STRATA_Q8_SM60": "1",
    "STRATA_MTP_STAGE0": "1",
    "STRATA_MTP_Q8_SM60": "1"
  },
  "args": [
    "--pack", "…/pack-qwen4-abl",
    "--native", "…/qwen4-abl-trunk40.gguf",
    "--native-dense-gguf", "…/qwen4-abl-trunk40.gguf",
    "--ple-gguf", "…/UD-IQ4_XS-00002-of-00002.gguf",
    "--expert-profile", "…/expert-profile-q4-35b.bin",
    "--expert-cache", "auto",
    "--max-context", "262144",
    "--kv", "int8", "--kv-resident", "32768",
    "--ple-io", "mmap",
    "--pcie-frac", "0.05",
    "--conversation-cache-mib", "2048",
    "--mtp", "…/mtp-qwen4-rt-20261207", "--spec", "3",
    "--vram-reserve-mib", "640",
    "--prefill", "16384"
  ]
}
```

| flag | value | why this value |
|---|---|---|
| `--prefill` | **16384** | **the single biggest win on one card: +13% prefill at 18K, +14% at 26K** vs the 3072 that was optimal for the two-card split |
| `--spec` | 3 | spec 4 costs −6% decode and −9pp acceptance; 2 is ~equal to 3, 6 is worse than no MTP |
| `--kv` / `--kv-resident` | `int8` / 32768 | k8v4 is within noise and less exact; int8 is the safe pick |
| `--max-context` | 262144 | native; costs 1.29 GiB pinned RAM, no decode impact |
| `--vram-reserve-mib` | 640 | leaves ~820 MiB free with the drafter loaded; the engine warns below 512 |
| `--pcie-frac` | 0.05 | 95%+ expert residency, so misses over PCIe stay rare |
| `--expert-cache` | auto | fills **5,325 experts / 8.45 GiB**, 96.6% hit rate |
| `STRATA_Q8_SM60` | 1 | Q8 dense store on GP100: biggest single win of the original port |
| `STRATA_MTP_STAGE0` / `STRATA_MTP_Q8_SM60` | 1 | MTP drafter in Q8 on Pascal; the pair is what gets acceptance to 70–85% |
| `STRATA_SPLIT_MTP_BATCH` | **omitted** | only helps the two-card layer split (batched draft K/V across the cut) |

Start it (the server must run from the source tree's `terminal/` directory — it imports
`serve.server`):

```bash
cd ~/Projects/Strata-0.2.29/terminal
PYTHONUNBUFFERED=1 STRATA_DECODE_TIMING=1 ~/.local/share/strata-qwen/venv/bin/python \
  -m serve.server --engine strata \
  --config ~/.local/share/strata-qwen/strata-qwen-q4-077.json \
  --host 127.0.0.1 --port 8081 --offline --no-api-key
# → filling the GPU's expert cache (5325 experts, 8.45 GiB of VRAM) … ready in 25 s
```

The systemd unit used on this box is in [`scripts/strata-qwen.service`](scripts/strata-qwen.service).

---

## Results

### Decode — 256-token generations, T=0, thinking off, warm mean of 5

Raw per-run values are in [`results/bench-p100-0177.txt`](results/bench-p100-0177.txt); the harness is
[`scripts/bench-0177.py`](scripts/bench-0177.py) (5 runs per prompt, first run discarded as warm-up,
`timings` read from the response, not wall clock).

| arm | chat tok/s | code tok/s | acceptance chat / code |
|---|---:|---:|---:|
| **0.1.77, prefill 16384 — LIVE** | **81.3** | **90.7** | 70.1% / 84.4% |
| 0.1.77, prefill 16384 (confirm run, port 8081) | 79.9 | 89.2 | 68.1% / 82.2% |
| 0.1.77, prefill 16384 (same arm, earlier boot) | 81.9 | 91.5 | 71.0% / 85.1% |
| 0.1.77, prefill 8192 | 77.5 | 90.5 | 65.1% / 84.5% |
| 0.1.77, prefill 3072 | 77.1 / 78.6 | 89.4 / 89.4 | 65–67% / 83% |
| 0.1.77, `--spec 4` | 77.3 | 85.7 | 60.7% / 72.4% |
| 0.1.75 (same config, A/B baseline) | 83.2 / 78.0 | 90.6 / 89.7 | 65–73% / 84% |

Per-run spread is **±3–4 tok/s**, so:

- **0.1.77 ≈ 0.1.75 on this card** (−0.5% chat / −0.2% code). Engine bumps do not move P100 speed;
  the last two generations measured identical (78.5 vs 78.6 tok/s) and this one is no different.
- **`--spec 4` is a real loss** (−6% decode, −9pp acceptance), so spec 3 stays.
- Chat and code differ by ~10 tok/s purely on draft acceptance (70% vs 84%).

### Prefill — the one knob that moved on a single card

| `--prefill` chunk | 3.2K prompt | 18K prompt | 23K prompt |
|---:|---:|---:|---:|
| 3072 | — | 724–725 | — |
| 8192 | — | 796 | — |
| **16384** | **716** | **817** | **823–826** |
| 32768 | — | 839 (16K prompt) | 825 |
| 65536 | — | — | 826 |

3072 was tuned for the **two-card split** (it minimises per-stage hand-off); on one card, bigger
chunks win outright. 8192 → 16384 is +2.6%; 16384 → 32768/65536 adds nothing measurable, so 16384 is
the pick (smaller transient buffer than 32768 at the same speed).


### Quant sweep on one P100 — Q4_K_M wins, and residency is not the reason

Same harness, same 0.1.77 sm60 binary, same drafter, spec 3, 256-token generations:

| quant | experts in RAM | resident in VRAM | chat | code |
|---|---:|---|---:|---:|
| IQ4_XS (previous live) | 17.45 GiB | 5,325 / 10,240 (52%) | 81.3 | 90.7 |
| IQ2_XS | 9.48 GiB | 9,961 / 10,240 (**97%**) | 83.7 | 86.0 |
| **Q4_K_M (live)** | 18.77 GiB | 3,803 / 10,240 (**37%**) | **89.2** | **99.6** |

Q4_K_M keeps **37% of its experts on the card** and still beats the configs holding 52% and 97%. Decode
here is bounded by the dequant kernel, not by weight bytes: Q4_K/Q5_K are plain scale multiplies, while
IQ4_XS and IQ2_S are 256-entry grid lookups that Pascal runs slowly. That is also why a 2-bit build of
this model measured +0.6% earlier (79.1 vs 78.6) — fewer bytes cannot help a lookup-bound window.

Tuning arms on the P100 (cache / pcie-frac / `STRATA_Q8_SM60`): 4,200 → 88.5/101.2, **5,200 → 89.4/102.2**,
6,500 → 89.3/98.6, and **`STRATA_Q8_SM60=0` costs 15%** (74.2/83.2). Keep Q8 on for GP100.

On the **GTX 1070** the ordering inverts, because 8 GB makes residency the binding term: IQ2_XS
(2,590 experts, 82% hit) **59–61 / 65–67** > IQ4_XS (855, ~50%) 53.4/60.9 > Q4_K_M (~600, ~35%)
48.6/53.8. Best 1070 arm at the time: `--expert-cache 2400 --pcie-frac 0.15` + `STRATA_Q8_SM60=0`, spec 3.

**2026-12-09 — the 1070 sweep went lower and got faster.** Seven tiers (IQ1_S, IQ1_M, IQ2_XS, Q2_K_XL,
IQ3_XXS, Q3_K_XL, Q4_K_M) on the same harness: **UD-IQ1_S now leads at 67.3 chat / 76.0 code** on a
6.89 GiB expert set — **93.5% resident** at a 3800-slot cache, `--pcie-frac 0.05`, `STRATA_Q8_SM60=0`.
That is +13%/+17% over IQ2_XS, and it is the same residency physics read from the other end: the
smallest expert set that still answers well is the fastest one on 8 GB. Needs `v0.2.29` /
`strata 0.1.77` (low-bit expert types 16/17/19/22/29); on older engines an IQ1_S file will not load.
Write-up: [1070 repo RESULTS-1070-QUANT-SWEEP-2026-12-09](https://github.com/blackttc55/qwen4-35b-on-a-gtx-1070).

### 8 GB vs 16 GB — the two cards side by side (2026-12-09)

The same eight quant tiers were swept on a GTX 1070 as well, each card tuned to its own ceiling.
Full page: **[docs/compare.html](https://blackttc55.github.io/qwen4-35b-a3b-on-a-tesla-p100/compare.html)**
· data: [`results/comparison-2026-12-09.json`](results/comparison-2026-12-09.json).

| | GTX 1070 8 GB | Tesla P100 16 GB |
|---|---|---|
| best tier at full speed | UD-IQ1_S, 6.89 GiB experts, **93.5%** resident | UD-Q4_K_M, 18.77 GiB experts, 89% resident |
| decode chat / code | 67.3 / 76.0 | **91.3 / 102.9** (8K ctx) · 88.2 / 100.6 (256K ctx) |
| prefill @7.2K / 28.9K | 404 / 396 | **707 / 722** |
| context | 8K tuned, 32K possible (-3%) | 256K, no decode penalty |
| **ratio** | — | **1.35× decode, 1.75× prefill** |

The 1070's ladder is monotone in expert bytes (smaller file → more resident → faster); the P100's is flat
above ~9 GiB because everything fits. That is also what makes `STRATA_Q8_SM60=0` a *win* on the P100 at
100% residency (IQ2_XS 86.7/90.3 off vs 78.9/88.9 on) and a *loss* at 89% (Q4_K_M 73.2/84.2 off).

### Telemetry during the run

Sampled with `nvidia-smi dmon -i 1` ([`results/dmon-run.log`](results/dmon-run.log)):

| | |
|---|---|
| SM clock | **1328 MHz, pinned for the entire run** (min = max) |
| Mem clock | 715 MHz (max) |
| SM utilisation | 100% during decode, **memory utilisation only 18–19%** |
| Temperature | **51–53 °C** (throttle territory is mid-80s) |
| Power | 209–241 W peak of 250 W |
| VRAM | 15,566 → 15,732 MiB used of 16,384 |
| Xid / ECC errors | 0 / none (ECC disabled on this SKU config) |

**Decode is compute-bound, not bandwidth-bound** — 100% SM busy against 19% HBM utilisation, on a card
already at its firmware clock ceiling. That is why a 2-bit quant of the same model measured **+0.6%**
(79.1 vs 78.6 tok/s) despite 29% fewer expert bytes: fewer bytes cannot help a serialisation-bound
window. The only remaining hardware lever on this card is a second P100.

A representative engine-side window (`STRATA_DECODE_TIMING=1`):

```
strata decode timing: 4 windows, avg T 2.50, 2.00 tokens/window, 29.60 ms/window
  = verify 25.02 (GPU-reach wait 16.78 + per-layer host 5.81 [CPU 5.45] + stage 0.13)
  + draft 4.50 + commit 0.07; CPU experts 3.23 (4.67 entries), VRAM hits 15.32, PCIe 0.00
  decode expert cache hit rate: 96.6%     KV streaming: 99.88% of reads hit VRAM
```

### Cross-engine / cross-card comparison

Same model family, same box, all measured here; different harnesses are flagged.

| setup | decode chat/code tok/s | prefill | note |
|---|---:|---:|---|
| **1× P100, Strata 0.1.77 (this page)** | **81.3 / 90.7** | **817 @18K** | abliterated IQ4_XS, spec 3 |
| 1× P100, Strata 0.1.75 | 80.6 / 90.2 | 724 @18K | parity with 0.1.77 |
| 2× P100 layer split, Strata 0.1.74 | 79–81 | 888 / 1251 / 1277 @5.2K/26K/52K | base model pack, older drafter |
| 1× P100, llama.cpp b13046 (cache sweep best) | 48.4 / 45.9 | — | `-cmoe`, spec 1 |
| GTX 1070, Strata 0.1.77-sm61 | 47.4–60.5 | — | 10-request sweep, card also drives the display |
| GTX 1070, Strata 0.1.75-sm61 | 50.9 / 56.4 | — | uncontended run |
| GTX 1070, llama.cpp b13046 | 33.6 / 38.7 | — | `--moe-cache-mib 2000`, share 0.99 |

Why Strata beats llama.cpp ~1.8× on the same card: spec depth 3 vs 1, sm_60-tuned kernels that ggml
does not have (no DP4A on GP100 → generic dequant there), pre-sliced native int8 expert blocks, and
direct-I/O PLE reads. Strata pays for it with lower per-draft acceptance (70–85% vs 83–90%) — deeper
speculation, lower hit rate per draft.

---

## Reproduction

```bash
# 1. build (see above) → ~/Projects/Strata-build/q4lite-0.1.77-p100/strata
# 2. drop configs/strata-qwen-q4-077.json in ~/.local/share/strata-qwen/ and fix the paths
# 3. serve
./scripts/serve.sh ~/.local/share/strata-qwen/strata-qwen-q4-077.json 8081

# 4. benchmark (decode + prefill)
PORT=8081 python scripts/bench-0177.py 0.1.77-live
PORT=8081 python scripts/pf.py 26000 "26K"

# 5. watch the card while it runs
nvidia-smi dmon -i 1 -s pucvmet -d 1
```

Method discipline used for every number above:

- **Engine-side timings, not wall clock** (`timings.predicted_per_second` /
  `prompt_per_second` from the response), thinking **off**, `temperature 0`.
- **5 runs per prompt, first discarded** (load/warm-up); chat and code prompts are fixed and published
  in the harness so arms are comparable.
- **One fresh engine per configuration arm** (config changes are not hot-reloadable), 25 s load each.
- Comparisons are **interleaved between arms** and quoted against run-to-run noise (±3–4 tok/s here).
  A 2-tok/s difference between sessions is not a result on this box.

## Caveats

- **Single card.** The second P100 was missing on this boot, so the split numbers here are historical.
  With both cards, decode is 79–81 tok/s *with 0.1.74*; the split's advantage is prefill
  (1251 vs 826 @26K) rather than decode.
- **Engine parity.** 0.1.77 ≠ faster than 0.1.75 on GP100. Do not chase engine bumps for speed here.
- **ECC is off** on this P100 configuration and 1328 MHz is the firmware ceiling, so there is no clock
  headroom to buy throughput with (the open-driver `nvdriver` route is unvalidated on GP100).
- **`STRATA_PATTN_SM60=1` must not be set** for Qwen4 `q4_lite`: the sm_6x prompt-attention path
  segfaults (`dequant launch: an illegal memory access`) on a 2.5K-token prefill.
- Long prompts dominate wall time, not decode: an 86.5K-token prompt is ~105 s of prefill at 826 tok/s
  before the first token appears.

## Repository layout

```
README.md                     this page
configs/
  strata-qwen-p100-q4km-tuned.json   **LIVE** config (Q4_K_M, cache 4600, pcie 0.15, prefill 16384)
  strata-qwen-q4-077.json     previous LIVE config (IQ4_XS, cache auto)
  variants/                   the arms measured above (prefill 8192/32768/65536, spec 4, 0.1.75 A/B)
  reference/                  GTX 1070 configs (IQ4_XS on 0.1.77, and the tuned IQ2_XS one)
scripts/
  build-q4lite-0177-sm60.sh   one-command sm_60 rebuild
  serve.sh                    launcher (must run from Strata's terminal/ dir)
  bench-0177.py               decode harness: 2 prompts × 5 runs, 256 tokens, T=0
  pf.py                       prefill harness for an arbitrary prompt size
  strata-qwen.service         systemd user unit
results/
  bench-p100-0177.txt         raw per-run numbers for every arm
  dmon-run.log                nvidia-smi dmon during the final benchmark
  engine-decode-timing.txt    engine-side window breakdown
  1070-iq2-sweep.txt          every 1070 arm (cache / spec / pcie / Q8) with per-run numbers
  p100-q4km-sweep.txt         P100 Q4_K_M arms, done in the same harness
  env.txt                     hardware / driver / CUDA / engine inventory
```

*Measured 2026-12-08 on one Tesla P100-PCIE-16GB. Strata `v0.2.29` / engine 0.1.77 (commit
`3f72fa282`), CUDA 12.9.86, driver 580.196.07.*
