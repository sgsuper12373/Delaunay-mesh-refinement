// Runs Shewchuk's Triangle on a .poly file to get a Delaunay triangulation.
#pragma once
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <unistd.h>
#include "mesh.cuh"

// Copy so Triangle's output lands in our temp dir, not next to the input.
inline bool copy_file(const std::string &from, const std::string &to) {
  std::ifstream in(from, std::ios::binary);
  std::ofstream out(to, std::ios::binary);
  if (!in || !out) return false;
  out << in.rdbuf();
  return (bool)out;
}

inline std::string basename_noext(const std::string &path) {
  size_t s = path.find_last_of('/');
  std::string b = s == std::string::npos ? path : path.substr(s + 1);
  size_t d = b.rfind('.');
  return d == std::string::npos ? b : b.substr(0, d);
}

// -pDQ : PSLG, conforming Delaunay, quiet; triangles outside segments/holes
// are removed so the domain boundary is exactly the nbr == -1 edges.
// hull=true adds -c (mesh the convex hull) for open outlines.
// If the first attempt yields no triangles, retry with the hull.
inline bool mesh_from_poly(const std::string &poly, const std::string &triangle,
                           HostMesh &mesh, bool hull, bool *used_hull) {
  char tmpl[] = "/tmp/dmr_XXXXXX";
  if (!mkdtemp(tmpl)) { perror("mkdtemp"); return false; }
  std::string dir = tmpl, name = basename_noext(poly);
  std::string local = dir + "/" + name + ".poly";
  if (!copy_file(poly, local)) { fprintf(stderr, "cannot read %s\n", poly.c_str()); return false; }

  bool ok = false;
  for (int attempt = hull ? 1 : 0; attempt < 2 && !ok; ++attempt) {
    std::string cmd = "'" + triangle + "' -pDQ" + (attempt ? "c" : "") + " '" + local + "'";
    if (system(cmd.c_str()) != 0) { fprintf(stderr, "triangle failed: %s\n", cmd.c_str()); break; }
    ok = mesh.load_triangle(dir + "/" + name + ".1") && !mesh.tris.empty();
    if (ok) *used_hull = attempt == 1;
    else if (attempt == 0) fprintf(stderr, "no domain enclosed by segments in %s; retrying with convex hull\n", poly.c_str());
  }
  std::string rm = "rm -rf '" + dir + "'";
  if (system(rm.c_str()) != 0) {}
  return ok;
}
