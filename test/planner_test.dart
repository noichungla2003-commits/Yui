import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yui/planner.dart';

void main() {
  const home = 'Asia/Ho_Chi_Minh', pacific = 'America/Los_Angeles';
  const day = '2026-11-28';
  late Database db;
  late Planner planner;
  setUp(() {
    db = sqlite3.openInMemory();
    planner = Planner(db)..setup();
  });
  tearDown(() => db.dispose());

  void shift(
    String begin,
    String finish, {
    String date = day,
    String zone = home,
    String mode = 'Tự động',
    int weeks = 1,
    int? id,
  }) => planner.saveShift({
    'day': date,
    'begin': begin,
    'finish': finish,
    'mode': mode,
    'zone': zone,
    'weeks': '$weeks',
    'id': id,
  });

  Map<String, dynamic> state({
    String clock = '12:00',
    String zone = home,
    int count = 0,
    DateTime? received,
    DateTime? closed,
  }) => planner.enrich(
    {
      'settings': {},
      'events': [],
      'cases': [
        for (var i = 0; i < count; i++)
          <String, dynamic>{'id': '$i', 'closed': closed?.toIso8601String()},
      ],
      'messages': [
        for (var i = 0; i < count; i++)
          <String, dynamic>{
            'cid': '$i',
            'received': received!.toIso8601String(),
          },
      ],
    },
    zone,
    now: wall(day, clock, home),
  );

  test('Long shifts hide the label and retain home time during travel', () {
    shift('05:00', '18:00');
    final s = state(zone: 'Asia/Singapore')['shifts'].single;
    expect(s['label'], '');
    expect(s['from_local'], '$day 06:00');
    expect(s['to_local'], '$day 19:00');
    expect(s['begin'], '05:00');
    expect(s['finish'], '18:00');
  });

  test('Touching shifts are allowed and contextual labels stay distinct', () {
    shift('08:00', '12:00');
    shift('15:00', '21:00');
    List labels() => [for (final s in state()['shifts']) s['label']];
    expect(labels(), ['Sáng', 'Tối']);
    shift('12:00', '14:00');
    expect(labels(), ['Sáng–trưa', 'Trưa–chiều', 'Chiều–tối']);
    shift('08:00', '11:00', id: 1, mode: 'Ẩn');
    expect(labels().first, '');
    expect(state()['shifts'].first['parts'], ['Sáng']);
    expect(() => shift('10:00', '13:00', id: 1), throwsException);
    expect(state()['shifts'].first['finish'], '11:00');
  });

  test('Touching shifts also work with timestamps from Yui 0.2.2', () {
    db.execute('INSERT INTO shifts(start,end,zone,mode) VALUES(?,?,?,?)', [
      '2026-11-28T01:00:00+00:00',
      '2026-11-28T03:00:00+00:00',
      home,
      'Tự động',
    ]);
    shift('07:00', '08:00');
    shift('10:00', '11:00');
    expect(() => shift('08:00', '09:00'), throwsException);
    expect(state()['shifts'].length, 3);
  });

  test('After-midnight reports belong to the day the shift began', () {
    shift('21:00', '06:00', date: '2026-11-27');
    final received = wall(day, '01:00', home);
    final before = state(
      clock: '05:59',
      count: 1,
      received: received,
    )['cases'].single;
    expect(before['current'], true);
    expect(before['day'], '2026-11-27');
    final after = state(
      clock: '06:00',
      count: 1,
      received: received,
      closed: wall(day, '06:00', home),
    )['cases'].single;
    expect(after['current'], false);
    expect(after['past'], true);
    expect(after['closed_local'], '$day 06:00');
  });

  test('All ten open cases become carryovers at the exact end', () {
    shift('05:00', '18:00');
    final cases =
        state(
              clock: '18:00',
              count: 10,
              received: wall(day, '10:00', home),
            )['cases']
            as List;
    expect(cases.where((c) => c['past'] && !c['current']), hasLength(10));
  });

  test('Weekly series rolls back if the second occurrence would overlap', () {
    shift('07:00', '09:00', date: '2026-12-05');
    expect(() => shift('06:00', '08:00', weeks: 3), throwsException);
    expect(() => shift('06:00', '06:00'), throwsException);
    expect(() => shift('06:00', '08:00', weeks: 53), throwsException);
    expect(state()['shifts'].length, 1);
  });

  test('Weekly shifts honor the local clock across daylight saving time', () {
    shift('08:00', '10:00', date: '2026-03-01', zone: pacific, weeks: 2);
    final shifts = state(zone: 'UTC')['shifts'];
    expect(shifts[0]['from_local'], '2026-03-01 16:00');
    expect(shifts[1]['from_local'], '2026-03-08 15:00');
    expect(shifts[1]['begin'], '08:00');
    expect(() => wall('2026-03-08', '02:30', pacific), throwsFormatException);
    expect(() => wall('2026-02-29', '02:30', home), throwsFormatException);
  });

  test('ETA supports named zones, minutes, next day and no suggestion', () {
    final base = wall(day, '16:00', pacific);
    List options(String text) =>
        planner.etaOptions(text, base, 'Asia/Singapore');
    expect(options('Mechanic ETA 6:30 PM PT').single, {
      'zone': pacific,
      'day': day,
      'clock': '18:30',
    });
    expect(options('ETA in 25 minutes').single, {
      'day': '2026-11-29',
      'clock': '08:25',
      'zone': 'Asia/Singapore',
    });
    expect(options('eta 12:01 AM PT').single, {
      'zone': pacific,
      'day': '2026-11-29',
      'clock': '00:01',
    });
    expect(options('ETA 25:59 PT'), isEmpty);
    expect(options('Waiting for ETA'), isEmpty);
  });

  test('Timers link to the case, order by time, and reject past dates', () {
    void timer(String date, String time) => planner.timer({
      'cid': '123',
      'name': ' ETA ',
      'day': date,
      'clock': time,
      'zone': home,
    });
    timer('2090-01-12', '11:00');
    timer('2090-01-12', '08:30');
    expect(() => timer('2000-01-01', '08:30'), throwsException);
    final rows = state()['timers'];
    expect(rows.length, 2);
    expect(rows.first['local'], '2090-01-12 08:30');
    expect(rows.first['cid'], '123');
    expect(rows.first['id'], isNot(rows.last['id']));
    expect(rows.first['name'], 'ETA');
  });

  test(
    'Period settings and explicit event time convert to the selected zone',
    () {
      final result = planner.enrich({
        'settings': {'period1': '07:30', 'zone': 'Asia/Singapore'},
        'events': [
          for (final slot in ['1-3', '4-6', '23:30-23:55'])
            <String, dynamic>{'slot': slot, 'day': day, 'zone': home},
        ],
        'cases': [],
        'messages': [],
      }, home);
      final events = result['events'];
      expect(events[0]['clock'], '08:30');
      expect(events[1]['clock'], '');
      expect(events[1]['at'], isNull);
      expect(events[2]['local_day'], '2026-11-29');
      expect(events[2]['clock'], '00:30');
    },
  );
}
