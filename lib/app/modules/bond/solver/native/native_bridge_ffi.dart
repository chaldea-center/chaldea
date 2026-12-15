import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native_bridge.dart';

const String _kAssetId = 'package:chaldea/bond_solver_native';

@Native<Pointer<Void> Function(Pointer<Int32>, Int32, Int32, Int32, Int32, Int32)>(
  symbol: 'bond_solver_start',
  assetId: _kAssetId,
)
external Pointer<Void> _bondSolverStart(
  Pointer<Int32> problemBuf,
  int bufLen,
  int numThreads,
  int maxEvaluations,
  int maxTies,
  int maxCandidates,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'bond_solver_cancel', assetId: _kAssetId)
external void _bondSolverCancel(Pointer<Void> handle);

@Native<Int32 Function(Pointer<Void>, Int32, Pointer<Int32>, Int32, Pointer<Int32>, Int32)>(
  symbol: 'bond_solver_poll',
  assetId: _kAssetId,
)
external int _bondSolverPoll(
  Pointer<Void> handle,
  int lastSeenRevision,
  Pointer<Int32> outHeader,
  int headerCap,
  Pointer<Int32> outTeamsBuf,
  int outTeamsCap,
);

@Native<
  Int32 Function(Pointer<Int32>, Int32, Int32, Int32, Int32, Int32, Pointer<Int32>, Int32, Pointer<Int32>, Int32)
>(symbol: 'bond_solver_solve_sync', assetId: _kAssetId)
external int _bondSolverSolveSync(
  Pointer<Int32> problemBuf,
  int bufLen,
  int numThreads,
  int maxEvaluations,
  int maxTies,
  int maxCandidates,
  Pointer<Int32> outHeader,
  int headerCap,
  Pointer<Int32> outTeamsBuf,
  int outTeamsCap,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'bond_solver_destroy', assetId: _kAssetId)
external void _bondSolverDestroy(Pointer<Void> handle);

bool? _available;

bool get isNativeBondSolverAvailable {
  if (_available != null) return _available!;
  try {
    // Calling cancel(nullptr) is a safe no-op that verifies symbol resolution.
    _bondSolverCancel(nullptr);
    _available = true;
  } catch (_) {
    _available = false;
  }
  return _available!;
}

NativePollResult _readPollResult(Pointer<Int32> headerPtr, Pointer<Int32> teamsPtr, int teamStride, int copiedTeams) {
  final state = headerPtr[0];
  final proven = headerPtr[1] != 0;
  final visited = headerPtr[2];
  final elapsedMs = headerPtr[3];
  final firstFeasibleMs = headerPtr[4] < 0 ? null : headerPtr[4];
  final bestBond = headerPtr[5] < 0 ? null : headerPtr[5];
  final revision = headerPtr[6];
  final candidateCount = headerPtr[7];
  final tieCount = headerPtr[8];
  final allTies = headerPtr[9] != 0;
  Int32List? teamsCopy;
  if (copiedTeams > 0) {
    final len = copiedTeams * teamStride;
    teamsCopy = Int32List(len)..setAll(0, teamsPtr.asTypedList(len));
  }
  return NativePollResult(
    state: state,
    provenOptimal: proven,
    visitedNodes: visited,
    elapsedMs: elapsedMs,
    firstFeasibleMs: firstFeasibleMs,
    bestBond: bestBond,
    revision: revision,
    candidateCount: candidateCount,
    tieCount: tieCount,
    allTiesCollected: allTies,
    teamsBuffer: teamsCopy,
  );
}

NativePollResult? runNativeBondSolverSync(
  Int32List problemBuf, {
  int numThreads = 0,
  int maxEvaluations = -1,
  int maxTies = 20,
  int maxCandidates = 100,
  required int teamStride,
}) {
  if (!isNativeBondSolverAvailable) return null;
  final teamsCap = (maxCandidates < 1 ? 1 : maxCandidates) * teamStride;
  final probPtr = calloc<Int32>(problemBuf.length);
  final headerPtr = calloc<Int32>(kBondOutHeaderLen);
  final teamsPtr = calloc<Int32>(teamsCap);
  try {
    probPtr.asTypedList(problemBuf.length).setAll(0, problemBuf);
    final copied = _bondSolverSolveSync(
      probPtr,
      problemBuf.length,
      numThreads,
      maxEvaluations,
      maxTies,
      maxCandidates,
      headerPtr,
      kBondOutHeaderLen,
      teamsPtr,
      teamsCap,
    );
    if (copied < 0) return null;
    return _readPollResult(headerPtr, teamsPtr, teamStride, copied);
  } finally {
    calloc.free(probPtr);
    calloc.free(headerPtr);
    calloc.free(teamsPtr);
  }
}

class _FfiNativeBondSession implements NativeBondSession {
  Pointer<Void> _handle;
  final int _teamStride;
  final int _teamsCap;
  final Pointer<Int32> _headerPtr;
  final Pointer<Int32> _teamsPtr;
  bool _disposed = false;

  _FfiNativeBondSession(this._handle, this._teamStride, this._teamsCap)
    : _headerPtr = calloc<Int32>(kBondOutHeaderLen),
      _teamsPtr = calloc<Int32>(_teamsCap);

  @override
  NativePollResult poll(int lastSeenRevision) {
    if (_disposed || _handle == nullptr) {
      return const NativePollResult(
        state: kBondStateCancelled,
        provenOptimal: false,
        visitedNodes: 0,
        elapsedMs: 0,
        firstFeasibleMs: null,
        bestBond: null,
        revision: 0,
        candidateCount: 0,
        tieCount: 0,
        allTiesCollected: false,
        teamsBuffer: null,
      );
    }
    final copied = _bondSolverPoll(_handle, lastSeenRevision, _headerPtr, kBondOutHeaderLen, _teamsPtr, _teamsCap);
    return _readPollResult(_headerPtr, _teamsPtr, _teamStride, copied < 0 ? 0 : copied);
  }

  @override
  void cancel() {
    if (!_disposed && _handle != nullptr) {
      _bondSolverCancel(_handle);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_handle != nullptr) {
      _bondSolverDestroy(_handle);
      _handle = nullptr;
    }
    calloc.free(_headerPtr);
    calloc.free(_teamsPtr);
  }
}

NativeBondSession? startNativeBondSolver(
  Int32List problemBuf, {
  int numThreads = 0,
  int maxEvaluations = -1,
  int maxTies = 20,
  int maxCandidates = 100,
  required int teamStride,
}) {
  if (!isNativeBondSolverAvailable) return null;
  final probPtr = calloc<Int32>(problemBuf.length);
  try {
    probPtr.asTypedList(problemBuf.length).setAll(0, problemBuf);
    final handle = _bondSolverStart(probPtr, problemBuf.length, numThreads, maxEvaluations, maxTies, maxCandidates);
    if (handle == nullptr) return null;
    final teamsCap = (maxCandidates < 1 ? 1 : maxCandidates) * teamStride;
    return _FfiNativeBondSession(handle, teamStride, teamsCap);
  } finally {
    calloc.free(probPtr);
  }
}
