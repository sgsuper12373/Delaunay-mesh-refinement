#!/usr/bin/env bash
#SBATCH --job-name=triangle-baseline
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=32G
#SBATCH --time=04:00:00
#SBATCH --output=triangle-baseline-%j.out
#SBATCH --error=triangle-baseline-%j.err
#
# CPU baseline: run Triangle (Ruppert refinement) on every .poly test file under
# data/inputs/ and store the results in baselines/output/triangle/<name>/.
#
# Build first (login node): bash baselines/build.sh
# Bhavani cluster (SLURM), submit from the repo root or from baselines/:
#   sbatch baselines/run_cpu_baseline.sh            # all test files, min angle 30
#   sbatch baselines/run_cpu_baseline.sh 20         # min angle 20
#   sbatch baselines/run_cpu_baseline.sh 20 1.2M a  # only the named files
#   (add e.g. --partition=<name> / --account=<name> on the sbatch line if needed)
# Locally:
#   bash baselines/run_cpu_baseline.sh [min_angle=30] [name ...]
#
# Env overrides: TLIM=600 (per-file timeout in seconds; angles above ~20.7 may not terminate), MODULES="gcc/12.2" (modules to load), CONVERT=1 (regenerate
# data/inputs/poly/*.poly from the binary files even if they exist).
set -euo pipefail

# Locate baselines/. Under SLURM, $0 is a spooled copy, so use the submit dir.
if [ -n "${SLURM_SUBMIT_DIR:-}" ]; then
  if [ -f "$SLURM_SUBMIT_DIR/baselines/Makefile" ]; then BASE="$SLURM_SUBMIT_DIR/baselines"
  else BASE="$SLURM_SUBMIT_DIR"; fi
else
  BASE="$(cd "$(dirname "$0")" && pwd)"
fi
cd "$BASE"
[ -f Makefile ] && [ -f triangle/triangle.c ] || { echo "cannot find baselines/ (got $BASE)" >&2; exit 1; }

if [ -n "${MODULES:-}" ] && command -v module >/dev/null 2>&1; then module load $MODULES; fi

ANG=${1:-30}; shift || true
ONLY=("$@")
DATA=../data/inputs
BIN_IN=$DATA/input          # binary *_vertex.txt / *_constraint.txt
POLY_IN=$DATA/poly          # .poly converted from the binary files
OUT=output/triangle
LOG=../logs/cpu_baseline.log
SUMMARY=$OUT/summary.csv
mkdir -p "$POLY_IN" "$OUT" ../logs

echo "host=$(hostname) job=${SLURM_JOB_ID:-local} min_angle=$ANG start=$(date -Is)"
# No compiling here (Bhavani compute nodes have no C headers): build first with
# `bash baselines/build.sh` on the login node / your machine.
for b in bin/triangle bin/bin2poly; do
  [ -x "$b" ] || { echo "$b missing: run 'bash baselines/build.sh' first (on the login node)" >&2; exit 1; }
  if ldd "$b" 2>&1 | grep -q "not found"; then
    echo "$b was built on another machine: run 'bash baselines/build.sh' on this cluster's login node" >&2; exit 1
  fi
done

# 1) Convert binary datasets to .poly (skipped if already present).
shopt -s nullglob
for v in "$BIN_IN"/*_vertex.txt; do
  d=$(basename "$v" _vertex.txt)
  c="$BIN_IN/${d}_constraint.txt"
  [ -f "$c" ] || { echo "skip $d: missing $c" >&2; continue; }
  if [ "${CONVERT:-0}" = 1 ] || [ ! -s "$POLY_IN/$d.poly" ]; then
    echo -n "convert $d: "; bin/bin2poly "$v" "$c" "$POLY_IN/$d.poly"
  fi
done

# 2) Collect all test .poly files (converted datasets + small PSLGs in ply_file/).
FILES=("$POLY_IN"/*.poly "$DATA"/ply_file/*.poly)
[ ${#FILES[@]} -gt 0 ] || { echo "no .poly files found under $DATA" >&2; exit 1; }

# Phase times come from Triangle's own timers (-V, built without NO_TIMER), in ms:
# read = input, cdt = Delaunay + segment recovery + holes, refine = quality
# refinement (comparable to gdp2d refine_ms / dmr ms), write = output files.
HEADER="date,job,host,name,min_angle,status,wall_s,maxrss_kb,in_vertices,out_vertices,triangles,segments,read_ms,cdt_ms,refine_ms,write_ms"
if [ -f "$SUMMARY" ] && [ "$(head -1 "$SUMMARY")" != "$HEADER" ]; then
  mv "$SUMMARY" "$SUMMARY.old-$(date +%Y%m%d-%H%M%S)"   # older column layout: keep it aside
fi
[ -f "$SUMMARY" ] || echo "$HEADER" > "$SUMMARY"

TIME=/usr/bin/time; [ -x "$TIME" ] || TIME=""
FAIL=0
for f in "${FILES[@]}"; do
  name=$(basename "$f" .poly)
  if [ ${#ONLY[@]} -gt 0 ] && [[ ! " ${ONLY[*]} " =~ " $name " ]]; then continue; fi

  # Triangle writes <input>.1.* next to its input, so run on a symlink in the output dir.
  dir="$OUT/$name"; mkdir -p "$dir"
  rm -f "$dir/$name".1.*
  ln -sf "$(cd "$(dirname "$f")" && pwd)/$name.poly" "$dir/$name.poly"

  echo "=== $name (q=$ANG) ==="
  t0=$(date +%s.%N); rss=""; status=ok
  # -p PSLG, -q min angle, -V statistics (written to run.log)
  if [ -n "$TIME" ]; then
    $TIME -f "%M" -o "$dir/rss.txt" timeout "${TLIM:-600}" bin/triangle -pq"$ANG" -V "$dir/$name.poly" > "$dir/run.log" 2>&1 || status=fail
    rss=$(tail -1 "$dir/rss.txt" 2>/dev/null || true)
  else
    timeout "${TLIM:-600}" bin/triangle -pq"$ANG" -V "$dir/$name.poly" > "$dir/run.log" 2>&1 || status=fail
  fi
  t1=$(date +%s.%N)
  wall=$(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.2f", b-a}')

  get() { grep -m1 "$1" "$dir/run.log" | awk -F: '{gsub(/ /,"",$2); print $2}'; }
  inv=$(get "Input vertices"); outv=$(get "Mesh vertices"); tri=$(get "Mesh triangles"); seg=$(get "Mesh subsegments")
  # ms <phase>: Triangle's "<phase> milliseconds: N" line, empty if absent (e.g. no -V timers).
  ms() { awk -v p="$1 milliseconds:" 'index($0, p) == 1 {print $NF; exit}' "$dir/run.log"; }
  ref=$(ms Quality); wr=$(ms Output); tot=$(ms "Total running"); cdt=""; rd=""
  if [ -n "$tot" ]; then
    cdt=$(( $(ms Delaunay)+0 + $(ms Segment)+0 + $(ms Hole)+0 ))
    rd=$(( tot - cdt - ${ref:-0} - ${wr:-0} ))
  fi
  [ "$status" = ok ] || { FAIL=$((FAIL+1)); tail -5 "$dir/run.log" >&2; }

  echo "$name: $status wall=${wall}s refine=${ref:-?}ms cdt=${cdt}ms maxrss=${rss:-?}KB in=$inv out=$outv tris=$tri"
  echo "$(date -Is),${SLURM_JOB_ID:-local},$(hostname),$name,$ANG,$status,$wall,$rss,$inv,$outv,$tri,$seg,$rd,$cdt,$ref,$wr" >> "$SUMMARY"
  echo "$name triangle q=$ANG wall=${wall}s maxrss=${rss:-?}KB status=$status" >> "$LOG"
done

echo "done $(date -Is), failures=$FAIL, summary: $BASE/$SUMMARY"
exit $([ $FAIL -eq 0 ] && echo 0 || echo 1)
