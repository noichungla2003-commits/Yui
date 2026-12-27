import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yui/main.dart';
import 'package:yui/store.dart';

void main() {
  testWidgets(
    'Restore pending reminders after Android clears alarms, then cancel stale ones',
    (tester) async {
      final store = YuiStore(sqlite3.openInMemory());
      addTearDown(store.close);
      final id =
          store.importMessage({
                'source': 'Quo',
                'driver': 'Alex',
                'body': 'Waiting for mechanic',
                'posted_ms': DateTime.now().millisecondsSinceEpoch,
              })['id']
              as String;
      final due = DateTime.now().add(const Duration(hours: 2));
      store.track(id, 'Check ETA', due: due);
      store.planner.timer({
        'name': 'ETA',
        'day': '2099-03-18',
        'clock': '15:30',
        'zone': 'UTC',
        'cid': id,
      });
      final timer = store.state('UTC')['timers'].single['id'];
      final calls = <String>[];
      var cache = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('yui/device'), (
            call,
          ) async {
            switch (call.method) {
              case 'zone':
                return 'UTC';
              case 'alarmCache':
                return cache;
              case 'storeAlarmCache':
                cache = Map<String, String>.from(call.arguments);
                break;
              case 'cancel':
              case 'alarm':
                calls.add('${call.method}/${call.arguments["key"]}');
                break;
            }
            return null;
          });
      Future<void> launch() async {
        await tester.pumpWidget(MaterialApp(home: Desk(store: store)));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }

      await launch();
      expect(calls, unorderedEquals(['alarm/$id', 'alarm/timer/$timer']));
      expect(cache.length, 2);
      calls.clear();
      await launch();
      expect(calls, unorderedEquals(['alarm/$id', 'alarm/timer/$timer']));
      calls.clear();
      store.track(id, 'Đã xử lý');
      await launch();
      expect(calls, unorderedEquals(['cancel/$id', 'cancel/timer/$timer']));
      expect(cache, isEmpty);
    },
  );
}
