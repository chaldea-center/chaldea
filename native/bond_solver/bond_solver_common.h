#ifndef BOND_SOLVER_COMMON_H_
#define BOND_SOLVER_COMMON_H_

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <limits>
#include <mutex>
#include <string>
#include <vector>

#include "bond_solver_c_api.h"

namespace bond_solver {

constexpr int32_t kImpossibleScore = -1000000000;
constexpr int32_t kMaxPositions = 6;
constexpr int32_t kMaxSlots = 12;

inline int32_t exact_slot_score(int32_t first, int32_t rate, int32_t rate_cap, int32_t value) {
  const int32_t capped = rate < rate_cap ? rate : rate_cap;
  return static_cast<int32_t>(
             std::floor(static_cast<double>(first) * (1.0 + static_cast<double>(capped) / 1000.0))) +
         value;
}

inline int32_t upper_slot_score(int32_t first, int32_t rate, int32_t rate_cap, int32_t value) {
  const int32_t capped = rate < rate_cap ? rate : rate_cap;
  const int64_t numerator = static_cast<int64_t>(first) * (1000 + capped);
  const int64_t ceil_val = numerator >= 0 ? (numerator + 999) / 1000 : numerator / 1000;
  return static_cast<int32_t>(ceil_val) + value;
}

inline int32_t popcount32(uint32_t x) {
  int32_t c = 0;
  while (x != 0) {
    x &= (x - 1);
    ++c;
  }
  return c;
}

inline int32_t atomic_update_max(std::atomic<int32_t>& target, int32_t value) {
  int32_t cur = target.load(std::memory_order_relaxed);
  while (value > cur && !target.compare_exchange_weak(cur, value, std::memory_order_release, std::memory_order_relaxed)) {
  }
  return cur;
}

class BufferReader {
 public:
  BufferReader(const int32_t* data, int32_t len) : data_(data), len_(len), pos_(0) {}

  bool ok() const { return !error_; }
  int32_t remaining() const { return len_ - pos_; }

  int32_t read_i32() {
    if (pos_ >= len_) {
      error_ = true;
      return 0;
    }
    return data_[pos_++];
  }

  void read_vec(std::vector<int32_t>& out, int32_t count) {
    if (count < 0 || pos_ + count > len_) {
      error_ = true;
      out.clear();
      return;
    }
    out.assign(data_ + pos_, data_ + pos_ + count);
    pos_ += count;
  }

 private:
  const int32_t* data_;
  int32_t len_;
  int32_t pos_;
  bool error_ = false;
};

// Compact bitset for restricted CE / servant identities (stack-friendly up to 256 bits).
struct IdentityBitset {
  static constexpr int32_t kInlineWords = 4;  // 256 bits inline
  uint64_t inline_words[kInlineWords] = {0, 0, 0, 0};
  std::vector<uint64_t> extra_words;
  int32_t num_words = 0;

  void init(int32_t num_bits) {
    num_words = (num_bits + 63) / 64;
    if (num_words <= kInlineWords) {
      for (int32_t i = 0; i < kInlineWords; ++i) inline_words[i] = 0;
      extra_words.clear();
    } else {
      extra_words.assign(static_cast<size_t>(num_words), 0);
    }
  }

  void copy_from(const IdentityBitset& other) {
    num_words = other.num_words;
    if (num_words <= kInlineWords) {
      for (int32_t i = 0; i < kInlineWords; ++i) inline_words[i] = other.inline_words[i];
    } else {
      extra_words = other.extra_words;
    }
  }

  uint64_t* ptr() { return num_words <= kInlineWords ? inline_words : extra_words.data(); }
  const uint64_t* ptr() const { return num_words <= kInlineWords ? inline_words : extra_words.data(); }

  bool test(int32_t bit) const {
    return (ptr()[bit >> 6] & (uint64_t{1} << (bit & 63))) != 0;
  }

  void set(int32_t bit) {
    ptr()[bit >> 6] |= (uint64_t{1} << (bit & 63));
  }

  void clear_bit(int32_t bit) {
    ptr()[bit >> 6] &= ~(uint64_t{1} << (bit & 63));
  }

  void clear_all() {
    uint64_t* p = ptr();
    for (int32_t i = 0; i < num_words; ++i) p[i] = 0;
  }
};

struct SolverProgressState {
  std::atomic<bool> cancelled{false};
  std::atomic<int32_t> state{BOND_STATE_RUNNING};
  std::atomic<int32_t> proven_optimal{0};
  std::atomic<int32_t> all_ties_collected{0};
  std::atomic<int64_t> visited_nodes{0};
  std::atomic<int32_t> first_feasible_ms{-1};
  std::atomic<int32_t> best_bond{-1};
  std::atomic<int32_t> revision{0};
  std::chrono::steady_clock::time_point start_time;

  std::mutex result_mutex;
  std::vector<int32_t> serialized_teams;
  int32_t candidate_count = 0;
  int32_t tie_count = 0;
  int32_t team_stride = BOND_CE_FIRST_TEAM_STRIDE;
  std::string error_message;

  int32_t elapsed_ms() const {
    auto now = std::chrono::steady_clock::now();
    return static_cast<int32_t>(
        std::chrono::duration_cast<std::chrono::milliseconds>(now - start_time).count());
  }
};

// Engine entry points implemented in ce_first_engine.cpp and general_engine.cpp.
void run_ce_first_engine(
    BufferReader& reader,
    int32_t num_threads,
    int32_t max_evaluations,
    int32_t max_ties,
    int32_t max_candidates,
    SolverProgressState& progress);

void run_general_engine(
    BufferReader& reader,
    int32_t num_threads,
    int32_t max_nodes,
    int32_t max_ties,
    int32_t max_candidates,
    SolverProgressState& progress);

}  // namespace bond_solver

#endif  // BOND_SOLVER_COMMON_H_
