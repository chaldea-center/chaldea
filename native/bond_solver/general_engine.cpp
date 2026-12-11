#include "bond_solver_common.h"

#include <array>
#include <thread>
#include <unordered_map>

namespace bond_solver {
namespace {

struct GeneralItem {
  int32_t orig_index = 0;
  int32_t cost = 0;
  int32_t receiver_profile = -1;
  int32_t self_rate = 0;
  int32_t self_value = 0;
  int32_t svt_class_idx = -1;
  int32_t symmetry_order = 0;
  int32_t wear_count = 0;
  std::vector<int32_t> team_rates;
  std::vector<int32_t> team_values;
  std::vector<int32_t> svt_ids;
  std::vector<int32_t> svt_dense_ids;
  std::vector<int32_t> ce_class_indices;
  // Each dimension has (actual_ids, dense_identities)
  std::vector<std::vector<int32_t>> ce_ids;
  std::vector<std::vector<int32_t>> ce_dense_identities;
};

struct GeneralPosition {
  int32_t frontline_rate = 0;
  int32_t symmetry_group = -1;
  std::vector<GeneralItem> items;
};

struct GeneralProblem {
  int32_t problem_index = 0;
  int32_t base_bond = 0;
  int32_t rate_cap = 0;
  int32_t max_cost = 0;
  int32_t profile_count = 0;
  int32_t position_count = 0;
  std::vector<int32_t> svt_class_caps;
  std::vector<int32_t> ce_class_caps;
  std::vector<GeneralPosition> positions;
  int32_t num_svt_dense = 0;
  int32_t num_ce_dense = 0;
};

struct GeneralWitness {
  int32_t problem_index = 0;
  int32_t total_bond = 0;
  int32_t total_cost = 0;
  int32_t slot_count = 0;
  std::array<int32_t, BOND_GENERAL_TEAM_STRIDE> packed{};
};

bool witness_better(const GeneralWitness& a, const GeneralWitness& b) {
  if (a.total_bond != b.total_bond) return a.total_bond > b.total_bond;
  if (a.total_cost != b.total_cost) return a.total_cost > b.total_cost;
  return std::memcmp(a.packed.data() + 4, b.packed.data() + 4, sizeof(int32_t) * (BOND_GENERAL_TEAM_STRIDE - 4)) < 0;
}

bool witness_same_sig(const GeneralWitness& a, const GeneralWitness& b) {
  if (a.problem_index != b.problem_index || a.slot_count != b.slot_count) return false;
  for (int32_t p = 0; p < a.slot_count; ++p) {
    const int32_t base = 4 + p * 6;
    if (a.packed[base + 0] != b.packed[base + 0] || a.packed[base + 1] != b.packed[base + 1] ||
        a.packed[base + 2] != b.packed[base + 2] || a.packed[base + 3] != b.packed[base + 3]) {
      return false;
    }
  }
  return true;
}

struct IdentityDim {
  int32_t pos = 0;
  int32_t dim_idx = 0;
  const std::vector<int32_t>* actual_ids = nullptr;
  const std::vector<int32_t>* dense_ids = nullptr;
};

struct GeneralScratch {
  IdentityBitset used;
  std::vector<int32_t> owner;
  std::vector<int32_t> seen_stamp;
  int32_t stamp = 1;

  void init(int32_t max_dense) {
    used.init(max_dense);
    owner.assign(max_dense, -1);
    seen_stamp.assign(max_dense, 0);
  }
};

// Exact Kuhn augmenting path matching for servant or CE dimensions.
bool match_dimensions(
    const std::vector<IdentityDim>& dims,
    std::vector<int32_t>& out_actual_ids,
    GeneralScratch& scratch) {
  const int32_t D = static_cast<int32_t>(dims.size());
  out_actual_ids.assign(D, -1);
  if (D == 0) return true;

  std::vector<int32_t> order(D);
  for (int32_t i = 0; i < D; ++i) order[i] = i;
  std::stable_sort(order.begin(), order.end(),
                   [&](int32_t a, int32_t b) { return dims[a].actual_ids->size() < dims[b].actual_ids->size(); });

  scratch.used.clear_all();
  int32_t checks = 0;
  bool exhausted = false;

  auto dfs = [&](auto&& self, int32_t depth) -> bool {
    if (depth == D) return true;
    const auto& dim = dims[order[depth]];
    const auto& ids = *dim.actual_ids;
    const auto& d_ids = *dim.dense_ids;
    for (size_t k = 0; k < ids.size(); ++k) {
      if (++checks > 128) {
        exhausted = true;
        return false;
      }
      const int32_t bit = d_ids[k];
      if (scratch.used.test(bit)) continue;
      scratch.used.set(bit);
      out_actual_ids[order[depth]] = ids[k];
      if (self(self, depth + 1)) return true;
      scratch.used.clear_bit(bit);
      if (exhausted) return false;
    }
    return false;
  };

  if (dfs(dfs, 0)) return true;
  if (!exhausted) return false;

  // Kuhn fallback
  auto can_complete = [&](int32_t start_depth) -> bool {
    std::fill(scratch.owner.begin(), scratch.owner.end(), -1);
    auto augment = [&](auto&& self, int32_t d_idx, int32_t cur_stamp) -> bool {
      const auto& d_ids = *dims[d_idx].dense_ids;
      for (int32_t bit : d_ids) {
        if (scratch.used.test(bit) || scratch.seen_stamp[bit] == cur_stamp) continue;
        scratch.seen_stamp[bit] = cur_stamp;
        const int32_t prev = scratch.owner[bit];
        if (prev == -1 || self(self, prev, cur_stamp)) {
          scratch.owner[bit] = d_idx;
          return true;
        }
      }
      return false;
    };
    for (int32_t i = start_depth; i < D; ++i) {
      if (dims[order[i]].actual_ids->empty()) return false;
      if (!augment(augment, order[i], ++scratch.stamp)) return false;
    }
    return true;
  };

  if (!can_complete(0)) return false;
  for (int32_t depth = 0; depth < D; ++depth) {
    const int32_t d_idx = order[depth];
    const auto& ids = *dims[d_idx].actual_ids;
    const auto& d_ids = *dims[d_idx].dense_ids;
    bool found = false;
    for (size_t k = 0; k < ids.size(); ++k) {
      const int32_t bit = d_ids[k];
      if (scratch.used.test(bit)) continue;
      scratch.used.set(bit);
      if (can_complete(depth + 1)) {
        out_actual_ids[d_idx] = ids[k];
        found = true;
        break;
      }
      scratch.used.clear_bit(bit);
    }
    if (!found) return false;
  }
  return true;
}

class GeneralCollector {
 public:
  GeneralCollector(int32_t max_candidates, SolverProgressState& progress)
      : max_candidates_(std::max(1, max_candidates)), progress_(progress) {}

  void submit(const GeneralWitness& w, bool force_publish = false) {
    std::lock_guard<std::mutex> lock(progress_.result_mutex);
    if (static_cast<int32_t>(teams_.size()) >= max_candidates_ && !witness_better(w, teams_.back())) return;
    for (const auto& existing : teams_) {
      if (witness_same_sig(existing, w)) return;
    }
    auto it = std::lower_bound(teams_.begin(), teams_.end(), w, witness_better);
    teams_.insert(it, w);
    if (static_cast<int32_t>(teams_.size()) > max_candidates_) teams_.pop_back();

    const bool improved = !has_best_ || witness_better(w, best_);
    if (improved) {
      if (!has_best_) progress_.first_feasible_ms.store(progress_.elapsed_ms(), std::memory_order_relaxed);
      has_best_ = true;
      best_ = w;
      best_bond_.store(best_.total_bond, std::memory_order_release);
      progress_.best_bond.store(best_.total_bond, std::memory_order_release);
    }
    if (improved || force_publish || (progress_.elapsed_ms() - last_publish_ms_ >= 200)) {
      publish_locked();
    }
  }

  void publish_snapshot(bool proven) {
    std::lock_guard<std::mutex> lock(progress_.result_mutex);
    if (proven) progress_.proven_optimal.store(1, std::memory_order_release);
    publish_locked();
  }

  bool has_best() const { return has_best_; }
  int32_t best_bond() const { return best_bond_.load(std::memory_order_acquire); }

  int32_t worst_candidate_bond() {
    std::lock_guard<std::mutex> lock(progress_.result_mutex);
    if (static_cast<int32_t>(teams_.size()) < max_candidates_) return kImpossibleScore;
    return teams_.back().total_bond;
  }

 private:
  void publish_locked() {
    last_publish_ms_ = progress_.elapsed_ms();
    progress_.team_stride = BOND_GENERAL_TEAM_STRIDE;
    progress_.candidate_count = static_cast<int32_t>(teams_.size());
    int32_t ties = 0;
    if (!teams_.empty()) {
      const int32_t top = teams_[0].total_bond;
      for (const auto& t : teams_) {
        if (t.total_bond == top) ++ties;
        else break;
      }
    }
    progress_.tie_count = ties;
    progress_.serialized_teams.resize(teams_.size() * BOND_GENERAL_TEAM_STRIDE);
    for (size_t i = 0; i < teams_.size(); ++i) {
      std::memcpy(progress_.serialized_teams.data() + i * BOND_GENERAL_TEAM_STRIDE,
                  teams_[i].packed.data(), sizeof(int32_t) * BOND_GENERAL_TEAM_STRIDE);
    }
    progress_.revision.fetch_add(1, std::memory_order_release);
  }

  int32_t max_candidates_;
  SolverProgressState& progress_;
  std::vector<GeneralWitness> teams_;
  GeneralWitness best_;
  bool has_best_ = false;
  std::atomic<int32_t> best_bond_{kImpossibleScore};
  int32_t last_publish_ms_ = -1000;
};

bool parse_general_problems(BufferReader& reader, std::vector<GeneralProblem>& problems) {
  const int32_t prob_count = reader.read_i32();
  if (!reader.ok() || prob_count < 0) return false;
  problems.resize(prob_count);

  for (int32_t pi = 0; pi < prob_count; ++pi) {
    auto& prob = problems[pi];
    prob.problem_index = pi;
    prob.base_bond = reader.read_i32();
    prob.rate_cap = reader.read_i32();
    prob.max_cost = reader.read_i32();
    prob.profile_count = reader.read_i32();
    prob.position_count = reader.read_i32();
    const int32_t svt_cls_cnt = reader.read_i32();
    const int32_t ce_cls_cnt = reader.read_i32();
    prob.num_svt_dense = reader.read_i32();
    prob.num_ce_dense = reader.read_i32();
    if (!reader.ok() || prob.position_count < 0 || prob.position_count > kMaxPositions) return false;

    reader.read_vec(prob.svt_class_caps, svt_cls_cnt);
    reader.read_vec(prob.ce_class_caps, ce_cls_cnt);

    prob.positions.resize(prob.position_count);
    for (int32_t p = 0; p < prob.position_count; ++p) {
      auto& pos = prob.positions[p];
      pos.frontline_rate = reader.read_i32();
      pos.symmetry_group = reader.read_i32();
      const int32_t item_cnt = reader.read_i32();
      if (!reader.ok() || item_cnt < 0) return false;
      pos.items.resize(item_cnt);
      for (int32_t i = 0; i < item_cnt; ++i) {
        auto& it = pos.items[i];
        it.orig_index = reader.read_i32();
        it.cost = reader.read_i32();
        it.receiver_profile = reader.read_i32();
        it.self_rate = reader.read_i32();
        it.self_value = reader.read_i32();
        it.svt_class_idx = reader.read_i32();
        it.symmetry_order = reader.read_i32();
        it.wear_count = reader.read_i32();
        reader.read_vec(it.team_rates, prob.profile_count);
        reader.read_vec(it.team_values, prob.profile_count);
        const int32_t svt_id_cnt = reader.read_i32();
        reader.read_vec(it.svt_ids, svt_id_cnt);
        reader.read_vec(it.svt_dense_ids, svt_id_cnt);
        const int32_t ce_cls_len = reader.read_i32();
        reader.read_vec(it.ce_class_indices, ce_cls_len);
        const int32_t ce_dim_cnt = reader.read_i32();
        it.ce_ids.resize(ce_dim_cnt);
        it.ce_dense_identities.resize(ce_dim_cnt);
        for (int32_t d = 0; d < ce_dim_cnt; ++d) {
          const int32_t len = reader.read_i32();
          reader.read_vec(it.ce_ids[d], len);
          reader.read_vec(it.ce_dense_identities[d], len);
        }
      }
    }
  }
  return reader.ok();
}

void solve_single_general_problem(
    const GeneralProblem& prob,
    int32_t num_threads,
    bool has_budget,
    int32_t max_nodes,
    std::atomic<int64_t>& node_count,
    std::atomic<bool>& budget_hit,
    GeneralCollector& collector,
    SolverProgressState& progress) {
  const int32_t N = prob.position_count;
  const int32_t R = prob.profile_count;
  if (N == 0) return;

  std::array<int32_t, kMaxPositions> first_vals{};
  for (int32_t p = 0; p < N; ++p) {
    first_vals[p] = static_cast<int32_t>(
        std::floor(static_cast<double>(prob.base_bond) * (1.0 + static_cast<double>(prob.positions[p].frontline_rate) / 1000.0)));
  }

  std::vector<std::vector<int32_t>> max_src_r(N, std::vector<int32_t>(R, 0));
  std::vector<std::vector<int32_t>> max_src_v(N, std::vector<int32_t>(R, 0));
  for (int32_t p = 0; p < N; ++p) {
    for (const auto& item : prob.positions[p].items) {
      for (int32_t r = 0; r < R; ++r) {
        if (item.team_rates[r] > max_src_r[p][r]) max_src_r[p][r] = item.team_rates[r];
        if (item.team_values[r] > max_src_v[p][r]) max_src_v[p][r] = item.team_values[r];
      }
    }
  }

  // Suffix max source sums
  std::vector<std::vector<int32_t>> suffix_r(N + 1, std::vector<int32_t>(R, 0));
  std::vector<std::vector<int32_t>> suffix_v(N + 1, std::vector<int32_t>(R, 0));
  for (int32_t p = N - 1; p >= 0; --p) {
    for (int32_t r = 0; r < R; ++r) {
      suffix_r[p][r] = suffix_r[p + 1][r] + max_src_r[p][r];
      suffix_v[p][r] = suffix_v[p + 1][r] + max_src_v[p][r];
    }
  }

  // Optimistic item scores & ordering
  std::vector<std::vector<const GeneralItem*>> ordered(N);
  std::vector<std::vector<int32_t>> opt_scores(N);
  int32_t max_sel_cost = 0;
  for (int32_t p = 0; p < N; ++p) {
    const auto& items = prob.positions[p].items;
    ordered[p].reserve(items.size());
    opt_scores[p].resize(items.size());
    int32_t pos_max_c = 0;
    std::vector<int32_t> idxs(items.size());
    for (size_t i = 0; i < items.size(); ++i) {
      idxs[i] = static_cast<int32_t>(i);
      if (items[i].cost > pos_max_c) pos_max_c = items[i].cost;
      const int32_t r = items[i].receiver_profile;
      if (r < 0) {
        opt_scores[p][i] = 0;
      } else {
        int32_t rate = items[i].self_rate + items[i].team_rates[r];
        int32_t val = items[i].self_value + items[i].team_values[r];
        for (int32_t q = 0; q < N; ++q) {
          if (q == p) continue;
          rate += max_src_r[q][r];
          val += max_src_v[q][r];
        }
        opt_scores[p][i] = upper_slot_score(first_vals[p], rate, prob.rate_cap, val);
      }
    }
    max_sel_cost += pos_max_c;
    std::stable_sort(idxs.begin(), idxs.end(), [&](int32_t a, int32_t b) {
      if (opt_scores[p][a] != opt_scores[p][b]) return opt_scores[p][a] > opt_scores[p][b];
      return items[a].cost < items[b].cost;
    });
    for (int32_t idx : idxs) ordered[p].push_back(&items[idx]);
  }

  // MCKP Cost DP
  const int32_t dp_budget = std::min(prob.max_cost, max_sel_cost);
  std::vector<std::vector<int32_t>> dp(N + 1, std::vector<int32_t>(dp_budget + 1, kImpossibleScore));
  for (int32_t b = 0; b <= dp_budget; ++b) dp[N][b] = 0;
  for (int32_t p = N - 1; p >= 0; --p) {
    std::unordered_map<int32_t, int32_t> best_by_cost;
    const auto& items = prob.positions[p].items;
    for (size_t i = 0; i < items.size(); ++i) {
      if (items[i].cost > dp_budget) continue;
      auto it = best_by_cost.find(items[i].cost);
      if (it == best_by_cost.end() || opt_scores[p][i] > it->second) {
        best_by_cost[items[i].cost] = opt_scores[p][i];
      }
    }
    for (int32_t b = 0; b <= dp_budget; ++b) {
      int32_t best = kImpossibleScore;
      for (const auto& kv : best_by_cost) {
        if (kv.first > b) continue;
        const int32_t tail = dp[p + 1][b - kv.first];
        if (tail == kImpossibleScore) continue;
        best = std::max(best, kv.second + tail);
      }
      dp[p][b] = best;
    }
  }
  if (dp[0][dp_budget] == kImpossibleScore) return;

  const int32_t max_dense = std::max(prob.num_svt_dense, prob.num_ce_dense);

  auto try_node = [&]() -> bool {
    if (!has_budget) {
      progress.visited_nodes.fetch_add(1, std::memory_order_relaxed);
      return true;
    }
    int64_t cur = node_count.load(std::memory_order_relaxed);
    while (true) {
      if (cur >= max_nodes) {
        budget_hit.store(true, std::memory_order_release);
        return false;
      }
      if (node_count.compare_exchange_weak(cur, cur + 1, std::memory_order_relaxed)) {
        progress.visited_nodes.fetch_add(1, std::memory_order_relaxed);
        return true;
      }
    }
  };

  auto accept_leaf = [&](const GeneralItem* const* chosen, int32_t spent, GeneralScratch& svt_s,
                         GeneralScratch& ce_s) {
    std::vector<IdentityDim> svt_dims, ce_dims;
    svt_dims.reserve(N);
    ce_dims.reserve(N * 2);
    for (int32_t p = 0; p < N; ++p) {
      const auto& it = *chosen[p];
      if (!it.svt_ids.empty()) svt_dims.push_back({p, -1, &it.svt_ids, &it.svt_dense_ids});
      for (size_t d = 0; d < it.ce_ids.size(); ++d) {
        ce_dims.push_back({p, static_cast<int32_t>(d), &it.ce_ids[d], &it.ce_dense_identities[d]});
      }
    }
    std::vector<int32_t> svt_matched, ce_matched;
    if (!match_dimensions(svt_dims, svt_matched, svt_s)) return;
    if (!match_dimensions(ce_dims, ce_matched, ce_s)) return;

    GeneralWitness w;
    w.problem_index = prob.problem_index;
    w.slot_count = N;
    w.total_cost = spent;
    w.packed.fill(-1);

    int32_t total_bond = 0;
    for (int32_t p = 0; p < N; ++p) {
      const auto& it = *chosen[p];
      int32_t bond = 0;
      if (it.receiver_profile >= 0) {
        const int32_t r = it.receiver_profile;
        int32_t rate = it.self_rate;
        int32_t val = it.self_value;
        for (int32_t q = 0; q < N; ++q) {
          rate += chosen[q]->team_rates[r];
          val += chosen[q]->team_values[r];
        }
        bond = exact_slot_score(first_vals[p], rate, prob.rate_cap, val);
      }
      total_bond += bond;
      const int32_t base = 4 + p * 6;
      w.packed[base + 0] = it.orig_index;
      w.packed[base + 1] = -1;
      w.packed[base + 2] = -1;
      w.packed[base + 3] = -1;
      w.packed[base + 4] = bond;
      w.packed[base + 5] = it.cost;
    }
    for (size_t i = 0; i < svt_dims.size(); ++i) {
      w.packed[4 + svt_dims[i].pos * 6 + 1] = svt_matched[i];
    }
    for (size_t i = 0; i < ce_dims.size(); ++i) {
      const int32_t base = 4 + ce_dims[i].pos * 6;
      if (ce_dims[i].dim_idx == 0) w.packed[base + 2] = ce_matched[i];
      else if (ce_dims[i].dim_idx == 1) w.packed[base + 3] = ce_matched[i];
    }
    w.total_bond = total_bond;
    w.packed[0] = prob.problem_index;
    w.packed[1] = total_bond;
    w.packed[2] = spent;
    w.packed[3] = N;
    collector.submit(w, false);
  };

  // Parallel over position 0 items.
  const auto& root_items = ordered[0];
  int32_t hw = static_cast<int32_t>(std::thread::hardware_concurrency());
  if (hw <= 0) hw = 4;
  int32_t workers = num_threads > 0 ? num_threads : std::min(hw, 8);
  if (has_budget && max_nodes <= 1024) workers = 1;
  workers = std::max(1, std::min<int32_t>(workers, static_cast<int32_t>(root_items.size())));
  std::atomic<size_t> next_root{0};

  auto worker_fn = [&]() {
    GeneralScratch svt_s, ce_s;
    svt_s.init(max_dense);
    ce_s.init(max_dense);
    std::vector<int32_t> svt_used(prob.svt_class_caps.size(), 0);
    std::vector<int32_t> ce_used(prob.ce_class_caps.size(), 0);
    const GeneralItem* chosen[kMaxPositions] = {nullptr};

    auto cap_ok = [&](const GeneralItem& it) -> bool {
      if (it.svt_class_idx >= 0 && svt_used[it.svt_class_idx] >= prob.svt_class_caps[it.svt_class_idx]) return false;
      const auto& ci = it.ce_class_indices;
      if (ci.empty()) return true;
      if (ci.size() == 1) return ce_used[ci[0]] < prob.ce_class_caps[ci[0]];
      if (ci.size() == 2) {
        if (ci[0] == ci[1]) return ce_used[ci[0]] + 2 <= prob.ce_class_caps[ci[0]];
        return ce_used[ci[0]] < prob.ce_class_caps[ci[0]] && ce_used[ci[1]] < prob.ce_class_caps[ci[1]];
      }
      return true;
    };

    auto change_cap = [&](const GeneralItem& it, int32_t delta) {
      if (it.svt_class_idx >= 0) svt_used[it.svt_class_idx] += delta;
      for (int32_t c : it.ce_class_indices) ce_used[c] += delta;
    };

    auto assigned_upper = [&](int32_t count) -> int32_t {
      int32_t total = 0;
      for (int32_t p = 0; p < count; ++p) {
        const auto& it = *chosen[p];
        const int32_t r = it.receiver_profile;
        if (r < 0) continue;
        int32_t rate = it.self_rate + suffix_r[count][r];
        int32_t val = it.self_value + suffix_v[count][r];
        for (int32_t q = 0; q < count; ++q) {
          rate += chosen[q]->team_rates[r];
          val += chosen[q]->team_values[r];
        }
        total += upper_slot_score(first_vals[p], rate, prob.rate_cap, val);
      }
      return total;
    };

    auto dfs = [&](auto&& self, int32_t p, int32_t spent) -> void {
      if (progress.cancelled.load(std::memory_order_relaxed) || budget_hit.load(std::memory_order_relaxed)) return;
      if (!try_node()) return;
      if (p == N) {
        accept_leaf(chosen, spent, svt_s, ce_s);
        return;
      }
      const int32_t remaining = prob.max_cost - spent;
      const int32_t b_idx = std::min(remaining, dp_budget);
      if (dp[p][b_idx] == kImpossibleScore) return;
      const int32_t up = assigned_upper(p) + dp[p][b_idx];
      if (collector.has_best() && up <= collector.best_bond()) return;

      const int32_t sym = prob.positions[p].symmetry_group;
      int32_t prev_sym_order = -1;
      if (sym >= 0) {
        for (int32_t q = 0; q < p; ++q) {
          if (prob.positions[q].symmetry_group == sym) prev_sym_order = chosen[q]->symmetry_order;
        }
      }

      for (const GeneralItem* item : ordered[p]) {
        if (item->cost > remaining) continue;
        if (!cap_ok(*item)) continue;
        if (sym >= 0 && item->symmetry_order < prev_sym_order) continue;
        chosen[p] = item;
        change_cap(*item, 1);
        self(self, p + 1, spent + item->cost);
        change_cap(*item, -1);
        chosen[p] = nullptr;
        if (progress.cancelled.load(std::memory_order_relaxed) || budget_hit.load(std::memory_order_relaxed)) return;
      }
    };

    while (true) {
      if (progress.cancelled.load(std::memory_order_relaxed) || budget_hit.load(std::memory_order_relaxed)) break;
      const size_t idx = next_root.fetch_add(1, std::memory_order_relaxed);
      if (idx >= root_items.size()) break;
      const GeneralItem* item = root_items[idx];
      if (item->cost > prob.max_cost || !cap_ok(*item)) continue;
      chosen[0] = item;
      change_cap(*item, 1);
      dfs(dfs, 1, item->cost);
      change_cap(*item, -1);
      chosen[0] = nullptr;
    }
  };

  if (workers <= 1) {
    worker_fn();
  } else {
    std::vector<std::thread> pool;
    pool.reserve(workers);
    for (int32_t w = 0; w < workers; ++w) pool.emplace_back(worker_fn);
    for (auto& t : pool) t.join();
  }
}

}  // namespace

void run_general_engine(
    BufferReader& reader,
    int32_t num_threads,
    int32_t max_nodes,
    int32_t /*max_ties*/,
    int32_t max_candidates,
    SolverProgressState& progress) {
  std::vector<GeneralProblem> problems;
  if (!parse_general_problems(reader, problems)) {
    std::lock_guard<std::mutex> lock(progress.result_mutex);
    progress.error_message = "invalid general binary problem buffer";
    progress.state.store(BOND_STATE_ERROR, std::memory_order_release);
    return;
  }

  GeneralCollector collector(max_candidates, progress);
  const bool has_budget = max_nodes >= 0;
  std::atomic<int64_t> node_count{0};
  std::atomic<bool> budget_hit{false};

  for (const auto& prob : problems) {
    if (progress.cancelled.load(std::memory_order_relaxed) || budget_hit.load(std::memory_order_relaxed)) break;
    solve_single_general_problem(prob, num_threads, has_budget, max_nodes, node_count, budget_hit, collector, progress);
  }

  const bool cancelled = progress.cancelled.load(std::memory_order_acquire);
  const bool proven = !cancelled && !budget_hit.load(std::memory_order_acquire);
  collector.publish_snapshot(proven);
  progress.state.store(cancelled ? BOND_STATE_CANCELLED : BOND_STATE_COMPLETED, std::memory_order_release);
  progress.revision.fetch_add(1, std::memory_order_release);
}

}  // namespace bond_solver
