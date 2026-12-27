import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yui/main.dart';
import 'package:yui/store.dart';

void main() {
  late YuiStore store;
  setUp(() {
    store = YuiStore(sqlite3.openInMemory());
    addTearDown(store.close);
  });

  testWidgets('Android previews need a deliberate choice and confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool allowed = false;
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('yui/device'), (
          call,
        ) async {
          calls.add(call.method);
          if (call.method == 'workPreviews' && allowed) {
            expect(call.arguments['source'], 'Google Chat');
            return [
              {'title': 'Team A', 'body': 'Test', 'posted_ms': 1735689600123},
            ];
          }
          return null;
        });
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      // The desk shows a continuous progress bar behind modal dialogs.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    await tester.pumpWidget(MaterialApp(home: Desk(store: store)));
    await tester.pumpAndSettle();
    await tap('Công việc');
    await tap('Nhập tin nhắn');
    expect(calls, isNot(contains('workPreviews')));
    await tap('Chọn thông báo Android');
    await tap('Dán thủ công');
    expect(calls, isNot(contains('notificationAccess')));
    await tap('Tạo vụ');
    expect(store.state(null)['messages'], isEmpty);
    await tap('Hủy');
    await tap('Nhập tin nhắn');
    await tap('Google Chat');
    allowed = true;
    await tap('Chọn thông báo Android');
    await tap('Team A');
    expect(find.text('Test'), findsOneWidget);
    expect(store.state(null)['cases'], isEmpty);
    expect(store.state(null)['messages'], isEmpty);
    await tester.enterText(find.byType(TextField).first, 'Alex');
    await tester.enterText(find.byType(TextField).last, 'Tin đã duyệt');
    await tap('Tạo vụ');
    final saved = store.state(null);
    final driverCase = saved['cases'].single;
    final message = saved['messages'].single;
    expect(driverCase['driver'], 'Alex');
    expect(message['cid'], driverCase['id']);
    expect(message['body'], 'Tin đã duyệt');
    expect(message['source'], 'Google Chat');
    expect(
      DateTime.parse(message['received']).millisecondsSinceEpoch,
      1735689600123,
    );
    expect(find.text('Đã tạo vụ từ Google Chat.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Ten open carryovers stay folded and closed cases stay in their day',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('yui/device'),
            (call) async => call.method == 'zone' ? 'UTC' : null,
          );

      final now = DateTime.now().toUtc();
      final yesterday = now.subtract(const Duration(days: 1));
      void addCase(String driver, DateTime received, {bool closed = false}) {
        final record = store.importMessage({
          'source': 'Quo',
          'driver': driver,
          'body': closed ? 'Completed' : 'Flat tire',
          'posted_ms': received.millisecondsSinceEpoch,
        });
        if (closed) {
          store.review(record['id']);
          store.track(record['id'], 'Đã xử lý');
        }
      }

      for (var n = 0; n < 10; n++) {
        addCase('Tài xế $n', yesterday);
      }
      addCase('Sam', yesterday, closed: true);
      addCase('Jane', now, closed: true);

      await tester.pumpWidget(MaterialApp(home: Desk(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Công việc'));
      await tester.pumpAndSettle();
      expect(find.text('10+'), findsOneWidget);
      expect(find.text('Jane'), findsOneWidget);
      expect(find.text('Tài xế 0'), findsNothing);
      await tester.tap(find.text('Vụ còn từ ca trước'));
      await tester.pumpAndSettle();
      expect(find.text('Tài xế 0'), findsOneWidget);
      expect(find.text('Sam'), findsNothing);

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      if (now.day == 1) {
        await tester.tap(find.byIcon(Icons.chevron_left));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('${yesterday.day}•'));
      await tester.pumpAndSettle();
      expect(find.text('Sam'), findsOneWidget);
      expect(find.text('Jane'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
