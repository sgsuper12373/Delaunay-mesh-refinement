// Linux command-line driver for gDP2d (GPU 2D constrained Delaunay refinement,
// Chen, Tan & Ong). Replaces the Windows/Visual Studio main.cpp.
//
// usage: gdp2d <input> [-q theta=20] [-s max_edge=0] [-o outdir] [--chew] [--old]
//                      [--no-filter] [--no-unify]
//   <input>  a Triangle .poly file, or a binary dataset given as
//            <dir>/<name>_vertex.txt or <dir>/<name> (with <name>_constraint.txt)
//   -q       minimum angle in degrees (>= 20.7 is not guaranteed to terminate)
//   -s       maximum edge length, 0 = no size bound
//   -o       write <outdir>/<name>.1.{node,ele,poly} in Triangle format
//   --chew   Chew's encroachment rule instead of Ruppert's
//   --old    2017 (I3D) algorithm instead of the 2020 one
//
// Pipeline (same as upstream refineInputByGPU_Real): read PSLG -> CDT with
// Triangle ("pzQnc") on the CPU -> GPU_Refine_Quality on the GPU.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <chrono>
#include <string>
#include <vector>
#include <algorithm>
#include <sys/stat.h>
#include <cuda_runtime.h>
#include "cudaRefine.h"

using clk = std::chrono::steady_clock;
static double ms_since(clk::time_point t) {
  return std::chrono::duration<double, std::milli>(clk::now() - t).count();
}
static bool ends_with(const std::string &s, const std::string &e) {
  return s.size() >= e.size() && s.compare(s.size() - e.size(), e.size(), e) == 0;
}
static std::string basename_noext(std::string p) {
  size_t k = p.find_last_of('/');
  if (k != std::string::npos) p = p.substr(k + 1);
  if (ends_with(p, ".poly")) p.resize(p.size() - 5);
  if (ends_with(p, "_vertex.txt")) p.resize(p.size() - 11);
  return p;
}

// ---- input: binary <name>_vertex.txt / <name>_constraint.txt --------------
static bool read_binary(const std::string &prefix, triangulateio *in) {
  std::string fv = prefix + "_vertex.txt", fc = prefix + "_constraint.txt";
  FILE *v = fopen(fv.c_str(), "rb"), *c = fopen(fc.c_str(), "rb");
  if (!v || !c) { fprintf(stderr, "cannot open %s / %s\n", fv.c_str(), fc.c_str()); return false; }
  int n = 0, m = 0;
  if (fread(&n, 4, 1, v) != 1 || fread(&m, 4, 1, c) != 1) { fprintf(stderr, "bad header\n"); return false; }
  std::vector<float> xy(2 * (size_t)n);
  in->numberofpoints = n;
  in->pointlist = new double[2 * (size_t)n];
  in->numberofsegments = m;
  in->segmentlist = new int[2 * (size_t)m];
  if (fread(xy.data(), 8, n, v) != (size_t)n || fread(in->segmentlist, 8, m, c) != (size_t)m) {
    fprintf(stderr, "truncated input\n"); return false;
  }
  for (size_t i = 0; i < 2 * (size_t)n; i++) in->pointlist[i] = xy[i];
  fclose(v); fclose(c);
  return true;
}

// ---- input: Triangle .poly -------------------------------------------------
// Reads the next non-empty, non-comment line, split into numbers.
static bool next_line(FILE *f, std::vector<double> &tok) {
  static char buf[4096];
  while (fgets(buf, sizeof buf, f)) {
    char *h = strchr(buf, '#'); if (h) *h = 0;
    tok.clear();
    char *p = buf, *e;
    for (;;) {
      double d = strtod(p, &e);
      if (e == p) break;
      tok.push_back(d); p = e;
    }
    if (!tok.empty()) return true;
  }
  return false;
}

static bool read_poly(const std::string &path, triangulateio *in) {
  FILE *f = fopen(path.c_str(), "r");
  if (!f) { perror(path.c_str()); return false; }
  std::vector<double> t;
  if (!next_line(f, t) || t.size() < 2) { fprintf(stderr, "bad .poly header\n"); return false; }
  int n = (int)t[0], nattr = t.size() > 2 ? (int)t[2] : 0;
  if (n == 0) { fprintf(stderr, "%s: vertices in a separate .node file are not supported\n", path.c_str()); return false; }
  in->numberofpoints = n;
  in->pointlist = new double[2 * (size_t)n];
  int first = 0;
  for (int i = 0; i < n; i++) {
    if (!next_line(f, t) || t.size() < 3) { fprintf(stderr, "bad vertex line %d\n", i); return false; }
    if (i == 0) first = (int)t[0];          // Triangle accepts 0- or 1-based ids
    in->pointlist[2 * i] = t[1];
    in->pointlist[2 * i + 1] = t[2];
  }
  (void)nattr;
  if (!next_line(f, t)) { fprintf(stderr, "missing segment header\n"); return false; }
  int m = (int)t[0];
  in->numberofsegments = m;
  in->segmentlist = new int[2 * (size_t)std::max(m, 1)];
  for (int i = 0; i < m; i++) {
    if (!next_line(f, t) || t.size() < 3) { fprintf(stderr, "bad segment line %d\n", i); return false; }
    in->segmentlist[2 * i] = (int)t[1] - first;
    in->segmentlist[2 * i + 1] = (int)t[2] - first;
  }
  if (next_line(f, t)) {                     // holes (optional)
    int h = (int)t[0];
    if (h > 0) {
      in->numberofholes = h;
      in->holelist = new double[2 * h];
      for (int i = 0; i < h; i++) {
        if (!next_line(f, t) || t.size() < 3) { fprintf(stderr, "bad hole line %d\n", i); return false; }
        in->holelist[2 * i] = t[1];
        in->holelist[2 * i + 1] = t[2];
      }
    }
  }
  fclose(f);
  return true;
}

// ---- output ----------------------------------------------------------------
static double min_angle_deg(const triangulateio *o, long *below, double theta) {
  double mn = 180.0; *below = 0;
  for (int t = 0; t < o->numberoftriangles; t++) {
    const int *v = o->trianglelist + 3 * t;
    double a2[3], P[3][2];
    for (int k = 0; k < 3; k++) { P[k][0] = o->pointlist[2 * v[k]]; P[k][1] = o->pointlist[2 * v[k] + 1]; }
    for (int k = 0; k < 3; k++) {           // squared length of edge opposite vertex k
      double dx = P[(k + 1) % 3][0] - P[(k + 2) % 3][0], dy = P[(k + 1) % 3][1] - P[(k + 2) % 3][1];
      a2[k] = dx * dx + dy * dy;
    }
    double tri_min = 180.0;
    for (int k = 0; k < 3; k++) {           // law of cosines
      double b2 = a2[(k + 1) % 3], c2 = a2[(k + 2) % 3];
      double cs = (b2 + c2 - a2[k]) / (2.0 * std::sqrt(b2 * c2));
      cs = std::min(1.0, std::max(-1.0, cs));
      tri_min = std::min(tri_min, std::acos(cs) * 180.0 / M_PI);
    }
    if (tri_min < theta) (*below)++;
    mn = std::min(mn, tri_min);
  }
  return mn;
}

static void write_triangle_files(const triangulateio *o, const std::string &dir, const std::string &name) {
  mkdir(dir.c_str(), 0755);
  std::string base = dir + "/" + name + ".1";
  FILE *f = fopen((base + ".node").c_str(), "w");
  fprintf(f, "%d 2 0 0\n", o->numberofpoints);
  for (int i = 0; i < o->numberofpoints; i++)
    fprintf(f, "%d %.17g %.17g\n", i, o->pointlist[2 * i], o->pointlist[2 * i + 1]);
  fclose(f);
  f = fopen((base + ".ele").c_str(), "w");
  fprintf(f, "%d 3 0\n", o->numberoftriangles);
  for (int i = 0; i < o->numberoftriangles; i++)
    fprintf(f, "%d %d %d %d\n", i, o->trianglelist[3 * i], o->trianglelist[3 * i + 1], o->trianglelist[3 * i + 2]);
  fclose(f);
  f = fopen((base + ".poly").c_str(), "w");
  fprintf(f, "0 2 0 0\n%d 0\n", o->numberofsegments);
  for (int i = 0; i < o->numberofsegments; i++)
    fprintf(f, "%d %d %d\n", i, o->segmentlist[2 * i], o->segmentlist[2 * i + 1]);
  fprintf(f, "0\n");
  fclose(f);
}

int main(int argc, char **argv) {
  std::string input, outdir;
  double theta = 20, size = 0;
  int enc = 1, run = 1, filter = 1, unify = 1;
  for (int i = 1; i < argc; i++) {
    std::string a = argv[i];
    if (a == "-q" && i + 1 < argc) theta = atof(argv[++i]);
    else if (a == "-s" && i + 1 < argc) size = atof(argv[++i]);
    else if (a == "-o" && i + 1 < argc) outdir = argv[++i];
    else if (a == "--chew") enc = 0;
    else if (a == "--old") run = 0;
    else if (a == "--no-filter") filter = 0;
    else if (a == "--no-unify") unify = 0;
    else if (a[0] != '-' && input.empty()) input = a;
    else { fprintf(stderr, "unknown argument %s\n", a.c_str()); return 2; }
  }
  if (input.empty()) {
    fprintf(stderr, "usage: %s <file.poly | dir/name[_vertex.txt]> [-q theta=20] [-s max_edge=0] [-o outdir]"
                    " [--chew] [--old] [--no-filter] [--no-unify]\n", argv[0]);
    return 2;
  }
  std::string name = basename_noext(input);

  int dev = 0; cudaDeviceProp prop;
  if (cudaGetDevice(&dev) != cudaSuccess || cudaGetDeviceProperties(&prop, dev) != cudaSuccess) {
    fprintf(stderr, "no CUDA device available\n"); return 1;
  }
  printf("GPU: %s (sm_%d%d, %.1f GB)\n", prop.name, prop.major, prop.minor, prop.totalGlobalMem / 1e9);
  cudaFree(0);  // create the context now so it is not counted in refine time

  triangulateio pslg; memset(&pslg, 0, sizeof pslg);
  auto t0 = clk::now();
  bool ok = ends_with(input, ".poly") ? read_poly(input, &pslg)
                                      : read_binary(ends_with(input, "_vertex.txt") ? input.substr(0, input.size() - 11) : input, &pslg);
  if (!ok) return 1;
  double t_read = ms_since(t0);
  printf("Input %s: %d vertices, %d segments, %d holes\n", name.c_str(), pslg.numberofpoints, pslg.numberofsegments, pslg.numberofholes);

  // Constrained Delaunay triangulation on the CPU (as in upstream gDP2d).
  triangulateio cdt; memset(&cdt, 0, sizeof cdt);
  t0 = clk::now();
  char sw[] = "pzQnc";
  triangulate(sw, &pslg, &cdt, NULL);
  double t_cdt = ms_since(t0);
  printf("CDT: %d points, %d triangles, %d segments (%.1f ms)\n", cdt.numberofpoints, cdt.numberoftriangles, cdt.numberofsegments, t_cdt);

  triangulateio out; memset(&out, 0, sizeof out);
  t0 = clk::now();
  GPU_Refine_Quality(&cdt, &out, theta, size, Offcenter, Connected, enc, run, filter, unify, -1, NULL, NULL);
  cudaDeviceSynchronize();
  double t_refine = ms_since(t0);
  cudaError_t err = cudaGetLastError();
  if (err != cudaSuccess) { fprintf(stderr, "CUDA error: %s\n", cudaGetErrorString(err)); return 1; }

  long below = 0;
  double mn = min_angle_deg(&out, &below, theta);
  printf("Output: %d points, %d triangles, %d segments\n", out.numberofpoints, out.numberoftriangles, out.numberofsegments);
  printf("Min angle %.3f deg, %ld triangles below %.1f deg\n", mn, below, theta);
  printf("Time: read %.1f ms, CDT (CPU) %.1f ms, refine (GPU) %.1f ms\n", t_read, t_cdt, t_refine);
  // One machine-readable line for run scripts.
  printf("RESULT name=%s theta=%g size=%g in_vertices=%d out_vertices=%d triangles=%d segments=%d "
         "min_angle=%.4f below=%ld read_ms=%.1f cdt_ms=%.1f refine_ms=%.1f gpu=\"%s\"\n",
         name.c_str(), theta, size, pslg.numberofpoints, out.numberofpoints, out.numberoftriangles,
         out.numberofsegments, mn, below, t_read, t_cdt, t_refine, prop.name);

  if (!outdir.empty()) {
    write_triangle_files(&out, outdir, name);
    printf("Wrote %s/%s.1.{node,ele,poly}\n", outdir.c_str(), name.c_str());
  }
  return 0;
}
