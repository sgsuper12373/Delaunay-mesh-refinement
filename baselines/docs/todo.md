# Baseline TODO

## CPU baseline (Triangle)
- [x] Download Triangle source into `baselines/triangle/`
- [x] Binary dataset -> `.poly` converter (`bin2poly.c`)
- [x] Makefile (binaries in `bin/`) and `run_cpu_baseline.sh`
- [x] Verify on `A.poly` and the 1.2M dataset (`-C` consistency check, `-V` angle histogram)
- [x] Only the small `.poly` files and the 1.2M dataset are kept; the larger datasets (3.2M-9.4M) were removed
- [ ] Write Python visualizer `scripts/plot_mesh.py`
  - [ ] Read `.node` / `.ele` (Triangle output)
  - [ ] Zoomed-window mesh plot saved as PNG (no display needed, works on HPC)
  - [ ] Minimum-angle histogram
- [ ] Write Python checker: triangle count, min angle, Delaunay violations (same code for Triangle and our output)

## GPU baseline (A100, HPC)
- [x] Confirm CUDA module/version on the HPC (Bhavani: `cuda/11.3` + `/usr/bin/g++`, A30/L40 GPUs)
- [x] Set up gDP2d (GPU constrained Delaunay refinement) with a Linux build in `gDP2d/linux/`
- [x] `run_gpu_baseline.sh` writing timings to `logs/

## Comparison
- [ ] Compare our algorithm vs Triangle: time, triangle count, min angle
- [ ] Compare our algorithm vs GPU baselines
