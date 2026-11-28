// Minimal replacement for helper_timer.h from the CUDA Samples (not shipped
// with the CUDA toolkit). Implements only what gDP2d uses.
#pragma once
#include <chrono>

class StopWatchInterface {
public:
  using clk = std::chrono::steady_clock;
  clk::time_point start;
  double total_ms = 0.0;
  bool running = false;
};

inline bool sdkCreateTimer(StopWatchInterface **t) { *t = new StopWatchInterface(); return true; }
inline bool sdkDeleteTimer(StopWatchInterface **t) { delete *t; *t = nullptr; return true; }
inline bool sdkStartTimer(StopWatchInterface **t) {
  (*t)->start = StopWatchInterface::clk::now(); (*t)->running = true; return true;
}
inline bool sdkStopTimer(StopWatchInterface **t) {
  if ((*t)->running)
    (*t)->total_ms += std::chrono::duration<double, std::milli>(StopWatchInterface::clk::now() - (*t)->start).count();
  (*t)->running = false; return true;
}
inline bool sdkResetTimer(StopWatchInterface **t) {
  (*t)->total_ms = 0.0;
  if ((*t)->running) (*t)->start = StopWatchInterface::clk::now();
  return true;
}
inline float sdkGetTimerValue(StopWatchInterface **t) {
  double ms = (*t)->total_ms;
  if ((*t)->running)
    ms += std::chrono::duration<double, std::milli>(StopWatchInterface::clk::now() - (*t)->start).count();
  return (float)ms;
}
