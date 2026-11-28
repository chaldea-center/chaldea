import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chaldea/widgets/material.dart';

void main() {
  testWidgets('distinguishes capped, empty, and partial level progress', (tester) async {
    Future<LinearProgressIndicator> build({required int elapsed, int total = 300, bool? atLimit}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LevelProgressBar(elapsed: elapsed, total: total, atLimit: atLimit),
          ),
        ),
      );
      return tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    }

    final capped = await build(elapsed: 0, atLimit: true);
    expect((capped.value, capped.color), (1.0, Colors.green));

    final unlocked = await build(elapsed: 0, atLimit: false);
    expect((unlocked.value, unlocked.backgroundColor, unlocked.stopIndicatorRadius), (0.0, Colors.amber, 0.0));

    final inProgress = await build(elapsed: 100, atLimit: false);
    final trackColor = Theme.of(tester.element(find.byType(LevelProgressBar))).colorScheme.surfaceContainerHighest;
    expect((inProgress.value, inProgress.color, inProgress.backgroundColor), (1 / 3, Colors.blue, trackColor));

    final inferredCap = await build(elapsed: 300);
    expect((inferredCap.value, inferredCap.color), (1.0, Colors.green));

    final inferredEmpty = await build(elapsed: 0, total: 0);
    expect((inferredEmpty.value, inferredEmpty.backgroundColor), (0.0, Colors.amber));
  });

  testWidgets('applies padding around the indicator and keeps its minimum height', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LevelProgressBar(
            elapsed: 1,
            total: 2,
            atLimit: false,
            minHeight: 4,
            padding: EdgeInsets.fromLTRB(16, 2, 8, 3),
          ),
        ),
      ),
    );

    final bar = tester.getRect(find.byType(LevelProgressBar));
    final indicator = tester.getRect(find.byType(LinearProgressIndicator));
    expect(bar.left + 16, indicator.left);
    expect(bar.top + 2, indicator.top);
    expect(bar.right - 8, indicator.right);
    expect(bar.bottom - 3, indicator.bottom);
    expect(indicator.height, 4);
  });
}
