import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yui/legacy_import.dart';
import 'package:yui/store.dart';

void main() {
  late Directory folder;
  late String path;
  late YuiStore store;

  void fixture([String extra = '']) {
    // The 0.2.2 Python schema permits NULLs and has no foreign keys.
    final db = sqlite3.open(path);
    try {
      db.execute('''
        CREATE TABLE events(id INTEGER PRIMARY KEY, day TEXT, name TEXT, slot TEXT, room TEXT, kind TEXT, zone TEXT DEFAULT 'Asia/Ho_Chi_Minh', UNIQUE(day,name,slot,kind));
        CREATE TABLE cases(id TEXT PRIMARY KEY,driver TEXT,owner TEXT,summary TEXT,status TEXT,due TEXT,submitted TEXT,seen INTEGER DEFAULT 0,opened TEXT,closed TEXT);
        CREATE TABLE messages(id INTEGER PRIMARY KEY,cid TEXT,source TEXT,body TEXT,received TEXT);
        CREATE TABLE shifts(id INTEGER PRIMARY KEY,start TEXT NOT NULL,end TEXT NOT NULL,zone TEXT NOT NULL,mode TEXT NOT NULL, UNIQUE(start,end));
        CREATE TABLE timers(id TEXT PRIMARY KEY,name TEXT NOT NULL,due TEXT NOT NULL,cid TEXT);
        CREATE TABLE settings(name TEXT PRIMARY KEY,value TEXT);
        INSERT INTO events VALUES(5,'2025-02-24','Kiểm thử','1-3','','Lịch học','Asia/Ho_Chi_Minh');
        INSERT INTO cases VALUES('case1','Driver','Owner','Summary','Đang xử lý',NULL,'02/23/2025 05:01 PM PT',1,'2025-02-24T01:01:00.123456+00:00',NULL);
        INSERT INTO messages VALUES(7,'case1','Quo','ETA 15 min','2025-02-24T01:00:00+00:00');
        INSERT INTO messages VALUES(8,'case1','Google Chat','OK','2025-02-24T01:01:00.678+00:00');
        INSERT INTO shifts VALUES(3,'2025-02-24T00:00:00+00:00','2025-02-24T04:00:00+00:00','Asia/Ho_Chi_Minh','Tự động');
        INSERT INTO timers VALUES('timer','Follow up','2025-02-24T01:15:00+00:00','case1');
        INSERT INTO settings VALUES('theme','Tối'),('period1','07:30'),('voice','1'),
          ('background','C:/Downloads/old.jpg'),('background_web','blob:legacy'),('unknown','ignored');
        $extra
      ''');
    } finally {
      db.dispose();
    }
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('yui_legacy_');
    path = '${folder.path}/demo.sqlite';
    store = YuiStore(sqlite3.openInMemory());
  });

  tearDown(() {
    store.close();
    folder.deleteSync(recursive: true);
  });

  test(
    'preserves links, timestamps, local preferences and the original file',
    () {
      fixture();
      final before = File(path).readAsBytesSync();
      store.setting('theme', 'Sáng');
      expect(importLegacy(store, path), 8);
      expect(File(path).readAsBytesSync(), before);
      final state = store.state(
        'Asia/Ho_Chi_Minh',
        now: DateTime.utc(2025, 2, 24, 2),
      );
      expect(state['settings'], {
        'theme': 'Sáng',
        'period1': '07:30',
        'voice': '1',
      });
      expect(state['events'].single['id'], 5);
      expect(state['events'].single['clock'], '07:30');
      expect(state['cases'].single['opened'], '2025-02-24T01:01:00.123456Z');
      expect(state['cases'].single['submitted'], '02/23/2025 05:01 PM PT');
      expect(state['cases'].single['current'], isTrue);
      expect(state['messages'].first['received'], '2025-02-24T01:00:00.000Z');
      expect(state['messages'].last['received'], '2025-02-24T01:01:00.678Z');
      expect(state['timers'].single['cid'], 'case1');
      expect(state['shifts'].single['id'], 3);
      expect(
        () => store.importMessage({
          'source': 'Quo',
          'driver': 'Driver',
          'body': 'ETA 15 min',
          'posted_ms': DateTime.utc(2025, 2, 24, 1).millisecondsSinceEpoch,
        }),
        throwsA(predicate((e) => '$e'.contains('đã được lưu'))),
      );
    },
  );

  test('refuses to mix data with an existing calendar or work item', () {
    fixture();
    store.db.execute(
      "INSERT INTO timers VALUES('local','Existing','2026-01-01T01:00:00Z',NULL)",
    );
    expect(() => importLegacy(store, path), throwsFormatException);
    expect(
      store.db.select('SELECT name FROM timers').single['name'],
      'Existing',
    );
    expect(store.db.select('SELECT 1 FROM events'), isEmpty);
  });

  for (final example in {
    'invalid date': "UPDATE timers SET due='2025-02-30T12:00:00+00:00';",
    'missing time zone': "UPDATE messages SET received='2025-02-24T01:00:00';",
    'missing parent case': "UPDATE timers SET cid='missing';",
    'invalid zone': "UPDATE shifts SET zone='Unknown/City';",
    'overlapping shifts':
        "INSERT INTO shifts VALUES(4,'2025-02-24T02:00:00Z','2025-02-24T03:00:00Z','UTC','Sáng');",
    'view':
        "DROP TABLE settings; CREATE VIEW settings AS SELECT 'theme' AS name,'Tối' AS value;",
    'missing table': 'DROP TABLE timers;',
  }.entries) {
    test('rolls back import on ' + example.key, () {
      fixture(example.value);
      store.setting('voice', '0');
      expect(() => importLegacy(store, path), throwsFormatException);
      for (final table in ['events', 'cases', 'messages', 'shifts', 'timers']) {
        expect(store.db.select('SELECT 1 FROM $table'), isEmpty);
      }
      expect(store.state('UTC')['settings'], {'voice': '0'});
    });
  }

  test('rejects unreadable files without creating a new SQLite file', () {
    expect(() => importLegacy(store, path), throwsFormatException);
    expect(File(path).existsSync(), isFalse);
    File(path).writeAsStringSync('not SQLite');
    expect(() => importLegacy(store, path), throwsFormatException);
  });
}
