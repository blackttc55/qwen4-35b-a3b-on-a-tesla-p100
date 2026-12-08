# Pre-registered predictions — Z790 / 12100F → 14600K / DDR5-8000

Written 2026-12-08 **before** the swap. Scoring rule: an arm is "confirmed" if the measured warm mean
falls in the band, "falsified" if outside it — no post-hoc reinterpretation. Bands are ±1 run-to-run
spread (~4%), so anything inside them is a tie.

Reference points measured on this box (i9-9820X, DDR4-2400 4×16, Strata 0.1.77, IQ4_XS on a GTX 1070):
chat 53.4 / code 60.9 with 855 experts resident; triad 37.1 GB/s; pointer latency 88–96 ns.
The 12100F is 4P/8T ~4.3 GHz — expect it *below* the 9820X on CPU-expert work.

## A. CPU, memory held constant (both CPUs at DDR5-6000 CL32)

| arm (GTX 1070) | 12100F prediction | 14600K prediction | falsifier |
|---|---|---|---|
| IQ4_XS, 855 experts | 34–42 chat / 40–48 code | **62–72 / 70–80** | if 14600K ≤ 9820X's 53/61, clocks/IPC don't transfer |
| Q4_K_M, `auto` (~35% residency) | 30–38 / 36–44 | **58–68 / 66–76** | if the two CPUs are within 10%, the CPU isn't the term |
| IQ2_XS, 2400 experts (82% hit) | 52–58 / 60–66 | **58–64 / 66–72** | if the 14600K gains >20% here, my residency model is wrong |
| P100 Q4_K_M (GPU-bound) | 88–90 / 98–101 | 88–90 / 98–101 | **any** move > ±2% means the harness changed, not the CPU |

## B. Memory, CPU held constant (14600K at three speeds)

| DDR5 | triad prediction | 1070 IQ4_XS chat/code prediction |
|---|---|---|
| 5600 JEDEC | 78–86 GB/s | 60–68 / 68–76 (control) |
| **7200 tight** | **88–96 GB/s** | **62–72 / 70–80** |
| 8000 (if it posts) | 96–104 GB/s | +0 to +3% over 7200 |

Falsifiers: if 8000 gives **>+8%** over 7200 in tok/s, the workload is latency-sensitive after all and my
"bandwidth over latency for streaming experts" claim is wrong. If 5600 → 7200 moves **<3%**, the whole
memory-tuning thread is noise for this workload and only the CPU matters.

## C. The 12100F in absolute terms

If the 12100F lands **below 40 tok/s** on IQ4_XS while the P100 arms are unchanged, that is the clean
demonstration that a low-residency quant on an 8 GB card is a *CPU* workload, not a GPU one — which is
why the 1660 Super gist's numbers were CPU-bound (their i5-11600KF at 4.8 GHz beat our 9820X at 3.3).

## D. llama.cpp sanity check

Their exact Q4_K_M pair on the 14600K: **38–46 chat / 42–50 code** (their 1660 Super measured 41.1/41.6;
our 9820X managed 31.7/34.4). If Strata's advantage over llama.cpp shrinks from ~1.5× to ~1.1× on the
faster CPU, then Strata's win on this model was partly CPU-overhead masking, and that is worth knowing.
