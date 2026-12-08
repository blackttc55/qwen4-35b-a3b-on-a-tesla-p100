#!/bin/bash
# One-command rebuild of the q4lite P100 engine from a Strata checkout.
#   ./build-q4lite-p100.sh ~/Projects/Strata-0.2.29 ~/Projects/Strata-build/q4lite-0.1.77-sm61
set -euo pipefail
SRC=${1:?source checkout (the one with engine/)}
OUT=${2:?build dir}
CUDA=$HOME/Projects/Strata-build/cuda-12.9.2-glibc244
HOSTCC=/usr/bin/g++-14
mkdir -p "$OUT" && cd "$OUT"
# nvcc 12.9 caps the host compiler at gcc 14; this box defaults to gcc 16.
export NVCC_PREPEND_FLAGS="-ccbin $HOSTCC"
cmake -G Ninja "$SRC/engine" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_CUDA_ARCHITECTURES=60 \
  -DCMAKE_CUDA_COMPILER="$CUDA/bin/nvcc" -DCMAKE_CUDA_HOST_COMPILER="$HOSTCC" \
  -DSTRATA_GEOMETRY=q4_lite -DSTRATA_ENABLE_CUDA=ON -DSTRATA_ENABLE_HIP=OFF \
  -DSTRATA_ENABLE_SYCL=OFF -DSTRATA_EXPERIMENTAL_SM60=ON -DSTRATA_BUILD_TESTS=OFF \
  -DSTRATA_BUILD_SPLIT=OFF -DSTRATA_BUILD_INKLING=ON -DSTRATA_BUILD_INKLING2=ON \
  -DSTRATA_BUILD_LING32=OFF -DSTRATA_BUILD_HY4=OFF -DSTRATA_BUILD_HY4_FLASH=OFF \
  -DSTRATA_AMD_COMMUNITY_TUNING=ON | tail -3
ninja -j12 strata 2>&1 | tail -3
./strata --version
