import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/js_engine/js_engine.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/utils/task_observer.dart';
import 'package:chaldea/utils/utils.dart';

export 'package:chaldea/packages/js_engine/js_engine.dart' show JsEngineLoadException;

enum _EngineState { uninitialized, initializing, ready, failed, disposed }

abstract class _LPSolver {
  final String _initTask;
  final JsEngine _engine = JsEngine();
  _EngineState _state = _EngineState.uninitialized;
  Future<void>? _initialization;
  JsEngineLoadException? _loadError;

  _LPSolver(this._initTask);

  /// Starts initialization once and records its outcome for [requireEngine].
  Future<void> ensureEngine() {
    if (_state == _EngineState.disposed) return Future<void>.value();
    final initialization = _initialization;
    if (initialization != null) return initialization;
    _state = _EngineState.initializing;
    return _initialization = Future<void>.microtask(_initializeEngine);
  }

  Future<void> _initializeEngine() async {
    if (_state == _EngineState.disposed) return;
    String? script;
    try {
      await TaskObserver.wall(_initTask, () async {
        _engine.init();
        for (final path in const ['res/js/glpk.min.js', 'res/js/glpk_solver.js']) {
          script = path;
          final source = await rootBundle.loadString(path);
          if (_state == _EngineState.disposed) return;
          await _engine.eval(source, name: '<$path>');
          if (_state == _EngineState.disposed) return;
        }
      });
      if (_state != _EngineState.disposed) _state = _EngineState.ready;
    } catch (error, stackTrace) {
      if (_state == _EngineState.disposed) return;
      _loadError = JsEngineLoadException(cause: error, stackTrace: stackTrace, script: script);
      _state = _EngineState.failed;
      _disposeEngine();
      if (!logger.isClosed()) {
        logger.e('GLPK initialization failed in ${script ?? 'the JavaScript runtime'}', error, stackTrace);
      }
    }
  }

  /// Waits for preloading and surfaces the stored failure at the point of use.
  Future<void> requireEngine() async {
    await ensureEngine();
    if (_state == _EngineState.ready) return;
    if (_state == _EngineState.failed) {
      final error = _loadError!;
      Error.throwWithStackTrace(error, error.stackTrace);
    }
    throw StateError('GLPK engine is ${_state.name}');
  }

  Future<String?> _evalSolver(String command) {
    if (_state != _EngineState.ready) throw StateError('GLPK engine is ${_state.name}');
    return _engine.eval(command, name: 'solver_caller');
  }

  void dispose() {
    if (_state == _EngineState.disposed) return;
    _state = _EngineState.disposed;
    _disposeEngine();
  }

  void _disposeEngine() {
    try {
      _engine.dispose();
    } catch (error, stackTrace) {
      if (!logger.isClosed()) logger.e('GLPK engine disposal failed', error, stackTrace);
    }
  }
}

class BaseLPSolver extends _LPSolver {
  BaseLPSolver() : super('solver.basic.init');

  Future<Map<int, num>> callSolver(BasicLPParams params) async {
    return TaskObserver.wall('solver.basic.solve', () => _callSolver(params));
  }

  Future<Map<int, num>> _callSolver(BasicLPParams params) async {
    await requireEngine();
    TaskObserver.sync('solver.basic.prepare', params.removeInvalidCells);
    if (params.bVec.isEmpty || params.cVec.isEmpty) {
      throw ArgumentError(S.current.glpk_error_no_valid_target);
    }
    final command = TaskObserver.sync('solver.basic.encode', () => '''glpk_solver(`${jsonEncode(params)}`)''');
    final resultString = await _evalSolver(command);
    logger.i('result: $resultString');
    return TaskObserver.sync(
      'solver.basic.result',
      () => Map<String, num>.from(jsonDecode(resultString!)).map((key, value) => MapEntry(int.parse(key), value)),
    );
  }
}

class FreeLPSolver extends _LPSolver {
  FreeLPSolver() : super('solver.free.init');

  /// two part: glpk linear programming +(then) efficiency sort
  Future<LPSolution> calculate({required FreeLPParams params}) async {
    return TaskObserver.wall('solver.free.solve', () => _calculate(params: params));
  }

  Future<LPSolution> _calculate({required FreeLPParams params}) async {
    // if use integer GLPK (simplex then intopt),
    // it may run out of time and memory, then crash.
    // so only use simplex here
    print('=========solving========\nparams=${json.encode(params)}');
    LPSolution solution = LPSolution(originalItems: List.of(params.rows));

    params = FreeLPParams.from(params);
    final data = params.sheet.copy();
    data.itemIds.addAll([Items.bondPointId, Items.expPointId]);
    data.matrix.add(data.bonds.map((e) => e.toDouble()).toList());
    data.matrix.add(data.exps.map((e) => e.toDouble()).toList());
    TaskObserver.sync('solver.free.prepare', () => _preProcess(data: data, params: params));
    if (params.rows.isEmpty) {
      logger.d(
        'after pre processing, params has no valid rows.\n'
        'params=${json.encode(params)}',
      );
      EasyLoading.showToast('Invalid inputs');
      return solution;
    }
    if (Maths.max(params.weights, 0.0) <= 0) {
      logger.d(
        'after pre processing, params has no positive weights.\n'
        'params=${json.encode(params)}',
      );
      EasyLoading.showToast('At least one weight > 0');
      return solution;
    }
    await requireEngine();
    try {
      BasicLPParams glpkParams = BasicLPParams();
      glpkParams.colNames = data.questIds;
      glpkParams.rowNames = data.itemIds;
      glpkParams.bVec = data.itemIds.map((e) => params.getPlanItemCount(e, 0)).toList();
      glpkParams.cVec = params.costMinimize ? data.apCosts : List.filled(data.apCosts.length, 1, growable: true);
      glpkParams.integer = false;
      final matrix = data.matrix.map((e) => e.toList()).toList();
      for (int i = 0; i < data.itemIds.length; i++) {
        final itemId = data.itemIds[i];
        final bonus = params.getPlanItemBonus(itemId);
        if (bonus > 0) {
          matrix[i] = matrix[i].map((e) => e * (1 + bonus / 100)).toList();
        }
      }
      glpkParams.matA = matrix;
      final _debugParams = FreeLPParams.from(params)
        ..planItemCounts.clear()
        ..planItemWeights.clear();
      logger.i('glpk params: ${jsonEncode(_debugParams)}');
      final command = TaskObserver.sync('solver.free.encode', () => '''glpk_solver(`${jsonEncode(glpkParams)}`)''');
      final resultString = await _evalSolver(command);
      logger.i('result: $resultString');

      Map<String, num> result = Map.from(jsonDecode(resultString ?? '{}'));
      solution.params = params;
      solution.totalNum = 0;
      solution.totalCost = 0;
      result.forEach((questKey, countFloat) {
        final questId = int.parse(questKey);
        int count = countFloat.ceil();
        int col = data.questIds.indexOf(questId);
        assert(col >= 0);
        solution.totalNum = solution.totalNum! + count;
        solution.totalCost = solution.totalCost! + count * data.apCosts[col];
        Map<int, double> details = {};
        for (int itemId in params.rows) {
          int row = data.itemIds.indexOf(itemId);
          if (row < 0) {
            continue;
          }
          if (data.matrix[row][col] > 0) {
            details[itemId] = matrix[row][col] * count;
          }
        }
        solution.countVars.add(LPVariable<int>(name: questId, value: count, cost: data.apCosts[col], detail: details));
      });
      solution.sortCountVars();
      //
      TaskObserver.sync('solver.free.efficiency', () => _solveEfficiency(solution, params, data));
    } catch (e, s) {
      logger.e('Execute GLPK solver failed', e, s);
      EasyLoading.showToast('Execute GLPK solver failed:\n$e');
      if (kDebugMode) {
        rethrow;
      }
    }
    print('=========solving finished=========');
    return solution;
  }

  void _solveEfficiency(LPSolution solution, FreeLPParams params, DropRateSheet data) {
    Map<int, double> objectiveWeights = params.objectiveWeights;
    objectiveWeights.removeWhere((key, value) => value <= 0);

    for (int col = 0; col < data.questIds.length; col++) {
      if (col >= data.questIds.length) continue;
      int questId = data.questIds[col];
      Map<int, double> dropWeights = {};
      for (int row = 0; row < data.itemIds.length; row++) {
        int itemId = data.itemIds[row];
        if (objectiveWeights.keys.contains(itemId) && data.matrix[row][col] > 0) {
          dropWeights[itemId] =
              (params.useAP20 ? 20 / data.apCosts[col] : 1) *
              data.matrix[row][col] *
              objectiveWeights[itemId]! *
              (1 + params.getPlanItemBonus(itemId) / 100);
          sortDict<int, double>(
            dropWeights,
            compare: (a, b) => a.value.compareTo(b.value),
            reversed: true,
            inPlace: true,
          );
        }
      }
      if (dropWeights.isNotEmpty) {
        solution.weightVars.add(LPVariable<double>(name: questId, detail: dropWeights, value: 0, cost: 0));
      }
    }
    solution.sortWeightVars();
  }
}

/// [data] and [params] must be copied instances. Modify them **in-place** here
DropRateSheet _preProcess({required DropRateSheet data, required FreeLPParams params}) {
  print('pre processing GLPK data and params...');
  // inside pre processing, use [params.objective] not [items] and [counts]
  final objective = params.objectiveCounts;

  // free quests for different server
  final wars = Map.of(db.gameData.mainStories);
  wars.removeWhere((key, value) => !value.quests.any((q) => q.isMainStoryFree));
  final progressWar = wars[params.progress];
  final int progressWarOpenAt = Maths.min(progressWar?.quests.map((e) => e.openedAt).toList() ?? [], 0);
  List<int> cols = data.questIds.where((questId) {
    if (progressWar == null) return true;
    final quest = db.gameData.quests[questId];
    final warId = quest?.warId;
    // some error that db not loaded || fit progress
    if (warId == null || warId <= params.progress) return true;
    if (db.gameData.wars[warId]?.isGrandBoardWar == true) {
      return params.progress > 405 || params.progress <= 0;
    }
    // Ordeal Call free quests opened at diffferent time
    if (warId == WarId.ordealCall && progressWarOpenAt > 0 && quest != null) {
      // return quest.openedAt <= progressWarOpenAt;
    }
    // chaldea gate quests
    return warId >= 1000;
  }).toList();
  // only append extra columns having drop data in gpk matrix
  for (final col in params.extraCols) {
    if (data.questIds.contains(col)) cols.add(col);
  }

  // remove quests in blacklist
  for (final col in params.blacklist) {
    data.removeCol(col);
  }

  // remove unused quests
  // create a new list since iterator will change the original values
  for (final col in List.of(data.questIds)) {
    if (!cols.contains(col)) {
      data.removeCol(col);
    }
  }

  // now filtrate data's rows/cols
  Set<int> removeCols = {}; // not fit minCost
  // at least one quest for every item, higher priority than removeRows
  Set<int> retainCols = {};
  Set<int> removeRows = {}; // no quest's drop contains the item.

  // traverse originData rather new data
  // remove unused rows
  objective.removeWhere((key, value) {
    int row = data.itemIds.indexOf(key);
    if (row < 0 || value <= 0 || data.matrix[row].every((e) => e <= 0)) {
      removeRows.add(key);
      return true;
    }
    return false;
  });
  for (final row in List.of(data.itemIds)) {
    if (!objective.containsKey(row)) data.removeRow(row);
  }

  // remove cols don't contain any objective rows
  for (int col = 0; col < data.questIds.length; col++) {
    double apRateSum = Maths.sum(
      objective.keys.map((rowName) {
        return data.matrix[data.itemIds.indexOf(rowName)][col];
      }),
    );
    if (apRateSum == 0) {
      // this col don't contain any objective rows
      removeCols.add(data.questIds[col]);
    }
  }

  // remove quests: ap<minCost
  for (int i = 0; i < data.questIds.length; i++) {
    if (data.apCosts[i] < params.minCost) removeCols.add(data.questIds[i]);
  }

  for (int itemId in objective.keys) {
    int row = data.itemIds.indexOf(itemId);
    int minApRateCol = -1;
    double minAPRateVal = double.infinity;
    for (int j = 0; j < data.questIds.length; j++) {
      double v = data.matrix[row][j];
      if (v > 0) v = data.apCosts[j] / v;
      if (!removeCols.contains(data.questIds[j]) && v > 0) {
        if (v < minAPRateVal) {
          // record min col
          minApRateCol = j;
          minAPRateVal = v;
        }
      }
    }
    if (minApRateCol < 0) {
      // no column(cost>minCost) contains rowName
      // then retain the column with max drop rate/min ap rate
      int retainCol = data.matrix[row].indexOf(Maths.max(data.matrix[row]));
      if (retainCol < 0) {
        removeRows.add(itemId);
      } else {
        retainCols.add(data.questIds[retainCol]);
      }
    } else {
      retainCols.add(data.questIds[minApRateCol]);
    }
  }

  // remove rows/cols above
  params.rows.removeWhere((rowName) => removeRows.contains(rowName) || !objective.containsKey(rowName));
  for (final element in removeRows) {
    data.removeRow(element);
  }
  for (final element in removeCols) {
    if (!retainCols.contains(element)) data.removeCol(element);
  }

  // no rows (glpk will raise error), need to check in caller
  if (objective.isEmpty) logger.d('no valid objRows');
  if (!params.apHalfDailyQuest.isNone || params.apHalfOrdealCall) {
    for (int index = 0; index < data.questIds.length; index++) {
      final quest = db.gameData.quests[data.questIds[index]];
      if (!params.apHalfDailyQuest.isNone && quest?.warId == WarId.daily) {
        data.apCosts[index] = params.apHalfDailyQuest.calcAp(data.apCosts[index]);
      }
      if (params.apHalfOrdealCall && quest?.warId == WarId.ordealCall) {
        data.apCosts[index] ~/= 2;
      }
    }
  }

  logger.t(
    'processed data: ${data.itemIds.length} rows,'
    ' ${data.questIds.length} columns',
  );
  // print(const JsonEncoder.withIndent('  ').convert(params));
  return data;
}
