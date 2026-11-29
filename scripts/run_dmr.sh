#!/usr/bin/env bash
#SBATCH --job-name=dmr
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --gres=gpu:1
#SBATCH --mem=8G
#SBATCH --time=04:00:00
#SBATCH --output=dmr-%j.out
#SBATCH --error=dmr-%j.err

set -euo pipefail

if [ -n "${SLURM_SUBMIT_DIR:-}" ]; then
  ROOT="$SLURM_SUBMIT_DIR"; [ -d "$ROOT/src" ] || ROOT="$(dirname "$ROOT")"
else
  ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fi
cd "$ROOT"

if command -v module >/dev/null 2>&1; then module load "${CUDA_MODULE:-cuda/11.3}" 2>/dev/null || true; fi

DMR="$ROOT/src/dmr"
export TRIANGLE="${TRIANGLE:-$ROOT/baselines/bin/triangle}"
for b in "$DMR" "$TRIANGLE"; do
  [ -x "$b" ] || { echo "$b missing: build first (see header of this script)" >&2; exit 1; }
done
if ldd "$DMR" 2>&1 | grep -q "not found"; then
  echo "src/dmr was built elsewhere: rebuild it on this cluster's login node" >&2; exit 1
fi

# Same test set as the baselines: converted datasets (1.2M, made by run_*_baseline.sh)
# plus the small PSLGs.
shopt -s nullglob
FILES=(data/inputs/poly/*.poly data/inputs/ply_file/*.poly)
[ ${#FILES[@]} -gt 0 ] || { echo "no .poly files under data/inputs/{poly,ply_file}" >&2; exit 1; }
OUT="${OUT:-data/output}"
SUMMARY="$OUT/summary.csv"
mkdir -p "$OUT" # Create output directory if not already there. 
echo "host=$(hostname) job=${SLURM_JOB_ID:-local} start=$(date -Is)"
command -v nvidia-smi >/dev/null && nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader || true

ONLY=("$@")
ANGLE="${ANGLE:-30}"   # same 30 degree target as the baselines (run_*_baseline.sh)
PARAMS=""
[ -n "${ANGLE:-}" ]      && PARAMS="$PARAMS --angle $ANGLE"
[ -n "${MAX_ROUNDS:-}" ] && PARAMS="$PARAMS --max-rounds $MAX_ROUNDS"
[ -n "${MAX_BATCH:-}" ]  && PARAMS="$PARAMS --max-batch $MAX_BATCH"
[ -n "${MAX_WALK:-}" ]   && PARAMS="$PARAMS --max-walk $MAX_WALK"
[ -n "${CAPACITY:-}" ]   && PARAMS="$PARAMS --capacity $CAPACITY"
echo "dmr params:${PARAMS:- (defaults)} ${EXTRA:-}"
[ -f "$SUMMARY" ] || echo "date,job,name,params,status,points_in,tris_in,points_out,tris_out,rounds,ms,min_angle_out,bad_left,delaunay_viol_after" > "$SUMMARY"

FAIL=0
for f in "${FILES[@]}"; do
  name=$(basename "$f" .poly)
  if [ ${#ONLY[@]} -gt 0 ] && [[ ! " ${ONLY[*]} " =~ " $name " ]]; then continue; fi
  dir="$OUT/$name"; rm -rf "$dir"; mkdir -p "$dir"

  echo "=== $name ==="
  status=ok
  # dmr writes before.obj / after.obj into the current directory
  (cd "$dir" && "$DMR" "$ROOT/$f" $PARAMS ${EXTRA:-}) > "$dir/run.log" 2>&1 || status=fail
  log="$dir/run.log"
  st=$(grep -m1 '^start:' "$log" || true)
  dn=$(grep -m1 '^done:'  "$log" || true)
  sm=$(grep -m1 'smallest angle' <<< "$(grep -A1 '^done:' "$log" || true)" || true)
  af=$(grep -m1 '^after:' "$log" || true)
  pin=$(sed -n 's/^start: \([0-9]*\) points.*/\1/p' <<< "$st")
  tin=$(sed -n 's/^start: [0-9]* points, \([0-9]*\) triangles.*/\1/p' <<< "$st")
  pout=$(sed -n 's/^done:  \([0-9]*\) points.*/\1/p' <<< "$dn")
  tout=$(sed -n 's/^done:  [0-9]* points ([^)]*), \([0-9]*\) triangles.*/\1/p' <<< "$dn")
  rounds=$(sed -n 's/.*triangles, \([0-9]*\) rounds.*/\1/p' <<< "$dn")
  ms=$(sed -n 's/.*rounds, \([0-9.]*\) ms.*/\1/p' <<< "$dn")
  ang=$(sed -n 's/.*smallest angle \([0-9.]*\) deg, [0-9]* triangles still.*/\1/p' <<< "$sm")
  bad=$(sed -n 's/.*deg, \([0-9]*\) triangles still.*/\1/p' <<< "$sm")
  viol=$(sed -n 's/^after:.* \([0-9]*\) Delaunay violations.*/\1/p' <<< "$af")
  [ -n "$st" ] || status=fail
  if [ "$status" = fail ]; then FAIL=$((FAIL+1)); tail -5 "$log" >&2; fi

  echo "$name:$PARAMS $status points $pin->$pout tris $tin->$tout rounds=$rounds ${ms}ms minang=$ang bad_left=$bad delaunay_viol=$viol"
  echo "$(date -Is),${SLURM_JOB_ID:-local},$name,\"${PARAMS# }\",$status,$pin,$tin,$pout,$tout,$rounds,$ms,$ang,$bad,$viol" >> "$SUMMARY"
done

echo "done $(date -Is), failures=$FAIL, summary: $SUMMARY"
exit $([ $FAIL -eq 0 ] && echo 0 || echo 1)
