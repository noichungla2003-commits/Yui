import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

typedef _Data = Map<String, dynamic>;
const _home = 'Asia/Ho_Chi_Minh';
const _parts = ['Sáng', 'Trưa', 'Chiều', 'Tối'];
bool _initialized = false;

tz.Location location(String zone) {
  if (!_initialized) {
    tzdata.initializeTimeZones();
    _initialized = true;
  }
  try {
    return tz.getLocation(zone);
  } on tz.LocationNotFoundException {
    throw FormatException('Không tìm thấy múi giờ $zone.');
  }
}

String _two(int n) => n.toString().padLeft(2, '0');
String _date(DateTime d) =>
    "${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}";
String _clock(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String _display(DateTime d) => '${_date(d)} ${_clock(d)}';

// DateTime normalizes invalid dates and TZDateTime shifts nonexistent times
// forward. Check both explicitly before scheduling an alarm or shift.
DateTime wall(String day, String clock, String zone) {
  final d = DateTime.tryParse('${day}T${clock}Z');
  if (d == null || _date(d) != day || _clock(d) != clock) {
    throw const FormatException('Kiểm tra ngày (YYYY-MM-DD) và giờ (HH:mm).');
  }
  final local = tz.TZDateTime(
    location(zone),
    d.year,
    d.month,
    d.day,
    d.hour,
    d.minute,
  );
  if (_date(local) != day || _clock(local) != clock) {
    throw const FormatException('Giờ này bị bỏ qua khi chuyển giờ mùa hè.');
  }
  return DateTime.fromMillisecondsSinceEpoch(
    local.millisecondsSinceEpoch,
    isUtc: true,
  );
}

// Calendar arithmetic happens before zone conversion so that weekly shifts
// retain their local start and end times across daylight saving changes.
String _plusDays(String date, int days) =>
    _date(DateTime.parse('${date}T00:00Z').add(Duration(days: days)));

List<String> _intervals(DateTime start, DateTime end) {
  final first = start.hour * 60 + start.minute;
  final last =
      end.hour * 60 + end.minute + (_date(start) == _date(end) ? 0 : 1440);
  final labels = <String>{};
  for (var offset = 0; offset < last; offset += 1440) {
    for (final (from, to, label) in const [
      (0, 5, 'Tối'),
      (5, 11, 'Sáng'),
      (11, 13, 'Trưa'),
      (13, 18, 'Chiều'),
      (18, 24, 'Tối'),
    ]) {
      if (offset + from * 60 < last && offset + to * 60 > first)
        labels.add(label);
    }
  }
  return labels.toList();
}

String _label(List<String> parts, bool keepBoth, String mode) {
  if (mode == 'Ẩn' || parts.length >= 3) return '';
  if (_parts.contains(mode)) return mode;
  if (parts.length == 1) return parts.first;
  if (!keepBoth) {
    if (parts.first == 'Sáng' && parts.last == 'Trưa') return 'Sáng';
    if (parts.first == 'Chiều' && parts.last == 'Tối') return 'Tối';
  }
  return '${parts.first}–${parts.last.toLowerCase()}';
}

class Planner {
  Planner(this.db);

  final Database db;

  void setup() {
    db.execute('''
      CREATE TABLE IF NOT EXISTS shifts(
        id INTEGER PRIMARY KEY, start TEXT NOT NULL, end TEXT NOT NULL,
        zone TEXT NOT NULL, mode TEXT NOT NULL, UNIQUE(start, end)
      );
      CREATE TABLE IF NOT EXISTS timers(
        id TEXT PRIMARY KEY, name TEXT NOT NULL, due TEXT NOT NULL, cid TEXT
      );
    ''');
  }

  void saveShift(_Data p) {
    final String begin = p['begin'], finish = p['finish'], zone = p['zone'];
    final String day = p['day'], mode = p['mode'];
    final weeks = int.tryParse((p['weeks'] ?? 1).toString()) ?? 0;
    if (begin == finish) throw Exception('Giờ đầu và cuối phải khác nhau.');
    if (weeks < 1 || weeks > 52) throw Exception('Số tuần phải từ 1 đến 52.');
    if (!_parts.contains(mode) && mode != 'Ẩn' && mode != 'Tự động') {
      throw Exception('Chọn nhãn buổi hợp lệ.');
    }
    // Roll back the entire series if a later week conflicts.
    db.execute('SAVEPOINT add_shifts');
    try {
      for (var i = 0; i < weeks; i++) {
        final date = i == 0 ? day : _plusDays(day, 7 * i);
        final start = wall(date, begin, zone).toIso8601String();
        final until = finish.compareTo(begin) < 0 ? _plusDays(date, 1) : date;
        final end = wall(until, finish, zone).toIso8601String();
        final id = i == 0 ? p['id'] : null;
        final conflict = db.select(
          // Older databases use +00:00 instead of .000Z for the same instant.
          'SELECT 1 FROM shifts WHERE julianday(start) < julianday(?) '
          'AND julianday(end) > julianday(?) AND id != ? LIMIT 1',
          [end, start, id ?? -1],
        );
        if (conflict.isNotEmpty) {
          throw Exception('Có ca trùng thời gian. Hãy chọn lại khoảng giờ.');
        }
        if (id == null) {
          db.execute(
            'INSERT INTO shifts(start,end,zone,mode) VALUES(?,?,?,?)',
            [start, end, zone, mode],
          );
        } else {
          db.execute(
            'UPDATE shifts SET start=?,end=?,zone=?,mode=? WHERE id=?',
            [start, end, zone, mode, id],
          );
        }
      }
    } catch (_) {
      db.execute('ROLLBACK TO add_shifts');
      rethrow;
    } finally {
      db.execute('RELEASE add_shifts');
    }
  }

  void timer(_Data p) {
    final name = (p['name'] as String).trim();
    if (name.isEmpty) throw Exception('Nhập tên cho bộ hẹn giờ.');
    final due = wall(p['day'], p['clock'], p['zone']);
    if (!due.isAfter(DateTime.now()))
      throw Exception('Chọn một thời điểm trong tương lai.');
    db.execute(
      'INSERT INTO timers(id,name,due,cid) VALUES(lower(hex(randomblob(16))),?,?,?)',
      [name, due.toIso8601String(), p['cid']],
    );
  }

  _Data enrich(_Data state, String? deviceZone, {DateTime? now}) {
    final settings = state['settings'] as Map;
    final chosen = settings['zone'] as String?;
    final tz.Location zone;
    if (chosen != null && chosen.isNotEmpty) {
      zone = location(chosen);
    } else {
      zone = _deviceLocation(deviceZone);
    }
    final instant = (now ?? DateTime.now()).toUtc();
    String display(DateTime time) => _display(tz.TZDateTime.from(time, zone));
    final localNow = display(instant);
    final today = localNow.substring(0, 10);
    final shifts = <_Data>[];
    final keepBoth = <String>{};
    final bounds = <(DateTime, DateTime)>[];
    for (final row in db.select('SELECT * FROM shifts ORDER BY start')) {
      final home = location(row['zone']);
      final start = DateTime.parse(row['start']),
          end = DateTime.parse(row['end']);
      bounds.add((start, end));
      final a = tz.TZDateTime.from(start, home),
          b = tz.TZDateTime.from(end, home);
      final parts = _intervals(a, b);
      final day = _date(a);
      if ((parts.contains('Trưa') && parts.contains('Chiều')) ||
          (parts.contains('Sáng') && parts.contains('Tối'))) {
        keepBoth.add(day);
      }
      shifts.add({
        ...row,
        'home_day': day,
        'begin': _clock(a),
        'finish': _clock(b),
        'parts': parts,
        'from_local': display(start),
        'to_local': display(end),
      });
    }
    for (final shift in shifts) {
      shift['label'] = _label(
        shift['parts'],
        keepBoth.contains(shift['home_day']),
        shift['mode'],
      );
    }

    // The containing shift is the last one starting at or before the instant.
    // End points are exclusive, including when two shifts touch.
    _Data? at(DateTime time) {
      var lo = 0, hi = bounds.length;
      while (lo < hi) {
        final mid = (lo + hi) ~/ 2;
        if (bounds[mid].$1.isAfter(time)) {
          hi = mid;
        } else {
          lo = mid + 1;
        }
      }
      return lo > 0 && time.isBefore(bounds[lo - 1].$2) ? shifts[lo - 1] : null;
    }

    final current = at(instant);
    final first = <String, DateTime>{};
    for (final m in state['messages']) {
      final stamp = DateTime.parse(m['received']);
      first.putIfAbsent(m['cid'], () => stamp);
      m['local'] = display(stamp);
    }
    for (final c in state['cases']) {
      final received = first[c['id']];
      if (received == null) continue;
      final shift = at(received);
      final local = display(received);
      final day = shift?['home_day'] ?? local.substring(0, 10);
      final active = shift == null
          ? current == null && day == today
          : shift == current;
      c['received'] = received.toUtc().toIso8601String();
      c['local'] = local;
      c['day'] = day;
      c['current'] = active;
      c['past'] = !received.isAfter(instant) && !active;
      c['closed_local'] = c['closed'] == null
          ? null
          : display(DateTime.parse(c['closed']));
    }
    for (final e in state['events']) {
      final String slot = e['slot'];
      final clock =
          RegExp(r'^\d\d:\d\d').stringMatch(slot) ??
          settings['period${slot.split('-').first.trim()}'];
      e['local_day'] = e['day'];
      e['clock'] = '';
      if (clock == null || clock.isEmpty) continue;
      try {
        final start = wall(e['day'], clock, e['zone'] ?? _home);
        final local = display(start);
        e['at'] = start.toIso8601String();
        e['local_day'] = local.substring(0, 10);
        e['clock'] = local.substring(11);
      } on FormatException {
        // Keep the class visible by period if no valid alarm time is known.
      }
    }
    final timers = <_Data>[
      for (final t in db.select('SELECT * FROM timers ORDER BY due'))
        {...t, 'local': display(DateTime.parse(t['due']))},
    ];
    state.addAll({
      'shifts': shifts,
      'timers': timers,
      'zone': zone.name,
      'today': today,
      'local_now': localNow,
    });
    return state;
  }

  tz.Location _deviceLocation(String? deviceZone) {
    try {
      return location(deviceZone ?? _home);
    } on FormatException {
      // Some devices return a custom ID instead of an IANA location.
      return location(_home);
    }
  }

  List<_Data> etaOptions(String text, DateTime received, String zone) {
    final options = <_Data>[];
    const zones = {
      'PT': 'America/Los_Angeles',
      'CT': 'America/Chicago',
      'ET': 'America/New_York',
      'UTC': 'UTC',
    };
    final explicit = RegExp(
      r'\bETA\b[^\n.!?]{0,50}?\b(\d{1,2}):(\d{2})\s*(AM|PM)?\s*(PT|CT|ET|UTC)?\b',
      caseSensitive: false,
    );
    for (final match in explicit.allMatches(text)) {
      var h = int.parse(match[1]!);
      final minute = int.parse(match[2]!);
      final suffix = match[3]?.toUpperCase();
      if (minute > 59 || h > 23 || (suffix != null && (h < 1 || h > 12)))
        continue;
      if (suffix != null) h = h % 12 + (suffix == 'PM' ? 12 : 0);
      final target = zones[match[4]?.toUpperCase()] ?? zone;
      final base = tz.TZDateTime.from(received, location(target));
      final clock = '${_two(h)}:${_two(minute)}';
      final day = clock.compareTo(_clock(base)) < 0
          ? _plusDays(_date(base), 1)
          : _date(base);
      wall(day, clock, target);
      options.add({'day': day, 'clock': clock, 'zone': target});
    }
    final relative = RegExp(
      r'\bETA\s*(?:is|in|:)?\s*(\d{1,3})\s*(?:min(?:ute)?s?)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (relative != null) {
      final due = received.toUtc().add(
        Duration(minutes: int.parse(relative[1]!)),
      );
      final local = tz.TZDateTime.from(due, location(zone));
      options.add({'day': _date(local), 'clock': _clock(local), 'zone': zone});
    }
    return options;
  }
}
