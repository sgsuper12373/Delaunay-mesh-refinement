# Linux build of gDP2d (upstream sources are untouched, see ../GPU_Constrained_Refine_2D).
#   make                 # build ../../bin/gdp2d for the GPU in this machine
#   make ARCH=sm_80      # or for a given architecture (A30/A100 = sm_80, L40 = sm_89)
#   make HOSTCXX=/usr/bin/g++   # host compiler for nvcc and triangle.cpp
NVCC    ?= nvcc
HOSTCXX ?= g++   # must be a host compiler your nvcc supports (CUDA 11.3: gcc <= 10)
SRC  := ../GPU_Constrained_Refine_2D
OUT  ?= ../../bin/gdp2d
OBJ  := obj

# GPU architecture: ask nvidia-smi when a GPU is visible, else a portable fat binary.
CC_NATIVE := $(shell nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | grep -E '^[0-9]+\.[0-9]+$$' | head -1 | tr -d .)
ifdef ARCH
  GENCODE := -arch=$(ARCH)
else ifneq ($(CC_NATIVE),)
  GENCODE := -arch=sm_$(CC_NATIVE)
else
  GENCODE := -gencode arch=compute_80,code=sm_80 -gencode arch=compute_80,code=compute_80
endif

# -rdc: kernels are defined in cudaMesh.cu and launched from the other .cu files.
# -include thrust/pair.h: needed by newer Thrust versions (upstream relied on CUDA 9).
NVFLAGS := -ccbin $(HOSTCXX) -O3 -std=c++17 $(GENCODE) -rdc=true -w -I. -I$(SRC) -include thrust/pair.h
CU      := cudaThrust cudaMesh cudaFlipFlop cudaSplitEncsegs cudaSplitTriangles cudaSplitElements cudaRefine
OBJS    := $(CU:%=$(OBJ)/%.o) $(OBJ)/triangle.o $(OBJ)/main.o

$(OUT): $(OBJS)
	@mkdir -p $(dir $@)
	$(NVCC) -ccbin $(HOSTCXX) $(GENCODE) -rdc=true -o $@ $^
	@echo "built $@ ($(GENCODE))"

$(OBJ)/%.o: $(SRC)/%.cu | $(OBJ)
	$(NVCC) $(NVFLAGS) -c $< -o $@

$(OBJ)/main.o: main.cpp helper_timer.h | $(OBJ)
	$(NVCC) $(NVFLAGS) -x cu -c $< -o $@

# Triangle (library mode); __int64 is an MSVC type.
$(OBJ)/triangle.o: $(SRC)/triangle.cpp | $(OBJ)
	$(HOSTCXX) -O3 -w -DTRILIBRARY '-D__int64=long long' -c $< -o $@

$(OBJ):
	mkdir -p $(OBJ)

clean:
	rm -rf $(OBJ) $(OUT)

.PHONY: clean
