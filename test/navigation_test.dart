import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yui/main.dart';
import 'package:yui/store.dart';

void main() {
  testWidgets(
    'Calendar tools are in the drawer and history is scoped to work',
    (tester) async {
      final store = YuiStore(sqlite3.openInMemory());
      addTearDown(store.close);
      final opened = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('yui/device'), (
            c,
          ) async {
            if (c.method == 'openService') opened.add(c.arguments['service']);
            return null;
          });
      await tester.pumpWidget(MaterialApp(home: Desk(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('Nhập ảnh lịch'), findsNothing);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Điều chỉnh lịch'));
      await tester.pumpAndSettle();
      expect(find.text('Nhập ảnh lịch'), findsOneWidget);
      expect(find.text('Lịch sử'), findsNothing);
      expect(find.text('Ca làm'), findsNothing);
      Navigator.of(tester.element(find.byType(Drawer))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Công việc'));
      await tester.pumpAndSettle();
      expect(find.text('Mô phỏng tin tài xế'), findsOneWidget);
      await tester.tap(find.text('Mở Quo'));
      await tester.tap(find.text('Mở Google Chat'));
      expect(opened, ['quo', 'chat']);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.text('Lịch sử'), findsOneWidget);
      expect(find.text('Ca làm'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
