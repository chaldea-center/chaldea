import 'package:chaldea/app/modules/servant/servant.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

class BondOverviewPage extends StatefulWidget {
  const BondOverviewPage({super.key});

  @override
  State<BondOverviewPage> createState() => _BondOverviewPageState();
}

enum _BondSort {
  level,
  points,
  next;

  String get label => switch (this) {
    level => '${S.current.bond} Lv.',
    points => S.current.info_bond_points,
    next => SvtCompare.bondNext.showName,
  };
}

class _BondOverviewPageState extends State<BondOverviewPage> {
  _BondSort _sort = .next;
  bool _descending = false;

  // The import report also has a bond CE tab, level statistics and CSV export.
  // Those can be added here if needed; this page currently reads only servant statuses.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(S.current.info_bond_points),
        actions: [
          PopupMenuButton<_BondSort>(
            tooltip: S.current.filter_sort,
            initialValue: _sort,
            onSelected: (sort) => setState(() {
              _sort = sort;
              _descending = sort != _BondSort.next;
            }),
            itemBuilder: (_) => [
              for (final sort in _BondSort.values) PopupMenuItem(value: sort, child: Text(sort.label)),
            ],
            icon: const Icon(Icons.sort),
          ),
          IconButton(
            tooltip: S.current.filter_sort,
            icon: Icon(_descending ? Icons.arrow_downward : Icons.arrow_upward),
            onPressed: () => setState(() => _descending = !_descending),
          ),
        ],
      ),
      body: db.onUserData((context, _) => _buildList(context)),
    );
  }

  Widget _buildList(BuildContext context) {
    final rows = [
      for (final (no, status) in db.curUser.servants.items)
        if (status.favorite)
          if (db.gameData.servantsWithDup[no] case final Servant svt)
            (svt: svt, status: status, next: status.bondNext(svt)),
    ];
    if (rows.isEmpty) return Center(child: Text(S.current.empty_hint));

    rows.sort((a, b) {
      final (aValue, bValue) = switch (_sort) {
        .level => (a.status.bond, b.status.bond),
        .points => (a.status.bondValue, b.status.bondValue),
        .next => (a.next, b.next),
      };
      if ((aValue == null) != (bValue == null)) return aValue == null ? 1 : -1;
      final order = (aValue ?? 0).compareTo(bValue ?? 0);
      if (order != 0) return _descending ? -order : order;
      return SvtFilterData.compare(a.svt, b.svt, keys: [SvtCompare.collectionNo], reversed: [false]);
    });

    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, _) => kDefaultDivider,
      itemBuilder: (context, index) {
        final (:svt, :status, :next) = rows[index];
        void openPlan() => svt.routeTo(
          child: ServantDetailPage(svt: svt, initialTab: SvtTab.plan),
        );
        return ListTile(
          leading: svt.iconBuilder(context: context, width: 42, onTap: openPlan),
          title: Text(svt.lAscName.l, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            'Lv.${status.bond}/${status.cur.bondLimit} · ${status.bondValue.formatSep()}\n'
            '${_BondSort.next.label} ${next?.formatSep() ?? '-'}',
          ),
          isThreeLine: true,
          onTap: openPlan,
        );
      },
    );
  }
}
