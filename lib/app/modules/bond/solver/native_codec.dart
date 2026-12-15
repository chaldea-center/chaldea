part of 'solver.dart';

/// Binary encoder/decoder between Dart solver problems and the C++17 native engine.
final class _NativeBondCodec {
  static Int32List encodeCeFirst(
    _CeFirstProblem problem, {
    List<List<int>> grandLayouts = const [],
    Set<int> grandEligibleIds = const {},
  }) {
    final buf = <int>[];
    buf
      ..add(kBondProtoMagic)
      ..add(kBondProtoVersion)
      ..add(kBondModeCeFirst);

    // Map all restricted CE identities to compact 0..M-1 indices.
    final identToDense = <int, int>{};
    int denseIdent(int rawIdent) => identToDense.putIfAbsent(rawIdent, () => identToDense.length);

    final fixedDense = <int>[for (final ident in problem.fixedCeIdentities) denseIdent(ident)];
    final ceDenseIds = <List<int>>[];
    for (final ce in problem.ownCes) {
      if (ce.repeatable) {
        ceDenseIds.add(List<int>.filled(ce.sortedIds.length, -1));
      } else {
        ceDenseIds.add([for (final id in ce.sortedIds) denseIdent(ce.identityOf(id))]);
      }
    }

    final profileCount = problem.fixedRates.length;
    buf
      ..add(problem.maxCost)
      ..add(problem.rateCap)
      ..add(problem.fixedCost)
      ..add(profileCount)
      ..add(problem.positions.length)
      ..add(problem.ownCes.length)
      ..add(fixedDense.length)
      ..add(grandLayouts.length)
      ..add(identToDense.length);

    buf.addAll(problem.fixedRates);
    buf.addAll(problem.fixedValues);
    buf.addAll(fixedDense);

    for (final pos in problem.positions) {
      int flags = 0;
      if (pos.support) flags |= 1 << 0;
      if (pos.fixedServant) flags |= 1 << 1;
      if (pos.variableServant) flags |= 1 << 2;
      if (pos.bondLimit) flags |= 1 << 3;
      if (pos.freeCe1) flags |= 1 << 4;
      if (pos.freeCe3) flags |= 1 << 5;
      if (pos.autoGrand) flags |= 1 << 6;
      if (pos.requiresServant) flags |= 1 << 7;
      buf
        ..add(flags)
        ..add(pos.first)
        ..add(pos.fixedCe1Cost)
        ..add(pos.servants.length)
        ..add(pos.supportChoices.length);

      for (final svt in pos.servants) {
        buf
          ..add(svt.id)
          ..add(svt.limit)
          ..add(svt.cost)
          ..add(svt.profile)
          ..add(svt.selfRate)
          ..add(svt.selfValue)
          ..add(grandEligibleIds.contains(svt.id) ? 1 : 0);
      }
      for (final sc in pos.supportChoices) {
        buf.addAll(sc.rates);
        buf.addAll(sc.values);
      }
    }

    for (var k = 0; k < problem.ownCes.length; k++) {
      final ce = problem.ownCes[k];
      buf
        ..add(ce.cost)
        ..add(ce.repeatable ? 1 : 0)
        ..add(ce.identityCapacity)
        ..add(ce.sortedIds.length);
      buf.addAll(ce.rates);
      buf.addAll(ce.values);
      buf.addAll(ce.sortedIds);
      buf.addAll(ceDenseIds[k]);
    }

    for (final layout in grandLayouts) {
      buf.add(layout.length);
      buf.addAll(layout);
    }

    return Int32List.fromList(buf);
  }

  static _ConcreteBondSearchResult decodeCeFirstResult(_CeFirstProblem problem, NativePollResult poll) {
    final teams = <BondSolvedTeam>[];
    final raw = poll.teamsBuffer;
    if (raw != null && poll.candidateCount > 0) {
      for (var t = 0; t < poll.candidateCount; t++) {
        final offset = t * kBondCeFirstTeamStride;
        final totalBond = raw[offset + 1];
        final totalCost = raw[offset + 2];
        final slotCount = raw[offset + 3];
        final slots = <BondSolvedSlot>[];
        for (var p = 0; p < slotCount; p++) {
          final pos = problem.positions[p];
          final base = offset + 4 + p * 10;
          final svtId = raw[base + 0] < 0 ? null : raw[base + 0];
          final svtLimit = svtId == null ? null : raw[base + 1];
          final ce1ClsIdx = raw[base + 2];
          final ce1Id = raw[base + 3];
          final ce3ClsIdx = raw[base + 4];
          final ce3Id = raw[base + 5];
          final supIdx = raw[base + 6];
          final slotBond = raw[base + 7];
          final slotCost = raw[base + 8];
          final enableGrand = raw[base + 9] != 0;

          final supChoice = supIdx >= 0 ? pos.supportChoices[supIdx] : null;
          BondSolvedCe? ce1 = pos.fixedCe1;
          Map<int, bool> ce1Variants = pos.fixedCe1 != null ? {pos.fixedCe1!.id: pos.fixedCe1!.limitBreak} : const {};
          if (ce1 == null && ce1ClsIdx >= 0 && ce1Id >= 0) {
            final cls = problem.ownCes[ce1ClsIdx];
            ce1 = BondSolvedCe(ce1Id, cls.limits[ce1Id]!);
            ce1Variants = cls.limits;
          } else if (ce1 == null && supChoice != null) {
            ce1 = supChoice.ce;
            ce1Variants = supChoice.candidates;
          }

          BondSolvedCe? ce3 = pos.fixedCe3;
          Map<int, bool> ce3Variants = pos.fixedCe3 != null ? {pos.fixedCe3!.id: pos.fixedCe3!.limitBreak} : const {};
          if (ce3 == null && ce3ClsIdx >= 0 && ce3Id >= 0) {
            final cls = problem.ownCes[ce3ClsIdx];
            ce3 = BondSolvedCe(ce3Id, cls.limits[ce3Id]!);
            ce3Variants = cls.limits;
          } else if (ce3 == null && supChoice != null) {
            ce3 = supChoice.ce3;
            ce3Variants = supChoice.ce3Candidates;
          }

          slots.add(
            BondSolvedSlot(
              position: p,
              servantId: svtId,
              limitCount: svtLimit,
              equip1: ce1,
              equip3: ce3,
              isSupport: pos.support,
              fixedServant: pos.fixedServant,
              enableGrand: enableGrand,
              fixedEquip1: pos.fixedCe1 != null,
              fixedEquip3: pos.fixedCe3 != null,
              bond: slotBond,
              cost: slotCost,
              servantCandidates: svtId == null ? const [] : [svtId],
              equip1Candidates: ce1 == null ? const [] : [ce1.id],
              equip3Candidates: ce3 == null ? const [] : [ce3.id],
              servantVariants: svtId == null ? const {} : {svtId: svtLimit ?? 4},
              equip1Variants: ce1Variants,
              equip3Variants: ce3Variants,
            ),
          );
        }
        teams.add(BondSolvedTeam(totalBond, totalCost, slots));
      }
    }
    final best = teams.isEmpty ? null : teams.first;
    final ties = best == null
        ? const <BondSolvedTeam>[]
        : teams.take(poll.tieCount > 0 ? poll.tieCount : 1).where((e) => e.totalBond == best.totalBond).toList();
    return _ConcreteBondSearchResult(
      best,
      ties,
      teams,
      const [],
      poll.provenOptimal,
      poll.visitedNodes,
      null,
      poll.firstFeasibleMs,
    );
  }

  static Int32List encodeGeneralProblems(List<BondSearchProblem> problems) {
    final buf = <int>[];
    buf
      ..add(kBondProtoMagic)
      ..add(kBondProtoVersion)
      ..add(kBondModeGeneral)
      ..add(problems.length);

    for (final prob in problems) {
      final svtDense = <int, int>{};
      final ceDense = <int, int>{};
      int dSvt(int id) => svtDense.putIfAbsent(id, () => svtDense.length);
      int dCe(int id) => ceDense.putIfAbsent(prob.ownedCeIdentities[id] ?? id, () => ceDense.length);

      // Pre-scan to get total dense counts.
      for (final pos in prob.positions) {
        for (final item in pos.items) {
          for (final id in item.servantIds) {
            dSvt(id);
          }
          for (final dim in item.ownedCeIds) {
            for (final id in dim) {
              dCe(id);
            }
          }
        }
      }

      buf
        ..add(prob.baseBond)
        ..add(prob.rateCap)
        ..add(prob.maxCost)
        ..add(prob.receiverProfileCount)
        ..add(prob.positions.length)
        ..add(prob.servantClassCapacities.length)
        ..add(prob.ownedCeClassCapacities.length)
        ..add(svtDense.length)
        ..add(ceDense.length);

      buf.addAll(prob.servantClassCapacities);
      buf.addAll(prob.ownedCeClassCapacities);

      for (final pos in prob.positions) {
        buf
          ..add(pos.frontlineRate)
          ..add(pos.symmetryGroup ?? -1)
          ..add(pos.items.length);
        for (var i = 0; i < pos.items.length; i++) {
          final item = pos.items[i];
          buf
            ..add(i)
            ..add(item.cost)
            ..add(item.receiverProfile ?? -1)
            ..add(item.selfRate)
            ..add(item.selfValue)
            ..add(item.servantClassIndex ?? -1)
            ..add(item.symmetryOrder)
            ..add(item.wearCount);
          buf.addAll(item.teamRates);
          buf.addAll(item.teamValues);
          final sortedSvt = item.servantIds.toList()..sort();
          buf.add(sortedSvt.length);
          buf.addAll(sortedSvt);
          for (final id in sortedSvt) {
            buf.add(dSvt(id));
          }
          buf.add(item.ownedCeClassIndices.length);
          buf.addAll(item.ownedCeClassIndices);
          buf.add(item.ownedCeIds.length);
          for (final dim in item.ownedCeIds) {
            final sortedDim = dim.toList()..sort();
            buf.add(sortedDim.length);
            buf.addAll(sortedDim);
            for (final id in sortedDim) {
              buf.add(dCe(id));
            }
          }
        }
      }
    }

    return Int32List.fromList(buf);
  }

  static BondSearchResult decodeGeneralSingleResult(BondSearchProblem problem, NativePollResult poll) {
    final witnesses = <BondSearchWitness>[];
    final raw = poll.teamsBuffer;
    if (raw != null && poll.candidateCount > 0) {
      for (var t = 0; t < poll.candidateCount; t++) {
        final offset = t * kBondGeneralTeamStride;
        final totalBond = raw[offset + 1];
        final totalCost = raw[offset + 2];
        final slotCount = raw[offset + 3];
        final items = <BondSearchItem>[];
        final svtIds = <int?>[];
        final ceIds = <List<int>>[];
        final slotBonds = <int>[];
        for (var p = 0; p < slotCount; p++) {
          final base = offset + 4 + p * 6;
          final itemIdx = raw[base + 0];
          final svtId = raw[base + 1] < 0 ? null : raw[base + 1];
          final c1 = raw[base + 2];
          final c3 = raw[base + 3];
          final bond = raw[base + 4];
          final item = problem.positions[p].items[itemIdx];
          items.add(item);
          svtIds.add(svtId);
          ceIds.add([if (c1 >= 0) c1, if (c3 >= 0) c3]);
          slotBonds.add(bond);
        }
        witnesses.add(
          BondSearchWitness(
            totalBond: totalBond,
            totalCost: totalCost,
            slotBonds: slotBonds,
            items: items,
            servantIds: svtIds,
            ownedCeIds: ceIds,
          ),
        );
      }
    }
    final best = witnesses.isEmpty ? null : witnesses.first;
    final ties = best == null
        ? const <BondSearchWitness>[]
        : witnesses.where((w) => w.totalBond == best.totalBond).toList();
    return BondSearchResult(
      best: best,
      ties: ties,
      candidates: witnesses,
      tieGroupCounts: const [],
      provenOptimal: poll.provenOptimal,
      allTiesCollected: poll.allTiesCollected,
      visitedNodes: poll.visitedNodes,
      firstFeasibleMilliseconds: poll.firstFeasibleMs,
    );
  }

  static _ConcreteBondSearchResult decodeGeneralMultiResult(
    List<BondSearchProblem> problems,
    ({int equip1, int equip3}) fixedEquips,
    NativePollResult poll,
  ) {
    final teams = <BondSolvedTeam>[];
    final raw = poll.teamsBuffer;
    if (raw != null && poll.candidateCount > 0) {
      for (var t = 0; t < poll.candidateCount; t++) {
        final offset = t * kBondGeneralTeamStride;
        final probIdx = raw[offset + 0];
        final totalBond = raw[offset + 1];
        final totalCost = raw[offset + 2];
        final slotCount = raw[offset + 3];
        final prob = problems[probIdx];
        final items = <BondSearchItem>[];
        final svtIds = <int?>[];
        final ceIds = <List<int>>[];
        final slotBonds = <int>[];
        for (var p = 0; p < slotCount; p++) {
          final base = offset + 4 + p * 6;
          final itemIdx = raw[base + 0];
          final svtId = raw[base + 1] < 0 ? null : raw[base + 1];
          final c1 = raw[base + 2];
          final c3 = raw[base + 3];
          final bond = raw[base + 4];
          items.add(prob.positions[p].items[itemIdx]);
          svtIds.add(svtId);
          ceIds.add([if (c1 >= 0) c1, if (c3 >= 0) c3]);
          slotBonds.add(bond);
        }
        final witness = BondSearchWitness(
          totalBond: totalBond,
          totalCost: totalCost,
          slotBonds: slotBonds,
          items: items,
          servantIds: svtIds,
          ownedCeIds: ceIds,
        );
        teams.add(FormationBondSolver._expandWitness(witness, fixedEquips));
      }
    }
    final best = teams.isEmpty ? null : teams.first;
    final ties = best == null ? const <BondSolvedTeam>[] : teams.where((e) => e.totalBond == best.totalBond).toList();
    return _ConcreteBondSearchResult(
      best,
      ties,
      teams,
      const [],
      poll.provenOptimal,
      poll.visitedNodes,
      null,
      poll.firstFeasibleMs,
    );
  }
}
