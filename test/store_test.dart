import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yui/store.dart';

void main() {
  const zone = 'Asia/Ho_Chi_Minh';
  const shift = {
    'day': '2024-12-31',
    'begin': '21:00',
    'finish': '06:00',
    'zone': zone,
    'mode': 'Tự động',
  };
  const message = {
    'driver': 'An',
    'source': 'Quo',
    'body': 'Truck 001 has a flat tire.',
    'zone': zone,
    'day': '2025-01-01',
    'clock': '01:30',
  };
  const lesson = {
    'day': '2025-01-02',
    'name': 'Môn A',
    'kind': 'Lịch học',
    'slot': '4-6',
    'room': 'B-06.03',
  };
  late String path;
  late YuiStore store;
  setUp(() {
    final dir = Directory.systemTemp.createTempSync('yui-store-');
    addTearDown(() => dir.deleteSync(recursive: true));
    path = dir.uri.resolve('yui.sqlite').toFilePath();
    store = YuiStore(sqlite3.open(path));
    addTearDown(() => store.close());
  });

  // 07:00 in Vietnam, an hour after the overnight shift.
  Data state() => store.state(zone, now: DateTime.utc(2025, 1, 1));

  void remind(String name, [String? id]) => store.planner.timer({
    'day': '2099-01-01',
    'clock': '10:00',
    'zone': zone,
    'name': name,
    'cid': id,
  });

  test('Reopening preserves settings, calendar and work', () {
    store.setting('period4', '09:15');
    store.saveEvent(lesson);
    store.planner.saveShift(shift);
    final id = store.importMessage(message)['id'];
    store.review(id);
    store.report(id, 'Trailer flat', 'Lan', submit: true);
    remind('Follow up', id);
    final saved = state();
    expect(saved['events'].single['clock'], '09:15');
    expect(saved['cases'].single['day'], shift['day']);
    expect(saved['timers'].single['cid'], id);
    store.close();
    store = YuiStore(sqlite3.open(path));
    expect(state(), saved);
  });

  test(
    'Notification ETA uses the post time and duplicate import is blocked',
    () {
      final data = {
        ...message,
        'body': 'ETA in 25 minutes',
        'posted_ms': 1735689600123,
      };
      final saved = store.importMessage(data);
      expect(saved['received'], '2025-01-01T00:00:00.123Z');
      final options = store.planner.etaOptions(
        data['body'] as String,
        DateTime.parse(saved['received']),
        zone,
      );
      expect(options.single['clock'], '07:25');
      expect(() => store.importMessage(data), throwsException);
      final result = state();
      expect(result['cases'].single['seen'], 0);
      expect(result['messages'].single['source'], 'Quo');
    },
  );

  test(
    'Follow-up preserves the original shift, review, deadline and report',
    () {
      store.planner.saveShift(shift);
      final id = store.importMessage(message)['id'];
      final due = DateTime.utc(2025, 1, 2);
      store.track(id, 'Waiting for ETA', due: due);
      store.review(id);
      store.report(id, 'Truck 001', 'Lan');
      expect(state()['cases'].single['submitted'], isNull);
      store.report(id, 'Truck 001', 'Lan', submit: true);
      final before = state()['cases'].single;
      expect(before['day'], shift['day']);
      expect(before['seen'], 1);
      expect(before['opened'], isNotNull);
      expect(before['status'], 'Waiting for ETA');
      expect(before['due'], due.toIso8601String());
      expect(before['submitted'], endsWith(' PT'));

      final update = {
        ...message,
        'id': id,
        'source': 'Google Chat',
        'clock': '06:30',
        'body': 'Đã gọi hỗ trợ',
      };
      store.importMessage(update);
      store.review(id);
      store.report(id, 'Truck 001', 'Lan', submit: true);
      expect(state()['cases'].single, before);
      expect(() => store.importMessage(update), throwsException);
      store.track(id, 'Đã xử lý');
      expect(
        () => store.importMessage({...update, 'body': 'Thanks'}),
        throwsException,
      );
      expect(
        [for (final m in state()['messages']) m['source']],
        ['Quo', 'Google Chat'],
      );
    },
  );

  test('Invalid imports leave no cases and demo remains available', () {
    for (final change in [
      {'driver': ' '},
      {'body': ' '},
      {'body': 'x' * 6001},
      {'source': 'Gmail'},
      {'id': 'missing'},
      {'day': '2099-01-01'},
    ]) {
      expect(
        () => store.importMessage({...message, ...change}),
        throwsException,
      );
    }
    expect(state()['cases'], isEmpty);
    store.importMessage(message, demo: true);
    expect(state()['messages'].single['source'], 'Quo demo');
  });

  test('Failure to save the first message also rolls back the case', () {
    store.db.execute('''
      CREATE TEMP TRIGGER fail_insert BEFORE INSERT ON messages
      BEGIN SELECT RAISE(ABORT, 'test failure'); END;
    ''');
    expect(() => store.importMessage(message), throwsA(isA<SqliteException>()));
    expect(state()['cases'], isEmpty);
    expect(state()['messages'], isEmpty);
    store.db.execute('DROP TRIGGER fail_insert');
    store.importMessage(message);
    expect(state()['cases'], hasLength(1));
  });

  test(
    'Rescanning updates room and deleting removes only the selected rows',
    () {
      final id = store.saveEvent(lesson);
      expect(store.saveEvent({...lesson, 'room': 'B-06.04'}), id);
      expect(state()['events'].single['room'], 'B-06.04');
      store.saveEvent({...lesson, 'name': 'Môn B'});
      store.deleteEvent(id);
      expect(state()['events'].single['name'], 'Môn B');
      store.planner.saveShift({...shift, 'weeks': '2'});
      store.deleteShift(state()['shifts'].first['id']);
      expect(state()['shifts'].single['home_day'], '2025-01-07');
    },
  );

  test('Closing keeps history and cancels only that case’s reminders', () {
    store.planner.saveShift(shift);
    final ids = [
      for (var i = 0; i < 10; i++)
        store.importMessage({...message, 'driver': 'Driver $i'})['id'],
    ];
    store.track(ids.first, 'Waiting', due: DateTime.utc(2099));
    remind('First', ids.first);
    remind('Second', ids.first);
    remind('Another case', ids.last);
    remind('General');
    expect(state()['timers'], hasLength(4));
    store.track(ids.first, 'Đã xử lý');
    final saved = state();
    final cases = saved['cases'] as List;
    expect(cases.where((c) => c['past'] == true), hasLength(10));
    expect(cases.where((c) => c['closed'] == null), hasLength(9));
    final closed = cases.singleWhere((c) => c['id'] == ids.first);
    expect(closed['closed_local'], isNotNull);
    expect(closed['due'], isNull);
    final timers = saved['timers'] as List;
    expect(
      timers.map((t) => t['name']),
      unorderedEquals(['Another case', 'General']),
    );
    store.deleteTimer(timers.singleWhere((t) => t['cid'] == null)['id']);
    expect(state()['timers'].single['cid'], ids.last);
  });
}
