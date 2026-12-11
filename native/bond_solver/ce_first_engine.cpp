#include "bond_solver_common.h"

#include <array>
#include <thread>
#include <unordered_map>

namespace bond_solver {
namespace {

constexpr uint32_t kFlagSupport = 1u << 0;
constexpr uint32_t kFlagFixedServant = 1u << 1;
constexpr uint32_t kFlagVariableServant = 1u << 2;
constexpr uint32_t kFlagBondLimit = 1u << 3;
constexpr uint32_t kFlagFreeCe1 = 1u << 4;
constexpr uint32_t kFlagFreeCe3 = 1u << 5;
constexpr uint32_t kFlagAutoGrand = 1u << 6;
constexpr uint32_t kFlagRequiresServant = 1u << 7;

struct CeFirstServant {
  int32_t id = 0;
  int32_t limit = 0;
  int32_t cost = 0;
  int32_t profile = 0;
  int32_t self_rate = 0;
  int32_t self_value = 0;
  int32_t dense_id = 0;
  bool grand_eligible = false;
};

struct SupportChoice {
  std::vector<int32_t> rates;
  std::vector<int32_t> values;
};

struct PositionData {
  bool support = false;
  bool fixed_servant = false;
  bool variable_servant = false;
  bool bond_limit = false;
  bool free_ce1 = false;
  bool free_ce3 = false;
  bool auto_grand = false;
  bool requires_servant = false;
  int32_t first = 0;
  int32_t fixed_ce1_cost = 0;
  std::vector<CeFirstServant> servants;
  std::vector<SupportChoice> support_choices;
};

struct OwnCeData {
  int32_t cost = 0;
  bool repeatable = false;
  int32_t identity_capacity = 0;
  std::vector<int32_t> rates;
  std::vector<int32_t> values;
  std::vector<int32_t> sorted_ids;
  std::vector<int32_t> dense_identities;

  bool can_add(int32_t count) const { return repeatable || count < identity_capacity; }
};

struct CeFirstProblem {
  int32_t max_cost = 0;
  int32_t rate_cap = 0;
  int32_t fixed_cost = 0;
  int32_t profile_count = 0;
  int32_t position_count = 0;
  int32_t own_ce_count = 0;
  int32_t num_identities = 0;
  int32_t num_servant_dense_ids = 0;
  std::vector<int32_t> fixed_rates;
  std::vector<int32_t> fixed_values;
  IdentityBitset fixed_ce_identities;
  std::vector<PositionData> positions;
  std::vector<OwnCeData> own_ces;
  std::vector<std::vector<int32_t>> grand_layouts;
};

struct CostIdGroup {
  int32_t cost = 0;
  // Ranges into a flat servants vector: each entry is (start, count) for one servant ID.
  std::vector<std::pair<int32_t, int32_t>> id_ranges;
};

struct UpperGroup {
  bool fixed_servant = false;
  int32_t first = 0;
  std::vector<CeFirstServant> servants;
  // Distinct servant costs present in this group (typically <= 7 in FGO: 0,3,4,7,9,12,16)
  // and servants grouped by (profile, self_rate, self_value, cost) for cost-aware upper bound.
  std::vector<CeFirstServant> cost_servants;
};

struct SolvedTeamRecord {
  int32_t layout_index = -1;
  int32_t total_bond = 0;
  int32_t total_cost = 0;
  int32_t slot_count = 0;
  std::array<int32_t, BOND_CE_FIRST_TEAM_STRIDE> packed{};

  bool operator==(const SolvedTeamRecord& other) const {
    return total_bond == other.total_bond && total_cost == other.total_cost && packed == other.packed;
  }
};

bool team_score_better(const SolvedTeamRecord& a, const SolvedTeamRecord& b) {
  if (a.total_bond != b.total_bond) return a.total_bond > b.total_bond;
  return a.total_cost > b.total_cost;
}

bool team_same_signature(const SolvedTeamRecord& a, const SolvedTeamRecord& b) {
  if (a.slot_count != b.slot_count) return false;
  for (int32_t p = 0; p < a.slot_count; ++p) {
    const int32_t base = 4 + p * 10;
    // Compare servant_id, servant_limit, ce1_id, ce3_id, support_choice_idx, enable_grand
    if (a.packed[base + 0] != b.packed[base + 0] || a.packed[base + 1] != b.packed[base + 1] ||
        a.packed[base + 3] != b.packed[base + 3] || a.packed[base + 5] != b.packed[base + 5] ||
        a.packed[base + 6] != b.packed[base + 6] || a.packed[base + 9] != b.packed[base + 9]) {
      return false;
    }
  }
  return true;
}

// Per-layout precomputed metadata (read-only across worker threads).
struct LayoutContext {
  const CeFirstProblem* base = nullptr;
  int32_t layout_index = -1;
  std::vector<PositionData> positions;
  std::vector<int32_t> ce1_slots;
  std::vector<int32_t> ce3_slots;
  std::vector<int32_t> support_slots;
  std::vector<int32_t> free_positions;
  int32_t required_rewards = 0;
  int32_t max_ce_cost = 0;
  int32_t max_servant_cost = 0;
  int32_t mandatory_mask = 0;
  int32_t free_ce1_mask = 0;
  int32_t guaranteed_ce1_slots = 0;
  bool feasible_basic = true;

  std::vector<UpperGroup> upper_groups;
  std::array<int32_t, kMaxPositions> upper_group_at_pos{};

  // Support suffix upper bounds: [support_idx][profile]
  std::vector<std::vector<int32_t>> support_upper_rates;
  std::vector<std::vector<int32_t>> support_upper_values;

  // Heuristic ordering of ownCes and supportChoices
  std::vector<int32_t> ce_order;
  std::vector<int32_t> ce_rank;
  std::vector<std::vector<int32_t>> support_order;

  // SourceBound pre-sorted indices per profile: [profile][idx]
  std::vector<std::vector<int32_t>> rate_order_by_profile;
  std::vector<std::vector<int32_t>> value_order_by_profile;

  // Pre-grouped servants per free_position bit: flat array + cost/id ranges
  std::vector<std::vector<CeFirstServant>> flat_servants_by_bit;
  std::vector<std::vector<CostIdGroup>> cost_groups_by_bit;

  void build(const CeFirstProblem& prob, int32_t l_idx, const std::vector<int32_t>* grand_pos) {
    base = &prob;
    layout_index = l_idx;
    positions = prob.positions;
    if (grand_pos != nullptr) {
      for (int32_t p : *grand_pos) {
        auto& pos = positions[p];
        pos.support = false;
        pos.fixed_servant = false;
        pos.variable_servant = true;
        pos.free_ce3 = true;
        pos.auto_grand = true;
        pos.requires_servant = true;
        std::vector<CeFirstServant> filtered;
        filtered.reserve(pos.servants.size());
        for (const auto& s : pos.servants) {
          if (s.grand_eligible) filtered.push_back(s);
        }
        pos.servants = std::move(filtered);
        pos.support_choices.clear();
      }
    }

    for (int32_t p = 0; p < prob.position_count; ++p) {
      if (positions[p].free_ce1) ce1_slots.push_back(p);
      if (positions[p].auto_grand) {
        ce3_slots.push_back(p);
        ++required_rewards;
      }
      if (positions[p].support) support_slots.push_back(p);
      if (!positions[p].support && positions[p].variable_servant) {
        free_positions.push_back(p);
      }
    }
    for (int32_t p = 0; p < prob.position_count; ++p) {
      if (positions[p].free_ce3 && !positions[p].auto_grand) ce3_slots.push_back(p);
    }

    // Check mandatory servant lower bound on cost.
    int32_t mandatory_count = 0;
    int32_t min_pos_cost = 0;
    std::unordered_map<int32_t, int32_t> min_cost_by_id;
    for (int32_t p = 0; p < prob.position_count; ++p) {
      const auto& pos = positions[p];
      if (pos.support || !pos.variable_servant || !pos.requires_servant) continue;
      ++mandatory_count;
      int32_t cheapest = prob.max_cost + 1;
      for (const auto& s : pos.servants) {
        if (s.cost < cheapest) cheapest = s.cost;
        auto it = min_cost_by_id.find(s.id);
        if (it == min_cost_by_id.end()) {
          min_cost_by_id.emplace(s.id, s.cost);
        } else if (s.cost < it->second) {
          it->second = s.cost;
        }
      }
      min_pos_cost += cheapest;
    }
    if (static_cast<int32_t>(min_cost_by_id.size()) < mandatory_count) {
      feasible_basic = false;
      return;
    }
    std::vector<int32_t> min_costs;
    min_costs.reserve(min_cost_by_id.size());
    for (const auto& kv : min_cost_by_id) min_costs.push_back(kv.second);
    std::sort(min_costs.begin(), min_costs.end());
    int32_t min_distinct_cost = 0;
    for (int32_t i = 0; i < mandatory_count; ++i) min_distinct_cost += min_costs[i];
    const int32_t min_svt_cost = std::max(min_pos_cost, min_distinct_cost);
    max_ce_cost = prob.max_cost - min_svt_cost;
    if (prob.fixed_cost > max_ce_cost) {
      feasible_basic = false;
      return;
    }

    // Masks & max servant cost
    for (int32_t bit = 0; bit < static_cast<int32_t>(free_positions.size()); ++bit) {
      const int32_t p = free_positions[bit];
      if (positions[p].requires_servant) mandatory_mask |= (1 << bit);
      if (positions[p].free_ce1) free_ce1_mask |= (1 << bit);
      int32_t highest_cost = 0;
      for (const auto& s : positions[p].servants) {
        if (s.cost > highest_cost) highest_cost = s.cost;
      }
      max_servant_cost += highest_cost;
    }
    for (int32_t p : ce1_slots) {
      if (!positions[p].variable_servant) ++guaranteed_ce1_slots;
    }

    // Deduplicate upper-bound servants & group identical positions.
    upper_group_at_pos.fill(-1);
    std::unordered_map<std::string, int32_t> group_by_key;
    for (int32_t p = 0; p < prob.position_count; ++p) {
      const auto& pos = positions[p];
      if (pos.support || pos.bond_limit) continue;
      // Deduplicate by (profile, self_rate, self_value) preserving first-seen order.
      std::vector<CeFirstServant> distinct;
      std::vector<CeFirstServant> cost_distinct;
      std::unordered_map<uint64_t, bool> seen;
      std::unordered_map<uint64_t, int32_t> min_cost_seen;
      std::string key;
      key.reserve(128);
      key += std::to_string(pos.first);
      key += pos.fixed_servant ? "|1|" : "|0|";
      for (const auto& s : pos.servants) {
        const uint64_t h = (static_cast<uint64_t>(static_cast<uint32_t>(s.profile)) << 40) ^
                           (static_cast<uint64_t>(static_cast<uint32_t>(s.self_rate + 100000)) << 20) ^
                           static_cast<uint64_t>(static_cast<uint32_t>(s.self_value + 100000));
        if (seen.emplace(h, true).second) {
          distinct.push_back(s);
          key += std::to_string(s.profile) + "," + std::to_string(s.self_rate) + "," + std::to_string(s.self_value) + ";";
        }
        auto it_c = min_cost_seen.find(h);
        if (it_c == min_cost_seen.end()) {
          min_cost_seen.emplace(h, static_cast<int32_t>(cost_distinct.size()));
          cost_distinct.push_back(s);
        } else if (s.cost < cost_distinct[it_c->second].cost) {
          cost_distinct[it_c->second].cost = s.cost;
        }
      }
      // Also include cost_distinct fingerprint in key so cost-aware bounds match exactly.
      for (const auto& s : cost_distinct) {
        key += "|" + std::to_string(s.cost);
      }
      auto it = group_by_key.find(key);
      if (it == group_by_key.end()) {
        int32_t idx = static_cast<int32_t>(upper_groups.size());
        group_by_key.emplace(std::move(key), idx);
        upper_groups.push_back(UpperGroup{pos.fixed_servant, pos.first, std::move(distinct), std::move(cost_distinct)});
        upper_group_at_pos[p] = idx;
      } else {
        upper_group_at_pos[p] = it->second;
      }
    }

    // Support suffix upper bounds
    const int32_t S = static_cast<int32_t>(support_slots.size());
    const int32_t R = prob.profile_count;
    support_upper_rates.assign(S + 1, std::vector<int32_t>(R, 0));
    support_upper_values.assign(S + 1, std::vector<int32_t>(R, 0));
    for (int32_t s = S - 1; s >= 0; --s) {
      const auto& choices = positions[support_slots[s]].support_choices;
      if (choices.empty()) {
        feasible_basic = false;
        return;
      }
      std::vector<int32_t> local_r(R, 0), local_v(R, 0);
      for (const auto& ch : choices) {
        for (int32_t r = 0; r < R; ++r) {
          if (ch.rates[r] > local_r[r]) local_r[r] = ch.rates[r];
          if (ch.values[r] > local_v[r]) local_v[r] = ch.values[r];
        }
      }
      for (int32_t r = 0; r < R; ++r) {
        support_upper_rates[s][r] = local_r[r] + support_upper_rates[s + 1][r];
        support_upper_values[s][r] = local_v[r] + support_upper_values[s + 1][r];
      }
    }

    // Heuristic ordering
    int32_t first_scale = 0;
    for (int32_t p = 0; p < prob.position_count; ++p) {
      if (positions[p].first > first_scale) first_scale = positions[p].first;
    }
    auto priority = [first_scale](const std::vector<int32_t>& rr, const std::vector<int32_t>& vv) -> int64_t {
      int64_t sr = 0, sv = 0;
      for (int32_t x : rr) sr += x;
      for (int32_t x : vv) sv += x;
      return sr * first_scale + sv * 1000;
    };

    ce_order.resize(prob.own_ce_count);
    for (int32_t i = 0; i < prob.own_ce_count; ++i) ce_order[i] = i;
    std::stable_sort(ce_order.begin(), ce_order.end(), [&](int32_t a, int32_t b) {
      const int64_t pa = priority(prob.own_ces[a].rates, prob.own_ces[a].values);
      const int64_t pb = priority(prob.own_ces[b].rates, prob.own_ces[b].values);
      return pa != pb ? pa > pb : a < b;
    });
    ce_rank.assign(prob.own_ce_count, 0);
    for (int32_t rank = 0; rank < prob.own_ce_count; ++rank) ce_rank[ce_order[rank]] = rank;

    support_order.resize(S);
    for (int32_t s = 0; s < S; ++s) {
      const auto& choices = positions[support_slots[s]].support_choices;
      support_order[s].resize(choices.size());
      for (size_t i = 0; i < choices.size(); ++i) support_order[s][i] = static_cast<int32_t>(i);
      std::stable_sort(support_order[s].begin(), support_order[s].end(), [&](int32_t a, int32_t b) {
        const int64_t pa = priority(choices[a].rates, choices[a].values);
        const int64_t pb = priority(choices[b].rates, choices[b].values);
        return pa != pb ? pa > pb : a < b;
      });
    }

    // SourceBound sorted orders per profile
    rate_order_by_profile.resize(R);
    value_order_by_profile.resize(R);
    for (int32_t r = 0; r < R; ++r) {
      rate_order_by_profile[r] = ce_order;
      std::stable_sort(rate_order_by_profile[r].begin(), rate_order_by_profile[r].end(), [&](int32_t a, int32_t b) {
        return prob.own_ces[a].rates[r] > prob.own_ces[b].rates[r];
      });
      value_order_by_profile[r] = ce_order;
      std::stable_sort(value_order_by_profile[r].begin(), value_order_by_profile[r].end(), [&](int32_t a, int32_t b) {
        return prob.own_ces[a].values[r] > prob.own_ces[b].values[r];
      });
    }

    // Pre-group servants by (cost, id) for each free position bit.
    const int32_t F = static_cast<int32_t>(free_positions.size());
    flat_servants_by_bit.resize(F);
    cost_groups_by_bit.resize(F);
    for (int32_t bit = 0; bit < F; ++bit) {
      const auto& svts = positions[free_positions[bit]].servants;
      std::vector<int32_t> cost_order;
      std::unordered_map<int32_t, std::vector<int32_t>> id_order_by_cost;
      std::unordered_map<int32_t, std::unordered_map<int32_t, std::vector<CeFirstServant>>> grouped;
      for (const auto& s : svts) {
        if (grouped.find(s.cost) == grouped.end()) cost_order.push_back(s.cost);
        auto& by_id = grouped[s.cost];
        if (by_id.find(s.id) == by_id.end()) id_order_by_cost[s.cost].push_back(s.id);
        by_id[s.id].push_back(s);
      }
      auto& flat = flat_servants_by_bit[bit];
      auto& groups = cost_groups_by_bit[bit];
      flat.reserve(svts.size());
      groups.reserve(cost_order.size());
      for (int32_t c : cost_order) {
        CostIdGroup g;
        g.cost = c;
        const auto& ids = id_order_by_cost[c];
        g.id_ranges.reserve(ids.size());
        for (int32_t id : ids) {
          const auto& list = grouped[c][id];
          int32_t start = static_cast<int32_t>(flat.size());
          flat.insert(flat.end(), list.begin(), list.end());
          g.id_ranges.emplace_back(start, static_cast<int32_t>(list.size()));
        }
        groups.push_back(std::move(g));
      }
    }
  }

  int32_t source_bound_contribution(
      int32_t profile,
      int32_t slots,
      int32_t start_rank,
      const int32_t* counts,
      bool is_value,
      int32_t cost_left) const {
    if (slots <= 0) return 0;
    const auto& own_ces = base->own_ces;
    int32_t left = slots;
    if (cost_left >= 0) {
      int32_t min_cost = std::numeric_limits<int32_t>::max();
      for (int32_t rank = start_rank; rank < base->own_ce_count; ++rank) {
        const int32_t idx = ce_order[rank];
        const auto& ce = own_ces[idx];
        if (!ce.can_add(counts[idx]) || ce.cost > cost_left) continue;
        if (ce.cost < min_cost) min_cost = ce.cost;
        if (min_cost == 0) break;
      }
      if (min_cost == std::numeric_limits<int32_t>::max()) return 0;
      if (min_cost > 0) {
        const int32_t max_affordable = cost_left / min_cost;
        if (max_affordable < left) left = max_affordable;
        if (left <= 0) return 0;
      }
    }
    const auto& sorted = is_value ? value_order_by_profile[profile] : rate_order_by_profile[profile];
    int32_t total = 0;
    for (int32_t idx : sorted) {
      const auto& ce = own_ces[idx];
      const int32_t amount = is_value ? ce.values[profile] : ce.rates[profile];
      if (amount <= 0) break;
      if (ce_rank[idx] < start_rank) continue;
      if (cost_left >= 0 && ce.cost > cost_left) continue;
      const int32_t cap = ce.repeatable ? left : std::min(left, ce.identity_capacity - counts[idx]);
      if (cap <= 0) continue;
      total += cap * amount;
      left -= cap;
      if (left == 0) break;
    }
    return total;
  }
};

// Reusable thread-local scratch buffers (zero heap allocation inside hot loops).
struct ThreadScratch {
  struct ScoredChoice {
    const CeFirstServant* servant = nullptr;
    int32_t bit = 0;
    int32_t score = 0;
  };
  struct DpEntry {
    int32_t cost = 0;
    int32_t score = 0;
    int32_t node_idx = -1;
  };
  struct PathNode {
    int32_t prev_node = -1;
    int32_t choice_idx = -1;
  };

  IdentityBitset used_ids;
  std::vector<int32_t> owner;
  std::vector<int32_t> seen_stamp;
  int32_t stamp = 1;

  std::vector<int32_t> upper_rates;
  std::vector<int32_t> upper_values;
  std::vector<int32_t> upper_scores;

  // DP buffers
  std::vector<int32_t> id_to_active;
  std::vector<int32_t> touched_dense_ids;
  std::vector<std::vector<int32_t>> active_choices;
  std::vector<ScoredChoice> all_choices;
  std::array<std::vector<DpEntry>, 64> dp;
  std::vector<DpEntry> merged_buf;
  std::vector<PathNode> path_nodes;

  void init(int32_t profiles, int32_t num_identities, int32_t num_dense_svts) {
    used_ids.init(num_identities);
    owner.assign(num_identities, -1);
    seen_stamp.assign(num_identities, 0);
    upper_rates.resize(profiles);
    upper_values.resize(profiles);
    upper_scores.resize(kMaxPositions);
    id_to_active.assign(num_dense_svts, -1);
    touched_dense_ids.reserve(64);
    active_choices.reserve(64);
    all_choices.reserve(128);
    merged_buf.reserve(64);
    path_nodes.reserve(2048);
  }
};

// Exact CE identity matcher matching ce_identity.dart semantics.
bool match_ce_ids(
    const CeFirstProblem& prob,
    const int32_t* selected,
    int32_t len,
    int32_t* out_ids,
    ThreadScratch& scratch) {
  if (len == 0) return true;
  int32_t order[kMaxSlots];
  for (int32_t i = 0; i < len; ++i) order[i] = i;
  std::stable_sort(order, order + len, [&](int32_t a, int32_t b) {
    return prob.own_ces[selected[a]].sorted_ids.size() < prob.own_ces[selected[b]].sorted_ids.size();
  });

  scratch.used_ids.copy_from(prob.fixed_ce_identities);
  int32_t checks = 0;
  bool exhausted = false;

  auto dfs = [&](auto&& self, int32_t depth) -> bool {
    if (depth == len) return true;
    const int32_t dim = order[depth];
    const auto& ce = prob.own_ces[selected[dim]];
    const bool restricted = !ce.repeatable;
    const int32_t id_count = static_cast<int32_t>(ce.sorted_ids.size());
    for (int32_t k = 0; k < id_count; ++k) {
      if (++checks > 128) {
        exhausted = true;
        return false;
      }
      const int32_t ident = ce.dense_identities[k];
      if (restricted) {
        if (scratch.used_ids.test(ident)) continue;
        scratch.used_ids.set(ident);
      }
      out_ids[dim] = ce.sorted_ids[k];
      if (self(self, depth + 1)) return true;
      if (restricted) scratch.used_ids.clear_bit(ident);
      if (exhausted || !restricted) return false;
    }
    return false;
  };

  if (dfs(dfs, 0)) return true;
  if (!exhausted) return false;

  // Kuhn augmenting path fallback (exact suffix feasibility + original-order greedy lock).
  auto can_complete = [&](int32_t start_depth) -> bool {
    std::fill(scratch.owner.begin(), scratch.owner.end(), -1);
    auto augment = [&](auto&& self, int32_t dim, int32_t cur_stamp) -> bool {
      const auto& ce = prob.own_ces[selected[dim]];
      const int32_t id_count = static_cast<int32_t>(ce.sorted_ids.size());
      for (int32_t k = 0; k < id_count; ++k) {
        const int32_t ident = ce.dense_identities[k];
        if (scratch.used_ids.test(ident) || scratch.seen_stamp[ident] == cur_stamp) continue;
        scratch.seen_stamp[ident] = cur_stamp;
        const int32_t prev = scratch.owner[ident];
        if (prev == -1 || self(self, prev, cur_stamp)) {
          scratch.owner[ident] = dim;
          return true;
        }
      }
      return false;
    };

    for (int32_t i = start_depth; i < len; ++i) {
      const int32_t dim = order[i];
      const auto& ce = prob.own_ces[selected[dim]];
      if (ce.sorted_ids.empty()) return false;
      if (!ce.repeatable) {
        const int32_t cur_stamp = ++scratch.stamp;
        if (!augment(augment, dim, cur_stamp)) return false;
      }
    }
    return true;
  };

  if (!can_complete(0)) return false;
  for (int32_t depth = 0; depth < len; ++depth) {
    const int32_t dim = order[depth];
    const auto& ce = prob.own_ces[selected[dim]];
    bool found = false;
    const int32_t id_count = static_cast<int32_t>(ce.sorted_ids.size());
    for (int32_t k = 0; k < id_count; ++k) {
      const int32_t ident = ce.dense_identities[k];
      if (!ce.repeatable) {
        if (scratch.used_ids.test(ident)) continue;
        scratch.used_ids.set(ident);
      }
      if (ce.repeatable || can_complete(depth + 1)) {
        out_ids[dim] = ce.sorted_ids[k];
        found = true;
        break;
      }
      if (!ce.repeatable) scratch.used_ids.clear_bit(ident);
    }
    if (!found) return false;
  }
  return true;
}

// Compute upper bound for current prefix state.
int32_t compute_prefix_upper(
    const LayoutContext& ctx,
    const int32_t* cur_rates,
    const int32_t* cur_values,
    const int32_t* counts,
    int32_t cur_cost,
    int32_t slots1_left,
    int32_t slots3_left,
    int32_t support_idx,
    int32_t start1_rank,
    int32_t start3_rank,
    ThreadScratch& scratch) {
  const int32_t R = ctx.base->profile_count;
  const int32_t cost_left = ctx.max_ce_cost - cur_cost;
  const auto& sup_r = ctx.support_upper_rates[support_idx];
  const auto& sup_v = ctx.support_upper_values[support_idx];
  int32_t* ur = scratch.upper_rates.data();
  int32_t* uv = scratch.upper_values.data();

  if (slots1_left == 0 && slots3_left == 0 && support_idx == static_cast<int32_t>(ctx.support_slots.size())) {
    std::memcpy(ur, cur_rates, sizeof(int32_t) * R);
    std::memcpy(uv, cur_values, sizeof(int32_t) * R);
  } else {
    for (int32_t r = 0; r < R; ++r) {
      ur[r] = cur_rates[r] +
              ctx.source_bound_contribution(r, slots1_left, start1_rank, counts, false, cost_left) +
              ctx.source_bound_contribution(r, slots3_left, start3_rank, counts, false, -1) + sup_r[r];
      uv[r] = cur_values[r] +
              ctx.source_bound_contribution(r, slots1_left, start1_rank, counts, true, cost_left) +
              ctx.source_bound_contribution(r, slots3_left, start3_rank, counts, true, -1) + sup_v[r];
    }
  }

  const int32_t rate_cap = ctx.base->rate_cap;
  const int32_t G = static_cast<int32_t>(ctx.upper_groups.size());
  for (int32_t g = 0; g < G; ++g) {
    const auto& grp = ctx.upper_groups[g];
    int32_t highest = grp.fixed_servant ? kImpossibleScore : 0;
    for (const auto& s : grp.servants) {
      const int32_t sc = exact_slot_score(grp.first, s.self_rate + ur[s.profile], rate_cap, s.self_value + uv[s.profile]);
      if (sc > highest) highest = sc;
    }
    scratch.upper_scores[g] = highest;
  }

  int32_t upper = 0;
  for (int32_t p = 0; p < ctx.base->position_count; ++p) {
    const int32_t g = ctx.upper_group_at_pos[p];
    if (g >= 0) upper += scratch.upper_scores[g];
  }
  // Cost-aware relaxation (relaxes only servant ID uniqueness, exact on servant COST):
  // Every valid completion has total servant cost <= max_cost - cur_cost.
  const int32_t rem_svt_cost = std::min(ctx.base->max_cost - cur_cost, ctx.max_servant_cost);
  if (rem_svt_cost >= 0 && rem_svt_cost <= 256 && !ctx.free_positions.empty()) {
    // Fixed non-variable servant score is already fixed; only variable positions spend rem_svt_cost.
    int32_t fixed_upper = 0;
    int32_t dp_cur[257];
    int32_t dp_nxt[257];
    dp_cur[0] = 0;
    for (int32_t c = 1; c <= rem_svt_cost; ++c) dp_cur[c] = kImpossibleScore;

    for (int32_t p = 0; p < ctx.base->position_count; ++p) {
      const auto& pos = ctx.positions[p];
      if (pos.support || pos.bond_limit) continue;
      const int32_t g = ctx.upper_group_at_pos[p];
      if (g < 0) continue;
      if (!pos.variable_servant) {
        fixed_upper += scratch.upper_scores[g];
        continue;
      }
      // Collect max score per distinct servant cost at this position.
      int32_t best_by_cost[257];
      int32_t used_costs[32];
      int32_t used_len = 0;
      if (!pos.requires_servant) {
        best_by_cost[0] = 0;
        used_costs[used_len++] = 0;
      } else {
        best_by_cost[0] = kImpossibleScore;
      }
      for (const auto& s : ctx.upper_groups[g].cost_servants) {
        if (s.cost > rem_svt_cost) continue;
        const int32_t sc =
            exact_slot_score(pos.first, s.self_rate + ur[s.profile], rate_cap, s.self_value + uv[s.profile]);
        bool found = false;
        for (int32_t i = 0; i < used_len; ++i) {
          if (used_costs[i] == s.cost) {
            if (sc > best_by_cost[s.cost]) best_by_cost[s.cost] = sc;
            found = true;
            break;
          }
        }
        if (!found && used_len < 32) {
          best_by_cost[s.cost] = sc;
          used_costs[used_len++] = s.cost;
        }
      }
      for (int32_t c = 0; c <= rem_svt_cost; ++c) dp_nxt[c] = kImpossibleScore;
      for (int32_t c = 0; c <= rem_svt_cost; ++c) {
        const int32_t prev = dp_cur[c];
        if (prev == kImpossibleScore) continue;
        for (int32_t i = 0; i < used_len; ++i) {
          const int32_t sc_cost = used_costs[i];
          const int32_t nc = c + sc_cost;
          if (nc > rem_svt_cost) continue;
          const int32_t cand = prev + best_by_cost[sc_cost];
          if (cand > dp_nxt[nc]) dp_nxt[nc] = cand;
        }
      }
      std::memcpy(dp_cur, dp_nxt, sizeof(int32_t) * (rem_svt_cost + 1));
    }
    int32_t best_var = kImpossibleScore;
    for (int32_t c = 0; c <= rem_svt_cost; ++c) {
      if (dp_cur[c] > best_var) best_var = dp_cur[c];
    }
    if (best_var == kImpossibleScore) return kImpossibleScore;
    const int32_t cost_upper = fixed_upper + best_var;
    if (cost_upper < upper) upper = cost_upper;
  }
  return upper;
}

// Merge two Pareto frontiers (sorted by strictly increasing cost & strictly increasing score).
void pareto_merge(
    const std::vector<ThreadScratch::DpEntry>& a,
    const std::vector<ThreadScratch::DpEntry>& b,
    int32_t delta_cost,
    int32_t delta_score,
    int32_t budget,
    int32_t choice_idx,
    std::vector<ThreadScratch::PathNode>& path_nodes,
    std::vector<ThreadScratch::DpEntry>& out) {
  out.clear();
  size_t ia = 0, ib = 0;
  const size_t na = a.size(), nb = b.size();
  int32_t max_score = kImpossibleScore;
  bool has_any = false;

  auto emit = [&](const ThreadScratch::DpEntry& e, bool from_b) {
    if (has_any && e.score <= max_score) return;
    if (!out.empty() && out.back().cost == e.cost) {
      // Strictly higher score at same cost replaces previous.
      out.back() = e;
      if (from_b) {
        const int32_t node_id = static_cast<int32_t>(path_nodes.size());
        path_nodes.push_back({e.node_idx, choice_idx});
        out.back().node_idx = node_id;
      }
    } else {
      out.push_back(e);
      if (from_b) {
        const int32_t node_id = static_cast<int32_t>(path_nodes.size());
        path_nodes.push_back({e.node_idx, choice_idx});
        out.back().node_idx = node_id;
      }
    }
    max_score = e.score;
    has_any = true;
  };

  while (ia < na || ib < nb) {
    if (ib < nb && b[ib].cost + delta_cost > budget) {
      ib = nb;  // b is sorted by cost ascending; all remaining exceed budget
      if (ia >= na) break;
    }
    if (ia < na && ib < nb) {
      const int32_t cost_b = b[ib].cost + delta_cost;
      if (a[ia].cost < cost_b) {
        emit(a[ia++], false);
      } else if (cost_b < a[ia].cost) {
        emit({cost_b, b[ib].score + delta_score, b[ib].node_idx}, true);
        ++ib;
      } else {
        const int32_t score_b = b[ib].score + delta_score;
        if (score_b > a[ia].score) {
          emit({cost_b, score_b, b[ib].node_idx}, true);
        } else {
          emit(a[ia], false);
        }
        ++ia;
        ++ib;
      }
    } else if (ia < na) {
      emit(a[ia++], false);
    } else {
      const int32_t cost_b = b[ib].cost + delta_cost;
      emit({cost_b, b[ib].score + delta_score, b[ib].node_idx}, true);
      ++ib;
    }
  }
}

// Exact Pareto 0/1 Servant DP + team assembly.
bool evaluate_combo(
    const LayoutContext& ctx,
    const int32_t* rates,
    const int32_t* values,
    const int32_t* sel1,
    int32_t len1,
    const int32_t* sel3,
    int32_t len3,
    const int32_t* sup_sel,
    const int32_t* matched_ids,
    int32_t ce_cost,
    ThreadScratch& scratch,
    SolvedTeamRecord& out_team) {
  const auto& prob = *ctx.base;
  const int32_t F = static_cast<int32_t>(ctx.free_positions.size());
  const int32_t remaining_cost = std::min(prob.max_cost - ce_cost, ctx.max_servant_cost);
  if (remaining_cost < 0) return false;

  // Reset touched active servant IDs
  for (int32_t dense_id : scratch.touched_dense_ids) {
    scratch.id_to_active[dense_id] = -1;
  }
  scratch.touched_dense_ids.clear();
  scratch.active_choices.clear();
  scratch.all_choices.clear();

  // Top-F distinct servant IDs per (position, cost) using fixed stack buffer (F <= 6).
  for (int32_t bit = 0; bit < F; ++bit) {
    const int32_t p = ctx.free_positions[bit];
    const auto& pos = ctx.positions[p];
    const auto& flat = ctx.flat_servants_by_bit[bit];
    const auto& groups = ctx.cost_groups_by_bit[bit];

    for (const auto& grp : groups) {
      if (grp.cost > remaining_cost) continue;
      ThreadScratch::ScoredChoice top[kMaxPositions];
      int32_t top_len = 0;

      for (const auto& range : grp.id_ranges) {
        const CeFirstServant* best_svt = nullptr;
        int32_t best_sc = kImpossibleScore;
        const int32_t end = range.first + range.second;
        for (int32_t idx = range.first; idx < end; ++idx) {
          const auto& svt = flat[idx];
          const int32_t sc = pos.bond_limit
                                 ? 0
                                 : exact_slot_score(pos.first, svt.self_rate + rates[svt.profile], prob.rate_cap,
                                                    svt.self_value + values[svt.profile]);
          if (best_svt == nullptr || sc > best_sc) {
            best_svt = &svt;
            best_sc = sc;
          }
        }
        // Insert into top[0..top_len) sorted descending by score (stable).
        if (top_len < F || best_sc > top[top_len - 1].score) {
          int32_t pos_ins = top_len < F ? top_len++ : F - 1;
          while (pos_ins > 0 && best_sc > top[pos_ins - 1].score) {
            top[pos_ins] = top[pos_ins - 1];
            --pos_ins;
          }
          top[pos_ins] = {best_svt, bit, best_sc};
        }
      }

      for (int32_t i = 0; i < top_len; ++i) {
        const int32_t choice_idx = static_cast<int32_t>(scratch.all_choices.size());
        scratch.all_choices.push_back(top[i]);
        const int32_t dense_id = top[i].servant->dense_id;
        int32_t slot = scratch.id_to_active[dense_id];
        if (slot == -1) {
          slot = static_cast<int32_t>(scratch.active_choices.size());
          scratch.id_to_active[dense_id] = slot;
          scratch.touched_dense_ids.push_back(dense_id);
          scratch.active_choices.emplace_back();
        }
        scratch.active_choices[slot].push_back(choice_idx);
      }
    }
  }

  // Pareto 0/1 DP over active servant IDs (descending mask order = zero table copy!).
  const int32_t masks = 1 << F;
  for (int32_t m = 0; m < masks; ++m) scratch.dp[m].clear();
  scratch.dp[0].push_back({0, 0, -1});
  scratch.path_nodes.clear();

  for (const auto& id_choices : scratch.active_choices) {
    for (int32_t mask = masks - 1; mask >= 0; --mask) {
      if (scratch.dp[mask].empty()) continue;
      for (int32_t c_idx : id_choices) {
        const auto& ch = scratch.all_choices[c_idx];
        const int32_t bit_mask = 1 << ch.bit;
        if ((mask & bit_mask) != 0) continue;
        const int32_t next_mask = mask | bit_mask;
        pareto_merge(scratch.dp[next_mask], scratch.dp[mask], ch.servant->cost, ch.score, remaining_cost, c_idx,
                     scratch.path_nodes, scratch.merged_buf);
        scratch.dp[next_mask].swap(scratch.merged_buf);
      }
    }
  }

  // Pick optimal feasible mask (last element of each Pareto list has max score & min cost for that score!).
  bool has_winner = false;
  int32_t winner_score = kImpossibleScore;
  int32_t winner_cost = 0;
  int32_t winner_node = -1;
  for (int32_t mask = 0; mask < masks; ++mask) {
    if (scratch.dp[mask].empty()) continue;
    if ((mask & ctx.mandatory_mask) != ctx.mandatory_mask) continue;
    if (ctx.guaranteed_ce1_slots + popcount32(static_cast<uint32_t>(mask & ctx.free_ce1_mask)) < len1) continue;
    const auto& best_for_mask = scratch.dp[mask].back();
    if (!has_winner || best_for_mask.score > winner_score ||
        (best_for_mask.score == winner_score && best_for_mask.cost < winner_cost)) {
      has_winner = true;
      winner_score = best_for_mask.score;
      winner_cost = best_for_mask.cost;
      winner_node = best_for_mask.node_idx;
    }
  }
  if (!has_winner) return false;

  // Reconstruct selected servants per position.
  const CeFirstServant* chosen_svt[kMaxPositions] = {nullptr};
  int32_t chosen_score[kMaxPositions] = {0};
  for (int32_t node = winner_node; node != -1; node = scratch.path_nodes[node].prev_node) {
    const auto& ch = scratch.all_choices[scratch.path_nodes[node].choice_idx];
    const int32_t p = ctx.free_positions[ch.bit];
    chosen_svt[p] = ch.servant;
    chosen_score[p] = ch.score;
  }

  // Assign equip1 and equip3 to concrete slots.
  int32_t ce1_cls_at[kMaxPositions], ce1_id_at[kMaxPositions];
  int32_t ce3_cls_at[kMaxPositions], ce3_id_at[kMaxPositions];
  int32_t sup_choice_at[kMaxPositions];
  for (int32_t p = 0; p < kMaxPositions; ++p) {
    ce1_cls_at[p] = ce1_id_at[p] = ce3_cls_at[p] = ce3_id_at[p] = sup_choice_at[p] = -1;
  }

  int32_t assigned = 0;
  for (int32_t p : ctx.ce1_slots) {
    if (ctx.positions[p].variable_servant && chosen_svt[p] == nullptr) continue;
    if (assigned == len1) break;
    ce1_cls_at[p] = sel1[assigned];
    ce1_id_at[p] = matched_ids[assigned];
    ++assigned;
  }
  if (assigned != len1) return false;

  for (int32_t i = 0; i < len3; ++i) {
    const int32_t p = ctx.ce3_slots[i];
    ce3_cls_at[p] = sel3[i];
    ce3_id_at[p] = matched_ids[len1 + i];
  }
  for (size_t s = 0; s < ctx.support_slots.size(); ++s) {
    sup_choice_at[ctx.support_slots[s]] = sup_sel[s];
  }

  // Assemble packed record.
  out_team.layout_index = ctx.layout_index;
  out_team.slot_count = prob.position_count;
  out_team.packed.fill(-1);
  int32_t total_bond = 0;
  int32_t total_cost = 0;

  for (int32_t p = 0; p < prob.position_count; ++p) {
    const auto& pos = ctx.positions[p];
    const CeFirstServant* svt = (!pos.support && !pos.variable_servant) ? &pos.servants[0] : chosen_svt[p];
    int32_t bond = 0;
    if (svt != nullptr && !pos.bond_limit) {
      bond = pos.variable_servant
                 ? chosen_score[p]
                 : exact_slot_score(pos.first, svt->self_rate + rates[svt->profile], prob.rate_cap,
                                    svt->self_value + values[svt->profile]);
    }
    int32_t slot_cost = 0;
    if (!pos.support) {
      if (svt != nullptr) slot_cost += svt->cost;
      if (!pos.free_ce1) {
        slot_cost += pos.fixed_ce1_cost;
      } else if (ce1_cls_at[p] >= 0) {
        slot_cost += prob.own_ces[ce1_cls_at[p]].cost;
      }
    }
    total_bond += bond;
    total_cost += slot_cost;

    const int32_t base = 4 + p * 10;
    out_team.packed[base + 0] = svt != nullptr ? svt->id : -1;
    out_team.packed[base + 1] = svt != nullptr ? svt->limit : 0;
    out_team.packed[base + 2] = ce1_cls_at[p];
    out_team.packed[base + 3] = ce1_id_at[p];
    out_team.packed[base + 4] = ce3_cls_at[p];
    out_team.packed[base + 5] = ce3_id_at[p];
    out_team.packed[base + 6] = sup_choice_at[p];
    out_team.packed[base + 7] = bond;
    out_team.packed[base + 8] = slot_cost;
    out_team.packed[base + 9] = pos.auto_grand ? 1 : 0;
  }

  out_team.total_bond = total_bond;
  out_team.total_cost = total_cost;
  out_team.packed[0] = ctx.layout_index;
  out_team.packed[1] = total_bond;
  out_team.packed[2] = total_cost;
  out_team.packed[3] = prob.position_count;
  return true;
}

class SharedTeamCollector {
 public:
  SharedTeamCollector(int32_t max_candidates, SolverProgressState& progress)
      : max_candidates_(std::max(1, max_candidates)), progress_(progress) {}

  void submit(const SolvedTeamRecord& team, bool force_publish = false) {
    std::lock_guard<std::mutex> lock(progress_.result_mutex);
    if (static_cast<int32_t>(teams_.size()) >= max_candidates_ && !team_score_better(team, teams_.back())) {
      return;
    }
    for (const auto& existing : teams_) {
      if (team_same_signature(existing, team)) return;
    }
    // Preserve first-seen order at equal (total_bond, total_cost), matching ce_first.dart.
    auto it = std::upper_bound(teams_.begin(), teams_.end(), team, team_score_better);
    teams_.insert(it, team);
    if (static_cast<int32_t>(teams_.size()) > max_candidates_) {
      teams_.pop_back();
    }

    const bool improved_best = !has_best_ || team.total_bond > best_.total_bond ||
                               (team.total_bond == best_.total_bond && team.total_cost > best_.total_cost);
    if (improved_best) {
      if (!has_best_) {
        progress_.first_feasible_ms.store(progress_.elapsed_ms(), std::memory_order_relaxed);
      }
      has_best_ = true;
      best_ = team;
      best_bond_.store(best_.total_bond, std::memory_order_release);
      progress_.best_bond.store(best_.total_bond, std::memory_order_release);
    }

    if (improved_best || force_publish || (progress_.elapsed_ms() - last_publish_ms_ >= 200)) {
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

  bool get_best(SolvedTeamRecord& out) {
    std::lock_guard<std::mutex> lock(progress_.result_mutex);
    if (!has_best_) return false;
    out = best_;
    return true;
  }

  int32_t worst_candidate_bond() {
    std::lock_guard<std::mutex> lock(progress_.result_mutex);
    if (static_cast<int32_t>(teams_.size()) < max_candidates_) return kImpossibleScore;
    return teams_.back().total_bond;
  }

 private:
  void publish_locked() {
    last_publish_ms_ = progress_.elapsed_ms();
    progress_.team_stride = BOND_CE_FIRST_TEAM_STRIDE;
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
    progress_.serialized_teams.resize(teams_.size() * BOND_CE_FIRST_TEAM_STRIDE);
    for (size_t i = 0; i < teams_.size(); ++i) {
      std::memcpy(progress_.serialized_teams.data() + i * BOND_CE_FIRST_TEAM_STRIDE,
                  teams_[i].packed.data(), sizeof(int32_t) * BOND_CE_FIRST_TEAM_STRIDE);
    }
    progress_.revision.fetch_add(1, std::memory_order_release);
  }

  int32_t max_candidates_;
  SolverProgressState& progress_;
  std::vector<SolvedTeamRecord> teams_;
  SolvedTeamRecord best_;
  bool has_best_ = false;
  std::atomic<int32_t> best_bond_{kImpossibleScore};
  int32_t last_publish_ms_ = -1000;
};

struct RootTask {
  int32_t layout_idx = 0;
  std::array<int32_t, kMaxPositions> support_sel{};
  int32_t first_ce1_rank = -1;  // -1 means no equip1 chosen (jump straight to equip3)
  int32_t upper = 0;
};

void add_vec(int32_t* dst, const std::vector<int32_t>& src, int32_t sign) {
  const size_t n = src.size();
  const int32_t* s = src.data();
  for (size_t i = 0; i < n; ++i) dst[i] += sign * s[i];
}

// Generate single-servant substitution neighbors around a solved team.
void generate_nearby_servants(
    const LayoutContext& ctx,
    const SolvedTeamRecord& team,
    SharedTeamCollector& collector) {
  const auto& prob = *ctx.base;
  const int32_t R = prob.profile_count;
  std::vector<int32_t> rates = prob.fixed_rates;
  std::vector<int32_t> values = prob.fixed_values;
  for (int32_t p = 0; p < prob.position_count; ++p) {
    const int32_t base = 4 + p * 10;
    const int32_t ce1_cls = team.packed[base + 2];
    const int32_t ce3_cls = team.packed[base + 4];
    const int32_t sup_idx = team.packed[base + 6];
    if (ce1_cls >= 0) {
      add_vec(rates.data(), prob.own_ces[ce1_cls].rates, 1);
      add_vec(values.data(), prob.own_ces[ce1_cls].values, 1);
    }
    if (ce3_cls >= 0) {
      add_vec(rates.data(), prob.own_ces[ce3_cls].rates, 1);
      add_vec(values.data(), prob.own_ces[ce3_cls].values, 1);
    }
    if (sup_idx >= 0) {
      add_vec(rates.data(), ctx.positions[p].support_choices[sup_idx].rates, 1);
      add_vec(values.data(), ctx.positions[p].support_choices[sup_idx].values, 1);
    }
  }

  for (int32_t p = 0; p < prob.position_count; ++p) {
    const auto& pos = ctx.positions[p];
    if (pos.support || pos.fixed_servant) continue;
    const int32_t base = 4 + p * 10;
    const int32_t cur_svt_id = team.packed[base + 0];
    const int32_t cur_limit = team.packed[base + 1];
    if (cur_svt_id < 0) continue;
    const int32_t cur_slot_bond = team.packed[base + 7];
    const int32_t cur_slot_cost = team.packed[base + 8];
    int32_t cur_svt_cost = 0;
    for (const auto& s : pos.servants) {
      if (s.id == cur_svt_id && s.limit == cur_limit) {
        cur_svt_cost = s.cost;
        break;
      }
    }

    for (const auto& svt : pos.servants) {
      if (svt.id == cur_svt_id && svt.limit == cur_limit) continue;
      bool dup = false;
      for (int32_t q = 0; q < prob.position_count; ++q) {
        if (q != p && team.packed[4 + q * 10] == svt.id) {
          dup = true;
          break;
        }
      }
      if (dup) continue;
      const int32_t new_total_cost = team.total_cost - cur_svt_cost + svt.cost;
      if (new_total_cost > prob.max_cost) continue;
      const int32_t new_bond =
          pos.bond_limit
              ? 0
              : exact_slot_score(pos.first, svt.self_rate + rates[svt.profile], prob.rate_cap,
                                 svt.self_value + values[svt.profile]);
      const int32_t new_total_bond = team.total_bond - cur_slot_bond + new_bond;
      if (new_total_bond < collector.worst_candidate_bond()) continue;

      SolvedTeamRecord neighbor = team;
      neighbor.total_bond = new_total_bond;
      neighbor.total_cost = new_total_cost;
      neighbor.packed[1] = new_total_bond;
      neighbor.packed[2] = new_total_cost;
      neighbor.packed[base + 0] = svt.id;
      neighbor.packed[base + 1] = svt.limit;
      neighbor.packed[base + 7] = new_bond;
      neighbor.packed[base + 8] = cur_slot_cost - cur_svt_cost + svt.cost;
      collector.submit(neighbor, false);
    }
  }
}

bool parse_ce_first_problem(BufferReader& reader, CeFirstProblem& prob) {
  prob.max_cost = reader.read_i32();
  prob.rate_cap = reader.read_i32();
  prob.fixed_cost = reader.read_i32();
  prob.profile_count = reader.read_i32();
  prob.position_count = reader.read_i32();
  prob.own_ce_count = reader.read_i32();
  const int32_t fixed_ident_count = reader.read_i32();
  const int32_t grand_layout_count = reader.read_i32();
  prob.num_identities = reader.read_i32();

  if (!reader.ok() || prob.position_count < 0 || prob.position_count > kMaxPositions || prob.profile_count < 0 ||
      prob.own_ce_count < 0 || prob.num_identities < 0) {
    return false;
  }

  reader.read_vec(prob.fixed_rates, prob.profile_count);
  reader.read_vec(prob.fixed_values, prob.profile_count);
  prob.fixed_ce_identities.init(prob.num_identities);
  for (int32_t i = 0; i < fixed_ident_count; ++i) {
    const int32_t bit = reader.read_i32();
    if (bit >= 0 && bit < prob.num_identities) prob.fixed_ce_identities.set(bit);
  }

  std::unordered_map<int32_t, int32_t> svt_dense_map;
  prob.positions.resize(prob.position_count);
  for (int32_t p = 0; p < prob.position_count; ++p) {
    auto& pos = prob.positions[p];
    const uint32_t flags = static_cast<uint32_t>(reader.read_i32());
    pos.support = (flags & kFlagSupport) != 0;
    pos.fixed_servant = (flags & kFlagFixedServant) != 0;
    pos.variable_servant = (flags & kFlagVariableServant) != 0;
    pos.bond_limit = (flags & kFlagBondLimit) != 0;
    pos.free_ce1 = (flags & kFlagFreeCe1) != 0;
    pos.free_ce3 = (flags & kFlagFreeCe3) != 0;
    pos.auto_grand = (flags & kFlagAutoGrand) != 0;
    pos.requires_servant = (flags & kFlagRequiresServant) != 0;
    pos.first = reader.read_i32();
    pos.fixed_ce1_cost = reader.read_i32();
    const int32_t svt_count = reader.read_i32();
    const int32_t sup_count = reader.read_i32();

    pos.servants.resize(svt_count);
    for (int32_t s = 0; s < svt_count; ++s) {
      auto& svt = pos.servants[s];
      svt.id = reader.read_i32();
      svt.limit = reader.read_i32();
      svt.cost = reader.read_i32();
      svt.profile = reader.read_i32();
      svt.self_rate = reader.read_i32();
      svt.self_value = reader.read_i32();
      svt.grand_eligible = reader.read_i32() != 0;
      auto it = svt_dense_map.find(svt.id);
      if (it == svt_dense_map.end()) {
        int32_t d = static_cast<int32_t>(svt_dense_map.size());
        svt_dense_map.emplace(svt.id, d);
        svt.dense_id = d;
      } else {
        svt.dense_id = it->second;
      }
    }
    pos.support_choices.resize(sup_count);
    for (int32_t sc = 0; sc < sup_count; ++sc) {
      reader.read_vec(pos.support_choices[sc].rates, prob.profile_count);
      reader.read_vec(pos.support_choices[sc].values, prob.profile_count);
    }
  }
  prob.num_servant_dense_ids = static_cast<int32_t>(svt_dense_map.size());

  prob.own_ces.resize(prob.own_ce_count);
  for (int32_t k = 0; k < prob.own_ce_count; ++k) {
    auto& ce = prob.own_ces[k];
    ce.cost = reader.read_i32();
    ce.repeatable = reader.read_i32() != 0;
    ce.identity_capacity = reader.read_i32();
    const int32_t id_count = reader.read_i32();
    reader.read_vec(ce.rates, prob.profile_count);
    reader.read_vec(ce.values, prob.profile_count);
    reader.read_vec(ce.sorted_ids, id_count);
    reader.read_vec(ce.dense_identities, id_count);
  }

  prob.grand_layouts.resize(grand_layout_count);
  for (int32_t l = 0; l < grand_layout_count; ++l) {
    const int32_t len = reader.read_i32();
    reader.read_vec(prob.grand_layouts[l], len);
  }

  return reader.ok();
}

}  // namespace

void run_ce_first_engine(
    BufferReader& reader,
    int32_t num_threads,
    int32_t max_evaluations,
    int32_t max_ties,
    int32_t max_candidates,
    SolverProgressState& progress) {
  CeFirstProblem prob;
  if (!parse_ce_first_problem(reader, prob)) {
    std::lock_guard<std::mutex> lock(progress.result_mutex);
    progress.error_message = "invalid CE-first binary problem buffer";
    progress.state.store(BOND_STATE_ERROR, std::memory_order_release);
    return;
  }

  // Build layout contexts (either 1 normal layout or N Grand layouts).
  std::vector<LayoutContext> layouts;
  if (prob.grand_layouts.empty()) {
    layouts.resize(1);
    layouts[0].build(prob, -1, nullptr);
  } else {
    layouts.resize(prob.grand_layouts.size());
    for (size_t i = 0; i < prob.grand_layouts.size(); ++i) {
      layouts[i].build(prob, static_cast<int32_t>(i), &prob.grand_layouts[i]);
    }
  }

  SharedTeamCollector collector(max_candidates, progress);
  const bool has_budget = max_evaluations >= 0;
  std::atomic<int64_t> eval_count{0};
  std::atomic<bool> budget_hit{false};

  auto try_consume_eval = [&]() -> bool {
    if (!has_budget) {
      progress.visited_nodes.fetch_add(1, std::memory_order_relaxed);
      return true;
    }
    int64_t cur = eval_count.load(std::memory_order_relaxed);
    while (true) {
      if (cur >= max_evaluations) {
        budget_hit.store(true, std::memory_order_release);
        return false;
      }
      if (eval_count.compare_exchange_weak(cur, cur + 1, std::memory_order_relaxed)) {
        progress.visited_nodes.fetch_add(1, std::memory_order_relaxed);
        return true;
      }
    }
  };

  // Phase 1: Quick initial feasible seed (single-threaded, < 1ms) so UI gets first team right away.
  if (prob.own_ce_count > 0 && (!has_budget || max_evaluations > 0)) {
    ThreadScratch seed_scratch;
    seed_scratch.init(prob.profile_count, prob.num_identities, prob.num_servant_dense_ids);
    for (const auto& ctx : layouts) {
      if (!ctx.feasible_basic || progress.cancelled.load(std::memory_order_relaxed)) continue;
      std::vector<int32_t> rates = prob.fixed_rates;
      std::vector<int32_t> values = prob.fixed_values;
      std::array<int32_t, kMaxPositions> sup_sel{};
      for (size_t s = 0; s < ctx.support_slots.size(); ++s) {
        const int32_t ch_idx = ctx.support_order[s][0];
        sup_sel[s] = ch_idx;
        const auto& ch = ctx.positions[ctx.support_slots[s]].support_choices[ch_idx];
        add_vec(rates.data(), ch.rates, 1);
        add_vec(values.data(), ch.values, 1);
      }
      std::vector<int32_t> counts(prob.own_ce_count, 0);
      int32_t sel3[kMaxSlots];
      int32_t len3 = 0;
      int32_t matched[kMaxSlots];
      // Greedily pick top equip3 CEs first (free cost, satisfies requiredRewards)
      for (int32_t idx : ctx.ce_order) {
        if (len3 >= static_cast<int32_t>(ctx.ce3_slots.size())) break;
        while (len3 < static_cast<int32_t>(ctx.ce3_slots.size()) && prob.own_ces[idx].can_add(counts[idx])) {
          sel3[len3] = idx;
          if (match_ce_ids(prob, sel3, len3 + 1, matched, seed_scratch)) {
            counts[idx]++;
            add_vec(rates.data(), prob.own_ces[idx].rates, 1);
            add_vec(values.data(), prob.own_ces[idx].values, 1);
            ++len3;
          } else {
            break;
          }
        }
      }
      if (len3 >= ctx.required_rewards) {
        int32_t sel1[kMaxSlots];
        int32_t len1 = 0;
        int32_t ce_cost = prob.fixed_cost;
        // Try reward-only seed first only when auto-Grand rewards are required.
        int32_t combined[kMaxSlots];
        if (ctx.required_rewards > 0 && match_ce_ids(prob, sel3, len3, matched, seed_scratch)) {
          if (try_consume_eval()) {
            SolvedTeamRecord team;
            if (evaluate_combo(ctx, rates.data(), values.data(), sel1, 0, sel3, len3, sup_sel.data(), matched, ce_cost,
                               seed_scratch, team)) {
              collector.submit(team, true);
            }
          }
        }
        // Now greedily add equip1 CEs
        for (int32_t idx : ctx.ce_order) {
          if (len1 >= static_cast<int32_t>(ctx.ce1_slots.size())) break;
          while (len1 < static_cast<int32_t>(ctx.ce1_slots.size()) && prob.own_ces[idx].can_add(counts[idx]) &&
                 ce_cost + prob.own_ces[idx].cost <= ctx.max_ce_cost) {
            sel1[len1] = idx;
            for (int32_t k = 0; k <= len1; ++k) combined[k] = sel1[k];
            for (int32_t k = 0; k < len3; ++k) combined[len1 + 1 + k] = sel3[k];
            if (match_ce_ids(prob, combined, len1 + 1 + len3, matched, seed_scratch)) {
              counts[idx]++;
              ce_cost += prob.own_ces[idx].cost;
              add_vec(rates.data(), prob.own_ces[idx].rates, 1);
              add_vec(values.data(), prob.own_ces[idx].values, 1);
              ++len1;
            } else {
              break;
            }
          }
        }
        if (len1 > 0 && (!has_budget || eval_count.load(std::memory_order_relaxed) < max_evaluations)) {
          for (int32_t k = 0; k < len1; ++k) combined[k] = sel1[k];
          for (int32_t k = 0; k < len3; ++k) combined[len1 + k] = sel3[k];
          if (match_ce_ids(prob, combined, len1 + len3, matched, seed_scratch)) {
            if (try_consume_eval()) {
              SolvedTeamRecord team;
              if (evaluate_combo(ctx, rates.data(), values.data(), sel1, len1, sel3, len3, sup_sel.data(), matched,
                                 ce_cost, seed_scratch, team)) {
                collector.submit(team, true);
              }
            }
          }
        }
      }
      if (collector.has_best()) break;
    }
  }

  // Phase 2: Build fine-grained root tasks for parallel branch-and-bound.
  std::vector<RootTask> tasks;
  {
    ThreadScratch prep_scratch;
    prep_scratch.init(prob.profile_count, prob.num_identities, prob.num_servant_dense_ids);
    std::vector<int32_t> rates = prob.fixed_rates;
    std::vector<int32_t> values = prob.fixed_values;
    std::vector<int32_t> counts(prob.own_ce_count, 0);

    for (size_t li = 0; li < layouts.size(); ++li) {
      const auto& ctx = layouts[li];
      if (!ctx.feasible_basic) continue;
      std::array<int32_t, kMaxPositions> sup_sel{};

      auto gen_support = [&](auto&& self, int32_t s_idx) -> void {
        if (progress.cancelled.load(std::memory_order_relaxed)) return;
        const int32_t up = compute_prefix_upper(ctx, rates.data(), values.data(), counts.data(), prob.fixed_cost,
                                                static_cast<int32_t>(ctx.ce1_slots.size()),
                                                static_cast<int32_t>(ctx.ce3_slots.size()), s_idx, 0, 0, prep_scratch);
        if (collector.has_best() && up < collector.best_bond()) return;

        if (s_idx == static_cast<int32_t>(ctx.support_slots.size())) {
          // Split on first equip1 choice in heuristic order, then -1 (0 equip1 CEs) last.
          if (!ctx.ce1_slots.empty()) {
            for (int32_t rank = 0; rank < prob.own_ce_count; ++rank) {
              const int32_t ce_idx = ctx.ce_order[rank];
              const auto& ce = prob.own_ces[ce_idx];
              if (!ce.can_add(0) || prob.fixed_cost + ce.cost > ctx.max_ce_cost) continue;
              counts[ce_idx] = 1;
              add_vec(rates.data(), ce.rates, 1);
              add_vec(values.data(), ce.values, 1);
              const int32_t child_up = compute_prefix_upper(
                  ctx, rates.data(), values.data(), counts.data(), prob.fixed_cost + ce.cost,
                  static_cast<int32_t>(ctx.ce1_slots.size()) - 1, static_cast<int32_t>(ctx.ce3_slots.size()),
                  static_cast<int32_t>(ctx.support_slots.size()), rank, 0, prep_scratch);
              add_vec(rates.data(), ce.rates, -1);
              add_vec(values.data(), ce.values, -1);
              counts[ce_idx] = 0;
              if (!collector.has_best() || child_up >= collector.best_bond()) {
                tasks.push_back(RootTask{static_cast<int32_t>(li), sup_sel, rank, child_up});
              }
            }
          }
          const int32_t zero_ce1_up = compute_prefix_upper(
              ctx, rates.data(), values.data(), counts.data(), prob.fixed_cost, 0,
              static_cast<int32_t>(ctx.ce3_slots.size()), static_cast<int32_t>(ctx.support_slots.size()), 0, 0,
              prep_scratch);
          if (!collector.has_best() || zero_ce1_up >= collector.best_bond()) {
            tasks.push_back(RootTask{static_cast<int32_t>(li), sup_sel, -1, zero_ce1_up});
          }
          return;
        }

        const auto& choices = ctx.positions[ctx.support_slots[s_idx]].support_choices;
        for (int32_t ch_idx : ctx.support_order[s_idx]) {
          sup_sel[s_idx] = ch_idx;
          add_vec(rates.data(), choices[ch_idx].rates, 1);
          add_vec(values.data(), choices[ch_idx].values, 1);
          self(self, s_idx + 1);
          add_vec(rates.data(), choices[ch_idx].rates, -1);
          add_vec(values.data(), choices[ch_idx].values, -1);
        }
      };

      gen_support(gen_support, 0);
    }
  }

  // Keep tasks in heuristic (layout, support_order, ce_order) order so strong CEs
  // tighten global_best_bond immediately instead of letting low-cost weak CEs with
  // looser remaining-cost upper bounds run first.

  // Phase 3: Parallel Branch-and-Bound Proof.
  int32_t hw = static_cast<int32_t>(std::thread::hardware_concurrency());
  if (hw <= 0) hw = 4;
  int32_t workers = num_threads > 0 ? num_threads : std::min(hw, 8);
  if (has_budget && max_evaluations <= 1000) workers = 1;
  workers = std::max(1, std::min<int32_t>(workers, static_cast<int32_t>(tasks.size())));

  std::atomic<size_t> next_task{0};

  auto worker_fn = [&](bool collecting_mode, std::atomic<int32_t>* supp_budget) {
    ThreadScratch scratch;
    scratch.init(prob.profile_count, prob.num_identities, prob.num_servant_dense_ids);
    std::vector<int32_t> rates(prob.profile_count);
    std::vector<int32_t> values(prob.profile_count);
    std::vector<int32_t> counts(prob.own_ce_count, 0);
    int32_t sel1[kMaxSlots], sel3[kMaxSlots], combined[kMaxSlots], matched[kMaxSlots];

    while (true) {
      if (progress.cancelled.load(std::memory_order_relaxed) || (!collecting_mode && budget_hit.load(std::memory_order_relaxed))) {
        break;
      }
      if (collecting_mode && supp_budget->load(std::memory_order_relaxed) <= 0) break;

      const size_t t_idx = next_task.fetch_add(1, std::memory_order_relaxed);
      if (t_idx >= tasks.size()) break;
      const auto& task = tasks[t_idx];
      const auto& ctx = layouts[task.layout_idx];

      if (!collecting_mode) {
        if (collector.has_best() && task.upper <= collector.best_bond()) continue;
      } else {
        if (task.upper < collector.worst_candidate_bond()) continue;
      }

      // Initialize prefix from task.
      std::copy(prob.fixed_rates.begin(), prob.fixed_rates.end(), rates.begin());
      std::copy(prob.fixed_values.begin(), prob.fixed_values.end(), values.begin());
      std::fill(counts.begin(), counts.end(), 0);
      for (size_t s = 0; s < ctx.support_slots.size(); ++s) {
        const auto& ch = ctx.positions[ctx.support_slots[s]].support_choices[task.support_sel[s]];
        add_vec(rates.data(), ch.rates, 1);
        add_vec(values.data(), ch.values, 1);
      }

      int32_t len1 = 0, len3 = 0;
      int32_t cost = prob.fixed_cost;
      const int32_t S = static_cast<int32_t>(ctx.support_slots.size());
      const int32_t slots1_total = static_cast<int32_t>(ctx.ce1_slots.size());
      const int32_t slots3_total = static_cast<int32_t>(ctx.ce3_slots.size());

      auto should_prune = [&](int32_t up) -> bool {
        if (progress.cancelled.load(std::memory_order_relaxed)) return true;
        if (collecting_mode) {
          if (supp_budget->load(std::memory_order_relaxed) <= 0) return true;
          return up < collector.worst_candidate_bond();
        }
        if (budget_hit.load(std::memory_order_relaxed)) return true;
        return collector.has_best() && up <= collector.best_bond();
      };

      auto dfs_third = [&](auto&& self, int32_t start_rank) -> void {
        if (progress.cancelled.load(std::memory_order_relaxed)) return;
        for (int32_t k = 0; k < len1; ++k) combined[k] = sel1[k];
        for (int32_t k = 0; k < len3; ++k) combined[len1 + k] = sel3[k];
        if (!match_ce_ids(prob, combined, len1 + len3, matched, scratch)) return;

        const int32_t up = compute_prefix_upper(ctx, rates.data(), values.data(), counts.data(), cost, 0,
                                                slots3_total - len3, S, 0, start_rank, scratch);
        if (should_prune(up)) return;

        if (len3 < slots3_total) {
          for (int32_t rank = start_rank; rank < prob.own_ce_count; ++rank) {
            const int32_t ce_idx = ctx.ce_order[rank];
            const auto& ce = prob.own_ces[ce_idx];
            if (!ce.can_add(counts[ce_idx])) continue;
            counts[ce_idx]++;
            sel3[len3++] = ce_idx;
            add_vec(rates.data(), ce.rates, 1);
            add_vec(values.data(), ce.values, 1);
            self(self, rank);
            add_vec(rates.data(), ce.rates, -1);
            add_vec(values.data(), ce.values, -1);
            --len3;
            counts[ce_idx]--;
            if (progress.cancelled.load(std::memory_order_relaxed)) return;
            if (!collecting_mode && budget_hit.load(std::memory_order_relaxed)) return;
            if (collecting_mode && supp_budget->load(std::memory_order_relaxed) <= 0) return;
          }
        }

        if (len3 < ctx.required_rewards) return;
        const int32_t leaf_up = compute_prefix_upper(ctx, rates.data(), values.data(), counts.data(), cost, 0, 0, S, 0,
                                                     0, scratch);
        if (should_prune(leaf_up)) return;

        if (collecting_mode) {
          if (supp_budget->fetch_sub(1, std::memory_order_relaxed) <= 0) return;
          progress.visited_nodes.fetch_add(1, std::memory_order_relaxed);
        } else {
          if (!try_consume_eval()) return;
        }

        // Re-match combined since recursion overwrote matched[].
        for (int32_t k = 0; k < len1; ++k) combined[k] = sel1[k];
        for (int32_t k = 0; k < len3; ++k) combined[len1 + k] = sel3[k];
        if (!match_ce_ids(prob, combined, len1 + len3, matched, scratch)) return;

        SolvedTeamRecord team;
        if (evaluate_combo(ctx, rates.data(), values.data(), sel1, len1, sel3, len3, task.support_sel.data(), matched,
                           cost, scratch, team)) {
          collector.submit(team, false);
        }
      };

      auto dfs_first = [&](auto&& self, int32_t start_rank) -> void {
        if (progress.cancelled.load(std::memory_order_relaxed)) return;
        if (!match_ce_ids(prob, sel1, len1, matched, scratch)) return;
        const int32_t up = compute_prefix_upper(ctx, rates.data(), values.data(), counts.data(), cost,
                                                slots1_total - len1, slots3_total, S, start_rank, 0, scratch);
        if (should_prune(up)) return;

        if (len1 < slots1_total) {
          for (int32_t rank = start_rank; rank < prob.own_ce_count; ++rank) {
            const int32_t ce_idx = ctx.ce_order[rank];
            const auto& ce = prob.own_ces[ce_idx];
            if (!ce.can_add(counts[ce_idx]) || cost + ce.cost > ctx.max_ce_cost) continue;
            counts[ce_idx]++;
            sel1[len1++] = ce_idx;
            cost += ce.cost;
            add_vec(rates.data(), ce.rates, 1);
            add_vec(values.data(), ce.values, 1);
            self(self, rank);
            add_vec(rates.data(), ce.rates, -1);
            add_vec(values.data(), ce.values, -1);
            cost -= ce.cost;
            --len1;
            counts[ce_idx]--;
            if (progress.cancelled.load(std::memory_order_relaxed)) return;
            if (!collecting_mode && budget_hit.load(std::memory_order_relaxed)) return;
            if (collecting_mode && supp_budget->load(std::memory_order_relaxed) <= 0) return;
          }
        }
        dfs_third(dfs_third, 0);
      };

      if (task.first_ce1_rank < 0) {
        dfs_third(dfs_third, 0);
      } else {
        const int32_t ce_idx = ctx.ce_order[task.first_ce1_rank];
        const auto& ce = prob.own_ces[ce_idx];
        counts[ce_idx] = 1;
        sel1[len1++] = ce_idx;
        cost += ce.cost;
        add_vec(rates.data(), ce.rates, 1);
        add_vec(values.data(), ce.values, 1);
        dfs_first(dfs_first, task.first_ce1_rank);
      }
    }
  };

  if (workers <= 1) {
    worker_fn(false, nullptr);
  } else {
    std::vector<std::thread> pool;
    pool.reserve(workers);
    for (int32_t w = 0; w < workers; ++w) {
      pool.emplace_back(worker_fn, false, nullptr);
    }
    for (auto& t : pool) t.join();
  }

  const bool cancelled = progress.cancelled.load(std::memory_order_acquire);
  const bool proven = !cancelled && !budget_hit.load(std::memory_order_acquire);

  if (proven) {
    collector.publish_snapshot(true);

    // Phase 4: Post-proof candidate enrichment (nearby servants + bounded supplementary search).
    SolvedTeamRecord best_team;
    if (collector.get_best(best_team) && !progress.cancelled.load(std::memory_order_relaxed)) {
      const int32_t l_idx = best_team.layout_index < 0 ? 0 : best_team.layout_index;
      if (l_idx >= 0 && l_idx < static_cast<int32_t>(layouts.size())) {
        generate_nearby_servants(layouts[l_idx], best_team, collector);
      }
      if (!has_budget && max_candidates > 1 && (prob.own_ce_count > 0 || tasks.size() > 1)) {
        std::atomic<int32_t> supp_budget{(max_ties + max_candidates) * 4};
        next_task.store(0, std::memory_order_relaxed);
        if (workers <= 1) {
          worker_fn(true, &supp_budget);
        } else {
          std::vector<std::thread> pool;
          pool.reserve(workers);
          for (int32_t w = 0; w < workers; ++w) {
            pool.emplace_back(worker_fn, true, &supp_budget);
          }
          for (auto& t : pool) t.join();
        }
      }
    }
    collector.publish_snapshot(true);
  } else {
    collector.publish_snapshot(false);
  }

  progress.state.store(cancelled ? BOND_STATE_CANCELLED : BOND_STATE_COMPLETED, std::memory_order_release);
  progress.revision.fetch_add(1, std::memory_order_release);
}

}  // namespace bond_solver
