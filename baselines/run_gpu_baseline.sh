#!/usr/bin/env bash
#SBATCH --job-name=gdp2d-baseline
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --gres=gpu:1
#SBATCH --mem=48G
#SBATCH --time=04:00:00
#SBATCH --output=gdp2d-baseline-%j.out
#SBATCH --error=gdp2d-baseline-%j.err
#
# GPU baseline: gDP2d (Chen, Tan & Ong, GPU constrained Delaunay refinement) on
# every .poly test file under data/inputs/, results in baselines/output/gdp2d/<name>/.
#
# Bhavani cluster (SLURM, A30 / L40 GPUs), submit from the repo root or baselines/:
#   sbatch baselines/run_gpu_baseline.sh               # all test files, min angle 30
#   sbatch baselines/run_gpu_baseline.sh 20            # min angle 20
#   sbatch baselines/run_gpu_baseline.sh 20 1.2M a     # only the named files
#   sbatch -p gpu04 baselines/run_gpu_baseline.sh      # pick a partition/node (gpu04 = L40)
# Build first (login node): bash baselines/build.sh
# Locally (needs an NVIDIA GPU + nvcc):
#   bash baselines/run_gpu_baseline.sh [min_angle=30] [name ...]
#
# Env overrides: TLIM=600 (per-file timeout in seconds; angles above ~20.7 may not terminate), SIZE=0.12 (max edge length, 0 = none), EXTRA="--chew --old"
# (extra gdp2d flags), CUDA_MODULE=cuda/11.3.
set -euo pipefail

if [ -n "${SLURM_SUBMIT_DIR:-}" ]; then
  if [ -f "$SLURM_SUBMIT_DIR/baselines/Makefile" ]; then BASE="$SLURM_SUBMIT_DIR/baselines"
  else BASE="$SLURM_SUBMIT_DIR"; fi
else
  BASE="$(cd "$(dirname "$0")" && pwd)"
fi
cd "$BASE"
[ -f gDP2d/linux/Makefile ] || { echo "cannot find baselines/gDP2d (got $BASE)" >&2; exit 1; }

# CUDA runtime libraries for gdp2d (it is linked against cuda/11.3 on Bhavani).
if command -v module >/dev/null 2>&1; then module load "${CUDA_MODULE:-cuda/11.3}" 2>/dev/null || true; fi

# No compiling here (Bhavani compute nodes have no C headers): build first with
# `bash baselines/build.sh` on the login node.
for b in bin/gdp2d bin/bin2poly; do
  [ -x "$b" ] || { echo "$b missing: run 'bash baselines/build.sh' first (on the login node)" >&2; exit 1; }
  if ldd "$b" 2>&1 | grep -q "not found"; then
    echo "$b was built on another machine: run 'bash baselines/build.sh' on this cluster's login node" >&2; exit 1
  fi
done

ANG=${1:-30}; shift || true
ONLY=("$@")
SIZE=${SIZE:-0}
DATA=../data/inputs
OUT=output/gdp2d
LOG=../logs/gpu_baseline.log
SUMMARY=$OUT/summary.csv
mkdir -p "$OUT" ../logs

echo "host=$(hostname) job=${SLURM_JOB_ID:-local} min_angle=$ANG size=$SIZE start=$(date -Is)"
nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader || true

# Convert binary datasets to .poly if missing (same as the CPU baseline).
shopt -s nullglob
for v in "$DATA"/input/*_vertex.txt; do
  d=$(basename "$v" _vertex.txt)
  [ -s "$DATA/poly/$d.poly" ] || { mkdir -p "$DATA/poly"; bin/bin2poly "$v" "$DATA/input/${d}_constraint.txt" "$DATA/poly/$d.poly"; }
done

FILES=("$DATA"/poly/*.poly "$DATA"/ply_file/*.poly)
[ ${#FILES[@]} -gt 0 ] || { echo "no .poly files found under $DATA" >&2; exit 1; }

[ -f "$SUMMARY" ] || echo "date,job,host,gpu,name,min_angle,size,status,read_ms,cdt_ms,refine_ms,in_vertices,out_vertices,triangles,segments,min_angle_out,below_theta" > "$SUMMARY"

FAIL=0
for f in "${FILES[@]}"; do
  name=$(basename "$f" .poly)
  if [ ${#ONLY[@]} -gt 0 ] && [[ ! " ${ONLY[*]} " =~ " $name " ]]; then continue; fi
  dir="$OUT/$name"; mkdir -p "$dir"; rm -f "$dir/$name".1.*

  echo "=== $name (q=$ANG size=$SIZE) ==="
  status=ok
  # shellcheck disable=SC2086
  timeout "${TLIM:-600}" bin/gdp2d "$f" -q "$ANG" -s "$SIZE" -o "$dir" ${EXTRA:-} > "$dir/run.log" 2>&1 || status=fail
  r=$(grep -m1 '^RESULT' "$dir/run.log" || true)
  kv() { sed -n "s/.* $1=\([^ ]*\).*/\1/p" <<< "$r"; }
  gpu=$(sed -n 's/.*gpu="\(.*\)"/\1/p' <<< "$r")
  [ -n "$r" ] || status=fail
  [ "$status" = ok ] || { FAIL=$((FAIL+1)); tail -5 "$dir/run.log" >&2; }

  echo "$name: $status refine=$(kv refine_ms)ms cdt=$(kv cdt_ms)ms in=$(kv in_vertices) out=$(kv out_vertices) tris=$(kv triangles) minang=$(kv min_angle)"
  echo "$(date -Is),${SLURM_JOB_ID:-local},$(hostname),$gpu,$name,$ANG,$SIZE,$status,$(kv read_ms),$(kv cdt_ms),$(kv refine_ms),$(kv in_vertices),$(kv out_vertices),$(kv triangles),$(kv segments),$(kv min_angle),$(kv below)" >> "$SUMMARY"
  echo "$name gdp2d q=$ANG size=$SIZE refine=$(kv refine_ms)ms cdt=$(kv cdt_ms)ms status=$status gpu=$gpu" >> "$LOG"
done

echo "done $(date -Is), failures=$FAIL, summary: $BASE/$SUMMARY"
exit $([ $FAIL -eq 0 ] && echo 0 || echo 1)
