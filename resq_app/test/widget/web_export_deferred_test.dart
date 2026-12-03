import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resq_link/features/admin/screens/reports_export_screen.dart';

void main() {
  testWidgets('unsupported PDF and packet exports are clearly deferred', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ReportsExportScreen()));

    expect(find.text('Daily Incident Summary PDF (deferred)'), findsOneWidget);
    expect(
      find.text('Mesh Network Packet Audit Log (deferred)'),
      findsOneWidget,
    );

    for (final title in [
      'Daily Incident Summary PDF (deferred)',
      'Mesh Network Packet Audit Log (deferred)',
    ]) {
      final tile = tester.widget<ListTile>(
        find.ancestor(of: find.text(title), matching: find.byType(ListTile)),
      );
      expect((tile.trailing as IconButton).onPressed, isNull);
    }
  });
}
