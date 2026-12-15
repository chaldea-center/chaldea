#include "bond_solver_c_api.h"
#include "bond_solver_common.h"

#include <exception>
#include <memory>
#include <thread>
#include <vector>

struct BondSolverHandle {
  std::vector<int32_t> problem_copy;
  bond_solver::SolverProgressState progress;
  std::thread runner;
};

namespace {

void execute_problem(
    const int32_t* buf,
    int32_t len,
    int32_t num_threads,
    int32_t max_evaluations,
    int32_t max_ties,
    int32_t max_candidates,
    bond_solver::SolverProgressState& progress) {
  try {
    bond_solver::BufferReader reader(buf, len);
    const int32_t magic = reader.read_i32();
    const int32_t version = reader.read_i32();
    const int32_t mode = reader.read_i32();
    if (!reader.ok() || magic != BOND_PROTO_MAGIC || version != BOND_PROTO_VERSION) {
      std::lock_guard<std::mutex> lock(progress.result_mutex);
      progress.error_message = "invalid bond solver protocol header";
      progress.state.store(BOND_STATE_ERROR, std::memory_order_release);
      progress.revision.fetch_add(1, std::memory_order_release);
      return;
    }

    if (mode == BOND_MODE_CE_FIRST) {
      bond_solver::run_ce_first_engine(reader, num_threads, max_evaluations, max_ties, max_candidates, progress);
    } else if (mode == BOND_MODE_GENERAL) {
      bond_solver::run_general_engine(reader, num_threads, max_evaluations, max_ties, max_candidates, progress);
    } else {
      std::lock_guard<std::mutex> lock(progress.result_mutex);
      progress.error_message = "unknown bond solver mode";
      progress.state.store(BOND_STATE_ERROR, std::memory_order_release);
      progress.revision.fetch_add(1, std::memory_order_release);
    }
  } catch (const std::exception& e) {
    std::lock_guard<std::mutex> lock(progress.result_mutex);
    progress.error_message = e.what();
    progress.state.store(BOND_STATE_ERROR, std::memory_order_release);
    progress.revision.fetch_add(1, std::memory_order_release);
  } catch (...) {
    std::lock_guard<std::mutex> lock(progress.result_mutex);
    progress.error_message = "unknown native solver exception";
    progress.state.store(BOND_STATE_ERROR, std::memory_order_release);
    progress.revision.fetch_add(1, std::memory_order_release);
  }
}

int32_t write_poll_output(
    bond_solver::SolverProgressState& progress,
    int32_t last_seen_revision,
    int32_t* out_header,
    int32_t header_cap,
    int32_t* out_teams_buf,
    int32_t out_teams_cap) {
  if (out_header == nullptr || header_cap < BOND_OUT_HEADER_LEN) return -1;

  const int32_t cur_rev = progress.revision.load(std::memory_order_acquire);
  const int32_t st = progress.state.load(std::memory_order_acquire);
  const int64_t visited = progress.visited_nodes.load(std::memory_order_relaxed);

  out_header[0] = st;
  out_header[1] = progress.proven_optimal.load(std::memory_order_acquire);
  out_header[2] = visited > INT32_MAX ? INT32_MAX : static_cast<int32_t>(visited);
  out_header[3] = progress.elapsed_ms();
  out_header[4] = progress.first_feasible_ms.load(std::memory_order_relaxed);
  out_header[5] = progress.best_bond.load(std::memory_order_acquire);
  out_header[6] = cur_rev;
  out_header[7] = 0;
  out_header[8] = 0;
  out_header[9] = progress.all_ties_collected.load(std::memory_order_relaxed);

  if (cur_rev == last_seen_revision && st == BOND_STATE_RUNNING) {
    return 0;  // No new teams to copy
  }

  std::lock_guard<std::mutex> lock(progress.result_mutex);
  const int32_t stride = progress.team_stride;
  const int32_t avail_teams = progress.candidate_count;
  const int32_t max_fit = (out_teams_buf != nullptr && stride > 0) ? (out_teams_cap / stride) : 0;
  const int32_t copy_teams = std::min(avail_teams, max_fit);
  out_header[7] = copy_teams;
  out_header[8] = std::min(progress.tie_count, copy_teams);
  if (copy_teams > 0) {
    std::memcpy(out_teams_buf, progress.serialized_teams.data(),
                static_cast<size_t>(copy_teams) * static_cast<size_t>(stride) * sizeof(int32_t));
  }
  return copy_teams;
}

}  // namespace

extern "C" {

BOND_API BondSolverHandle* bond_solver_start(
    const int32_t* problem_buf,
    int32_t buf_len,
    int32_t num_threads,
    int32_t max_evaluations,
    int32_t max_ties,
    int32_t max_candidates) {
  if (problem_buf == nullptr || buf_len <= 0) return nullptr;
  auto* handle = new (std::nothrow) BondSolverHandle();
  if (handle == nullptr) return nullptr;
  handle->problem_copy.assign(problem_buf, problem_buf + buf_len);
  handle->progress.start_time = std::chrono::steady_clock::now();
  handle->runner = std::thread([handle, num_threads, max_evaluations, max_ties, max_candidates]() {
    execute_problem(handle->problem_copy.data(), static_cast<int32_t>(handle->problem_copy.size()), num_threads,
                    max_evaluations, max_ties, max_candidates, handle->progress);
  });
  return handle;
}

BOND_API void bond_solver_cancel(BondSolverHandle* handle) {
  if (handle == nullptr) return;
  handle->progress.cancelled.store(true, std::memory_order_release);
}

BOND_API int32_t bond_solver_poll(
    BondSolverHandle* handle,
    int32_t last_seen_revision,
    int32_t* out_header,
    int32_t header_cap,
    int32_t* out_teams_buf,
    int32_t out_teams_cap) {
  if (handle == nullptr) return -1;
  return write_poll_output(handle->progress, last_seen_revision, out_header, header_cap, out_teams_buf, out_teams_cap);
}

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
    int32_t out_teams_cap) {
  if (problem_buf == nullptr || buf_len <= 0) return -1;
  bond_solver::SolverProgressState progress;
  progress.start_time = std::chrono::steady_clock::now();
  execute_problem(problem_buf, buf_len, num_threads, max_evaluations, max_ties, max_candidates, progress);
  return write_poll_output(progress, -1, out_header, header_cap, out_teams_buf, out_teams_cap);
}

BOND_API void bond_solver_destroy(BondSolverHandle* handle) {
  if (handle == nullptr) return;
  handle->progress.cancelled.store(true, std::memory_order_release);
  if (handle->runner.joinable()) handle->runner.join();
  delete handle;
}

}  // extern "C"
