import 'dart:typed_data';

import 'native_bridge.dart';

bool get isNativeBondSolverAvailable => false;

NativePollResult? runNativeBondSolverSync(
  Int32List problemBuf, {
  int numThreads = 0,
  int maxEvaluations = -1,
  int maxTies = 20,
  int maxCandidates = 100,
  required int teamStride,
}) => null;

NativeBondSession? startNativeBondSolver(
  Int32List problemBuf, {
  int numThreads = 0,
  int maxEvaluations = -1,
  int maxTies = 20,
  int maxCandidates = 100,
  required int teamStride,
}) => null;
