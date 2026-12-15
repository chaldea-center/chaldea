#ifndef BOND_SOLVER_C_API_H_
#define BOND_SOLVER_C_API_H_

#include <stdint.h>

#if defined(_WIN32)
#define BOND_API __declspec(dllexport)
#else
#define BOND_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Binary protocol constants.
#define BOND_PROTO_MAGIC 0x424F4E44  // "BOND"
#define BOND_PROTO_VERSION 1
#define BOND_MODE_CE_FIRST 0
#define BOND_MODE_GENERAL 1

// Handle states reported in out_header[0].
#define BOND_STATE_RUNNING 0
#define BOND_STATE_COMPLETED 1
#define BOND_STATE_CANCELLED 2
#define BOND_STATE_ERROR 3

// out_header layout (at least 10 int32_t entries):
// [0] state (BOND_STATE_*)
// [1] proven_optimal (0 or 1)
// [2] visited_nodes (low 32-bit, clamped to INT32_MAX if overflow)
// [3] elapsed_ms
// [4] first_feasible_ms (-1 if none)
// [5] best_bond (-1 if none)
// [6] revision (monotonically increasing when teams/proof/state updates)
// [7] candidate_count (number of serialized teams written to out_teams_buf)
// [8] tie_count (number of tie teams at the front of candidates)
// [9] all_ties_collected (0 or 1)
#define BOND_OUT_HEADER_LEN 10

// Serialized solved team stride (int32_t count):
// Mode 0 (CE-first):
//   [0] layout_index (-1 if non-grand)
//   [1] total_bond
//   [2] total_cost
//   [3] slot_count (1..6)
//   For p = 0..5 (6 slots * 10 ints = 60 ints):
//     [4 + p*10 + 0] servant_id (-1 if none)
//     [4 + p*10 + 1] servant_limit
//     [4 + p*10 + 2] ce1_class_idx (-1 if none/fixed)
//     [4 + p*10 + 3] ce1_id (-1 if none)
//     [4 + p*10 + 4] ce3_class_idx (-1 if none/fixed)
//     [4 + p*10 + 5] ce3_id (-1 if none)
//     [4 + p*10 + 6] support_choice_idx (-1 if not support)
//     [4 + p*10 + 7] slot_bond
//     [4 + p*10 + 8] slot_cost
//     [4 + p*10 + 9] enable_grand (0 or 1)
// Total stride = 64 int32_t per team.
#define BOND_CE_FIRST_TEAM_STRIDE 64

// Mode 1 (General):
//   [0] problem_index (0 for single, or grand layout problem index)
//   [1] total_bond
//   [2] total_cost
//   [3] slot_count (1..6)
//   For p = 0..5 (6 slots * 6 ints = 36 ints):
//     [4 + p*6 + 0] item_index
//     [4 + p*6 + 1] servant_id (-1 if none)
//     [4 + p*6 + 2] ce1_id (-1 if none)
//     [4 + p*6 + 3] ce3_id (-1 if none)
//     [4 + p*6 + 4] slot_bond
//     [4 + p*6 + 5] slot_cost
// Total stride = 40 int32_t per team.
#define BOND_GENERAL_TEAM_STRIDE 40

typedef struct BondSolverHandle BondSolverHandle;

BOND_API BondSolverHandle* bond_solver_start(
    const int32_t* problem_buf,
    int32_t buf_len,
    int32_t num_threads,
    int32_t max_evaluations,
    int32_t max_ties,
    int32_t max_candidates);

BOND_API void bond_solver_cancel(BondSolverHandle* handle);

BOND_API int32_t bond_solver_poll(
    BondSolverHandle* handle,
    int32_t last_seen_revision,
    int32_t* out_header,
    int32_t header_cap,
    int32_t* out_teams_buf,
    int32_t out_teams_cap);

BOND_API int32_t bond_solver_solve_sync(
    const int32_t* problem_buf,
    int32_t buf_len,
    int32_t num_threads,
    int32_t max_evaluations,
    int32_t max_ties,
    int32_t max_candidates,
    int32_t* out_header,
    int32_t header_cap,
    int32_t* out_teams_buf,
    int32_t out_teams_cap);

BOND_API void bond_solver_destroy(BondSolverHandle* handle);

#ifdef __cplusplus
}
#endif

#endif  // BOND_SOLVER_C_API_H_
