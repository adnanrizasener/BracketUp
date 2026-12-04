import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bracketup/app/theme/app_theme.dart';
import 'package:bracketup/features/competition/presentation/competition_screen.dart';
import 'package:bracketup/features/competition/presentation/preview_session.dart';
import 'package:bracketup/shared/widgets/app_card.dart';
import 'package:bracketup/shared/widgets/app_scaffold.dart';

void main() {
  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('Season Tracker standings fit a ${width.toInt()}px screen', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = PreviewSession.demo();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 800),
              textScaler: const TextScaler.linear(1.3),
            ),
            child: CompetitionScreen(
              session: session,
              competition: session.competitions.first,
              initialTab: 2,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final table = find.byType(AppTable);
      expect(
        find.descendant(of: table, matching: find.byType(Scrollable)),
        findsNothing,
      );
      final card = tester.getRect(
        find.ancestor(of: find.byType(Table), matching: find.byType(AppCard)),
      );
      final grid = tester.getRect(find.byType(Table));
      // The table spans the card's content width (12px padding each side).
      expect(grid.width, moreOrLessEquals(card.width - 24, epsilon: 2));
      for (final header in ['# Player', 'P', 'W', 'D', 'PPM']) {
        final rect = tester.getRect(
          find.descendant(of: table, matching: find.text(header)),
        );
        expect(rect.left, greaterThanOrEqualTo(grid.left), reason: header);
        expect(rect.right, lessThanOrEqualTo(grid.right), reason: header);
        expect(rect.right, lessThanOrEqualTo(width), reason: header);
      }
    });
  }

  testWidgets('AppTable truncates long names instead of overflowing', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: AppTable(
              headers: ['# Player', 'P', 'W', 'D', 'PPM'],
              rows: [
                [
                  '1 Bartholomew Alexander Montgomery',
                  '120',
                  '99',
                  '10',
                  '2.33',
                ],
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('2.33')).right, lessThanOrEqualTo(240));
    expect(tester.getRect(find.byType(Table)).right, lessThanOrEqualTo(240));
  });
}
