import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'planner.dart';
import 'store.dart';

// This list supplies every SQL identifier. Nothing in a selected file is
// interpolated into SQL or installed in the app's database.
const _columns = {
  'events': 'id,day,name,slot,room,kind,zone',
  'cases': 'id,driver,owner,summary,status,due,submitted,seen,opened,closed',
  'messages': 'id,cid,source,body,received',
  'shifts': 'id,start,end,zone,mode',
  'timers': 'id,name,due,cid',
  'settings': 'name,value',
};

const _invalid = FormatException(
  'Tệp không hợp lệ hoặc không phải dữ liệu Yui 0.2.2.',
);

/// Import a private, temporary copy of demo.sqlite. Keep existing preferences.
int importLegacy(YuiStore store, String path) {
  try {
    final size = File(path).lengthSync();
    if (size == 0 || size > 32 * 1024 * 1024) throw _invalid;
    final source = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      source.execute('PRAGMA trusted_schema=OFF; PRAGMA query_only=ON; BEGIN');
      final tables = {
        for (final row in source.select('PRAGMA main.table_list'))
          if (row['type'] == 'table') row['name'],
      };
      for (final table in _columns.keys) {
        if (!tables.contains(table) ||
            source
                .select('PRAGMA main.table_xinfo($table)')
                .any((r) => r['hidden'] != 0)) {
          throw _invalid;
        }
      }
      return store.transaction(() {
        final db = store.db;
        for (final table in _columns.keys) {
          if (table != 'settings' &&
              db.select('SELECT 1 FROM $table LIMIT 1').isNotEmpty) {
            throw const FormatException(
              'Chỉ nhập khi Yui chưa có dữ liệu lịch và công việc.',
            );
          }
        }
        var count = 0;
        for (final entry in _columns.entries) {
          count += _copyTable(source, db, entry.key, entry.value);
        }
        // messages.cid is already checked by the local foreign key.
        if (db.select('''
          SELECT 1 FROM cases c WHERE NOT EXISTS (SELECT 1 FROM messages WHERE cid=c.id)
          UNION ALL
          SELECT 1 FROM timers t WHERE cid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM cases WHERE id=t.cid)
          UNION ALL
          SELECT 1 FROM (SELECT start,lag(end) OVER (ORDER BY start) AS prev FROM shifts)
          WHERE start < prev LIMIT 1
        ''').isNotEmpty) {
          throw _invalid;
        }
        return count;
      });
    } finally {
      source.dispose();
    }
  } on SqliteException {
    throw _invalid;
  } on FileSystemException {
    throw const FormatException('Không đọc được tệp đã chọn.');
  }
}

int _copyTable(Database source, Database db, String table, String fields) {
  final names = fields.split(',');
  final params = List.filled(names.length, '?').join(',');
  final insert = table == 'settings' ? 'INSERT OR IGNORE' : 'INSERT';
  final read = source.prepare('SELECT $fields FROM main.$table ORDER BY rowid');
  final write = db.prepare('$insert INTO $table($fields) VALUES($params)');
  var count = 0;
  try {
    // Stream rows so large message histories don't need a second copy in RAM.
    final rows = read.selectCursor();
    while (rows.moveNext()) {
      final row = Data.from(rows.current);
      if (!_prepare(table, row)) continue;
      write.execute([for (final key in names) row[key]]);
      count += db.updatedRows;
    }
  } finally {
    write.dispose();
    read.dispose();
  }
  return count;
}

bool _prepare(String table, Data row) {
  if (table == 'settings') {
    final value = row['value'];
    if (value is! String) return false;
    switch (row['name']) {
      case 'background':
        return const ['Trơn', 'Đồi sương', 'Hoàng hôn'].contains(value);
      case 'theme':
        return const ['Sáng', 'Tối', 'Theo hệ thống'].contains(value);
      case 'color':
        final color = int.tryParse(value);
        return color != null && color >= 0 && color <= 0xffffffff;
      case 'zone':
        if (value.isNotEmpty) location(value);
        return true;
      case 'voice' || 'unread' || 'summary' || 'remind':
        return value == '0' || value == '1';
      case 'period1' || 'period4' || 'period7':
        return value.isEmpty ||
            RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(value);
      default:
        return false;
    }
  }
  for (final entry in row.entries) {
    final key = entry.key, value = entry.value;
    if (key == 'id' && table != 'cases' && table != 'timers') {
      if (value is! int || value <= 0) throw _invalid;
    } else if (key == 'seen') {
      if (value is! int || (value != 0 && value != 1)) throw _invalid;
    } else if (value == null) {
      if (table == 'cases' &&
          const ['submitted', 'due', 'opened', 'closed'].contains(key))
        continue;
      if (table == 'timers' && key == 'cid') continue;
      throw _invalid;
    } else {
      if (value is! String ||
          (value.trim().isEmpty && key != 'room' && key != 'kind'))
        throw _invalid;
      if (key == 'zone') location(value);
      if (key == 'day') wall(value, '00:00', 'UTC');
      if (const [
        'due',
        'opened',
        'closed',
        'received',
        'start',
        'end',
      ].contains(key)) {
        row[key] = _timestamp(value);
      }
    }
  }
  if (table == 'shifts') {
    if (!const [
          'Tự động',
          'Ẩn',
          'Sáng',
          'Trưa',
          'Chiều',
          'Tối',
        ].contains(row['mode']) ||
        !DateTime.parse(row['end']).isAfter(DateTime.parse(row['start'])))
      throw _invalid;
  }
  return true;
}

final _iso = RegExp(
  r'^(\d{4}-\d\d-\d\d)T([01]\d|2[0-3]):([0-5]\d):[0-5]\d(?:\.\d{1,6})?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$',
);

// Python stores +00:00 and variable fractional precision. Match YuiStore's
// representation so a repeated notification is still detected as a duplicate.
String _timestamp(String text) {
  final match = _iso.firstMatch(text);
  if (match == null) throw _invalid;
  wall(match[1]!, '00:00', 'UTC');
  return DateTime.parse(text).toUtc().toIso8601String();
}
