ARCH ?= sm_80
CXXDEFS ?=   # e.g. -DMAX_CAVITY=64
CCBIN ?=     # host compiler for nvcc, when the system g++ is newer than nvcc accepts
TRIANGLE ?= ../baselines/bin/triangle
HEADERS = triangle_io.hpp main.cu refine.cuh kernels.cuh mesh.cuh geometry.cuh

dmr: $(HEADERS)
	nvcc -O3 -std=c++17 $(CXXDEFS) -arch=$(ARCH) $(if $(CCBIN),-ccbin $(CCBIN)) -o dmr main.cu

check: check_mesh.cpp triangle_io.hpp mesh.cuh geometry.cuh
	g++ -O2 -std=c++17 -o check_mesh check_mesh.cpp
	TRIANGLE=$(TRIANGLE) ./check_mesh ../data/inputs/ply_file/*.poly

clean:
	rm -f dmr check_mesh

.PHONY: clean check
