import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/timezone.dart' as tz;
import 'planner.dart';

typedef Data = Map<String, dynamic>;

/// Single connection owned by the Android desk. All writes are local.
class YuiStore {
  final Database db;
  late final Planner planner = Planner(db);

  YuiStore(this.db) {
    try {
      db.execute('PRAGMA foreign_keys=ON');
      db.execute('PRAGMA trusted_schema=OFF');
      transaction(() {
        db.execute('''
          CREATE TABLE IF NOT EXISTS events(
            id INTEGER PRIMARY KEY, day TEXT NOT NULL, name TEXT NOT NULL,
            slot TEXT NOT NULL, room TEXT NOT NULL, kind TEXT NOT NULL,
            zone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh',
            UNIQUE(day,name,slot,kind));
          CREATE TABLE IF NOT EXISTS cases(
            id TEXT PRIMARY KEY NOT NULL, driver TEXT NOT NULL, owner TEXT NOT NULL,
            summary TEXT NOT NULL, status TEXT NOT NULL, due TEXT, submitted TEXT,
            seen INTEGER NOT NULL DEFAULT 0, opened TEXT, closed TEXT);
          CREATE TABLE IF NOT EXISTS messages(
            id INTEGER PRIMARY KEY, cid TEXT NOT NULL REFERENCES cases(id),
            source TEXT NOT NULL, body TEXT NOT NULL, received TEXT NOT NULL);
          CREATE INDEX IF NOT EXISTS by_case ON messages(cid);
          CREATE TABLE IF NOT EXISTS settings(name TEXT PRIMARY KEY, value TEXT NOT NULL);
        ''');
        planner.setup();
      });
    } catch (_) {
      db.dispose();
      rethrow;
    }
  }

  void close() => db.dispose();

  T transaction<T>(T Function() work) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = work();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  Data state(String? deviceZone, {DateTime? now}) {
    List<Data> rows(String sql) =>
        db.select(sql).map((row) => Data.from(row)).toList();
    return planner.enrich(
      {
        'events': rows('SELECT * FROM events ORDER BY day,id'),
        'cases': rows('SELECT * FROM cases ORDER BY rowid DESC'),
        'messages': rows('SELECT * FROM messages ORDER BY id'),
        'settings': <String, dynamic>{
          for (final row in db.select('SELECT name,value FROM settings'))
            row['name'] as String: row['value'],
        },
      },
      deviceZone,
      now: now,
    );
  }

  void setting(String name, String value) {
    if (name == 'zone' && value.isNotEmpty) location(value);
    db.execute('INSERT OR REPLACE INTO settings(name,value) VALUES(?,?)', [
      name,
      value,
    ]);
  }

  int saveEvent(Data event) {
    final day = event['day'].toString().trim();
    final parsed = DateTime.tryParse(day);
    if (parsed == null || parsed.toIso8601String().split('T').first != day) {
      throw Exception('Ngày không hợp lệ. Dùng YYYY-MM-DD.');
    }
    final zone = event['zone'] ?? 'Asia/Ho_Chi_Minh';
    location(zone);
    final args = [
      day,
      for (final k in ['name', 'slot', 'room', 'kind'])
        (event[k] as String).trim(),
      zone,
    ];
    if (args[1] == '' || args[2] == '')
      throw Exception('Nhập tên và giờ hoặc tiết.');
    final id = event['id'];
    if (id != null) {
      try {
        db.execute(
          'UPDATE events SET day=?,name=?,slot=?,room=?,kind=?,zone=? WHERE id=?',
          [...args, id],
        );
      } on SqliteException catch (e) {
        if (e.resultCode == 19) throw Exception('Buổi này đã có trong lịch.');
        rethrow;
      }
      return id;
    }
    // A second scan of the same lesson updates its room without changing its id.
    return transaction(() {
      final key = [day, args[1], args[2], args[4]];
      final match = db.select(
        'SELECT id FROM events WHERE day=? AND name=? AND slot=? AND kind=?',
        key,
      );
      if (match.isNotEmpty) {
        final existing = match.single['id'] as int;
        db.execute('UPDATE events SET room=?,zone=? WHERE id=?', [
          args[3],
          zone,
          existing,
        ]);
        return existing;
      }
      db.execute(
        'INSERT INTO events(day,name,slot,room,kind,zone) VALUES(?,?,?,?,?,?)',
        args,
      );
      return db.lastInsertRowId;
    });
  }

  void deleteEvent(int id) => db.execute('DELETE FROM events WHERE id=?', [id]);
  void deleteShift(int id) => db.execute('DELETE FROM shifts WHERE id=?', [id]);
  void deleteTimer(String id) =>
      db.execute('DELETE FROM timers WHERE id=?', [id]);

  Data importMessage(Data input, {bool demo = false}) {
    final source = demo ? 'Quo demo' : input['source'];
    if (!demo && !['Quo', 'Google Chat'].contains(source))
      throw Exception('Chọn Quo hoặc Google Chat.');
    final body = (input['body'] as String? ?? '').trim();
    if (body.isEmpty || (!demo && body.runes.length > 6000)) {
      throw Exception('Nhập nội dung từ 1 đến 6.000 ký tự.');
    }
    final instant = input['posted_ms'] != null
        ? DateTime.fromMillisecondsSinceEpoch(input['posted_ms'], isUtc: true)
        : wall(input['day'], input['clock'], input['zone']);
    if (!demo && instant.isAfter(DateTime.now()))
      throw Exception('Giờ nhận tin không được ở tương lai.');
    final received = instant.toUtc().toIso8601String();
    return transaction(() {
      final existing = input['id'] as String?;
      String driver;
      if (existing == null) {
        driver = (input['driver'] as String? ?? '').trim();
        if (driver.isEmpty) throw Exception('Nhập tên tài xế.');
      } else {
        final match = db.select('SELECT driver,status FROM cases WHERE id=?', [
          existing,
        ]);
        if (match.isEmpty || match.single['status'] == 'Đã xử lý')
          throw Exception('Vụ không tồn tại hoặc đã đóng.');
        driver = match.single['driver'];
      }
      if (!demo &&
          db
              .select(
                '''
          SELECT 1 FROM messages m JOIN cases c ON c.id=m.cid
          WHERE m.source=? AND m.body=? AND m.received=?
          AND (m.cid=? OR (? IS NULL AND c.driver=?)) LIMIT 1
        ''',
                [source, body, received, existing, existing, driver],
              )
              .isNotEmpty) {
        throw Exception(
          'Tin này đã được lưu. Kiểm tra lại vụ và thời điểm nhận.',
        );
      }
      final cid =
          existing ??
          db.select('SELECT lower(hex(randomblob(16))) AS id').single['id'];
      if (existing == null) {
        db.execute(
          'INSERT INTO cases(id,driver,owner,summary,status) VALUES(?,?,?,?,?)',
          [cid, driver, driver, body, 'Đang xử lý'],
        );
      }
      db.execute(
        'INSERT INTO messages(cid,source,body,received) VALUES(?,?,?,?)',
        [cid, source, body, received],
      );
      return {'id': cid, 'received': received};
    });
  }

  String get _now => DateTime.now().toUtc().toIso8601String();

  void review(String id) => db.execute(
    'UPDATE cases SET seen=1,opened=COALESCE(opened,?) WHERE id=?',
    [_now, id],
  );

  void track(String id, String status, {DateTime? due}) {
    transaction(() {
      if (status == 'Đã xử lý') {
        db.execute(
          'UPDATE cases SET closed=COALESCE(closed,?),status=?,due=NULL WHERE id=?',
          [_now, status, id],
        );
        db.execute('DELETE FROM timers WHERE cid=?', [id]);
      } else {
        db.execute(
          'UPDATE cases SET status=?,due=? WHERE id=? AND closed IS NULL',
          [status, due?.toUtc().toIso8601String(), id],
        );
      }
    });
  }

  void report(String id, String summary, String owner, {bool submit = false}) {
    if (summary.trim().isEmpty || owner.trim().isEmpty)
      throw Exception('Kiểm tra Summary và Owner.');
    db.execute(
      'UPDATE cases SET summary=?,owner=?,submitted=COALESCE(submitted,?) WHERE id=?',
      [summary.trim(), owner.trim(), submit ? _pacificStamp() : null, id],
    );
  }

  String _pacificStamp() {
    final t = tz.TZDateTime.now(location('America/Los_Angeles'));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.month)}/${two(t.day)}/${t.year} ${two((t.hour + 11) % 12 + 1)}:${two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'} PT';
  }
}
