import 'dart:typed_data';

import 'native_bridge_stub.dart' if (dart.library.ffi) 'native_bridge_ffi.dart' as impl;

const int kBondProtoMagic = 0x424F4E44;
const int kBondProtoVersion = 1;
const int kBondModeCeFirst = 0;
const int kBondModeGeneral = 1;

const int kBondStateRunning = 0;
const int kBondStateCompleted = 1;
const int kBondStateCancelled = 2;
const int kBondStateError = 3;

const int kBondOutHeaderLen = 10;
const int kBondCeFirstTeamStride = 64;
const int kBondGeneralTeamStride = 40;

class NativePollResult {
  final int state;
  final bool provenOptimal;
  final int visitedNodes;
  final int elapsedMs;
  final int? firstFeasibleMs;
  final int? bestBond;
  final int revision;
  final int candidateCount;
  final int tieCount;
  final bool allTiesCollected;
  final Int32List? teamsBuffer;

  const NativePollResult({
    required this.state,
    required this.provenOptimal,
    required this.visitedNodes,
    required this.elapsedMs,
    required this.firstFeasibleMs,
    required this.bestBond,
    required this.revision,
    required this.candidateCount,
    required this.tieCount,
    required this.allTiesCollected,
    required this.teamsBuffer,
  });

  bool get isRunning => state == kBondStateRunning;
  bool get isCompleted => state == kBondStateCompleted;
  bool get isCancelled => state == kBondStateCancelled;
  bool get isError => state == kBondStateError;
}

abstract interface class NativeBondSession {
  NativePollResult poll(int lastSeenRevision);
  void cancel();
  void dispose();
}

bool get isNativeBondSolverAvailable => impl.isNativeBondSolverAvailable;

NativePollResult? runNativeBondSolverSync(
  Int32List problemBuf, {
  int numThreads = 0,
  int maxEvaluations = -1,
  int maxTies = 20,
  int maxCandidates = 100,
  required int teamStride,
}) => impl.runNativeBondSolverSync(
  problemBuf,
  numThreads: numThreads,
  maxEvaluations: maxEvaluations,
  maxTies: maxTies,
  maxCandidates: maxCandidates,
  teamStride: teamStride,
);

NativeBondSession? startNativeBondSolver(
  Int32List problemBuf, {
  int numThreads = 0,
  int maxEvaluations = -1,
  int maxTies = 20,
  int maxCandidates = 100,
  required int teamStride,
}) => impl.startNativeBondSolver(
  problemBuf,
  numThreads: numThreads,
  maxEvaluations: maxEvaluations,
  maxTies: maxTies,
  maxCandidates: maxCandidates,
  teamStride: teamStride,
);
