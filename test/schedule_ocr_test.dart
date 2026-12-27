import 'package:flutter_test/flutter_test.dart';
import 'package:yui/schedule_ocr.dart';

void main() {
  test(
    'Handle OCR stray o in date and require review for a missing period',
    () {
      final rows = parseSchedule('''
Thứ 2, 30o/11/2026
Tiết Lập trình
1-3 Phòng: B-06.03
Thứ 3, 01/12/2026
Tiết Thực hành
-11 Phòng: B-06.01
''');
      expect(rows, hasLength(2));
      expect(rows.first['day'], '2026-11-30');
      expect(rows.last['slot'], '?-11');
      expect(rows.last['name'], 'Thực hành');
    },
  );

  test('HUTECH weekly layout preserves names and multiple courses per day', () {
    final rows = parseSchedule('''
Thời khóa biểu
30/11/2026 đến 06/12/2026
Thứ 2, 30/11/2026
Tiết Lập trình trên thiết bị di động
1-3 Phòng: B-06.03
Thứ 3, 01/12/2026
Tiết Thực hành bảo mật thông tin nâng cao
7-11 Phòng: B-06.01
Thứ 5, 03/12/2026
Tiết Lập trình mạng máy tính
4-6 Phòng: B-06.03
Tiết Thực hành lập trình mạng máy tính
7-11 Phòng: B-06.04
Thứ 7, 05/12/2026
Tiết Lập trình trên thiết bị di động
1-3 Phòng: B-06.02
Tiết Lập trình mạng máy tính
4-6 Phòng: B-06.02
''');
    expect(rows, hasLength(6));
    expect(rows.first, {
      'day': '2026-11-30',
      'name': 'Lập trình trên thiết bị di động',
      'slot': '1-3',
      'room': 'B-06.03',
      'kind': 'Lịch học',
    });
    expect(rows[2]['day'], '2026-12-03');
    expect(rows[3]['day'], '2026-12-03');
    expect(rows[3]['name'], 'Thực hành lập trình mạng máy tính');
    expect(rows[3]['slot'], '7-11');
    expect(rows.last['room'], 'B-06.02');
  });

  test(
    'Recognizes split rows, missing diacritics and alternate separators',
    () {
      final events = parseSchedule('''
Chu nhat, 6 / 12 / 2026
Tiet
Mạng máy tính ›
4 – 6
Phong : B - 06.03
Tiêt Hệ điều hành
7—11 Phóng. A-03.01
''');
      expect(events, hasLength(2));
      expect(events.first['day'], '2026-12-06');
      expect(events.first['name'], 'Mạng máy tính');
      expect(events.first['slot'], '4-6');
      expect(events.first['room'], 'B-06.03');
      expect(events.last['name'], 'Hệ điều hành');
      expect(events.last['room'], 'A-03.01');
    },
  );

  test('Skips missing and invalid dates, incomplete and reversed periods', () {
    expect(
      parseSchedule('''
Thời khóa biểu
30/11/2026 đến 06/12/2026
Tiết A
1-3 Phòng: A-01
Thứ 5, 03/12/2026
Tiết B
7-4 Phòng: A-01
Tiết C
Thứ 6, 04/12/2026
1-3 Phòng: A-01
Thứ 7, 31/02/2026
Tiết D
1-3 Phòng: A-01
'''),
      isEmpty,
    );
  });
}
