#!/usr/bin/env bash
# Build all baseline binaries into baselines/bin/:
#   triangle, bin2poly (CPU)  and  gdp2d (GPU, skipped if no nvcc).
# On Bhavani run this on the LOGIN node: compute nodes have no C headers, so
# the SLURM jobs only run these binaries and never compile.
#   bash baselines/build.sh            # everything
#   bash baselines/build.sh cpu        # only triangle + bin2poly
# Env overrides: CUDA_MODULE=cuda/11.3, HOSTCXX=/usr/bin/g++, ARCH=sm_80
set -euo pipefail
cd "$(dirname "$0")"
WHAT=${1:-all}

echo "== CPU: triangle, bin2poly ($(gcc --version | head -1))"
make -s -B
tmp=$(mktemp -d); cp tests/A.poly "$tmp/"
bin/triangle -Q -pq20 "$tmp/A.poly" && echo "triangle OK"; rm -rf "$tmp"

[ "$WHAT" = cpu ] && exit 0

if ! command -v nvcc >/dev/null 2>&1 && command -v module >/dev/null 2>&1; then
  module load "${CUDA_MODULE:-cuda/11.3}" || true
fi
if ! command -v nvcc >/dev/null 2>&1; then echo "== GPU: nvcc not found, skipping gdp2d"; exit 0; fi

# CUDA <= 11 rejects gcc > 10; fall back to the system gcc (8.5 on Bhavani).
if [ -z "${HOSTCXX:-}" ]; then
  HOSTCXX=g++
  nvmaj=$(nvcc --version | sed -n 's/.*release \([0-9]*\)\..*/\1/p')
  gmaj=$(g++ -dumpversion 2>/dev/null | cut -d. -f1)
  if [ "${nvmaj:-12}" -le 11 ] && [ "${gmaj:-0}" -gt 10 ] && [ -x /usr/bin/g++ ]; then HOSTCXX=/usr/bin/g++; fi
fi
echo "== GPU: gdp2d ($(nvcc --version | tail -1), host compiler $HOSTCXX)"
make -s -C gDP2d/linux clean
# Without a visible GPU the Makefile builds sm_80 + PTX (runs on A30 and L40).
make -s -C gDP2d/linux HOSTCXX="$HOSTCXX" ${ARCH:+ARCH=$ARCH} -j8
