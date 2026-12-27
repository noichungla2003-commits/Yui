// A weekly schedule has a date heading, then pairs of course and period/room
// rows. The Android recognizer can also split a pair over several lines.
final _date = RegExp(r'(\d{1,2})[oO]?\s*[/.-]\s*(\d{1,2})\s*[/.-]\s*(\d{4})\b');
final _period = RegExp(
  r'^ti[eêéèẻẽẹếềểễệ]\p{M}*t[.:]?(?:\s+|$)',
  caseSensitive: false,
  unicode: true,
);
final _details = RegExp(
  r'(?:^|\s)(\d{0,2})\s*[-‐‑‒–—−]\s*(\d{1,2})\s*'
  r'ph[oòóỏõọôồốổỗộơờớởỡợö]\p{M}*ng\s*[:.]?\s*'
  r'([\p{L}\d_]+(?:\s*[-.]\s*[\p{L}\d_]+)*)',
  caseSensitive: false,
  unicode: true,
);

String? _calendarDay(RegExpMatch date) {
  final day = int.parse(date[1]!);
  final month = int.parse(date[2]!);
  final year = int.parse(date[3]!);
  final parsed = DateTime.utc(year, month, day);
  if (parsed.month != month || parsed.day != day) return null;
  return parsed.toIso8601String().substring(0, 10);
}

List<Map<String, dynamic>> parseSchedule(String text) {
  final events = <Map<String, dynamic>>[];
  String? day;
  var pending = '';
  for (final raw in text.split('\n')) {
    final line = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (line.isEmpty) continue;
    final dates = _date.allMatches(line);
    if (dates.isNotEmpty) {
      // Ignore the date range at the top and never reuse a previous day
      // if OCR produced an impossible date such as 31/02.
      day = dates.length == 1 ? _calendarDay(dates.first) : null;
      pending = '';
      continue;
    }
    if (day == null) continue;
    if (_period.hasMatch(line)) pending = '';
    final content = line.replaceFirst(_period, '');
    pending = '$pending $content'.trim();
    final detail = _details.firstMatch(pending);
    if (detail == null) continue;
    final name = pending
        .substring(0, detail.start)
        .replaceAll(RegExp(r'^[›> ]+|[›> ]+$'), '');
    pending = '';
    final start = int.tryParse(detail[1]!);
    final end = int.parse(detail[2]!);
    if (name.isEmpty ||
        end < 1 ||
        (start != null && (start < 1 || end < start)))
      continue;
    events.add({
      'day': day,
      'name': name,
      "slot": "${start ?? '?'}-$end",
      'room': detail[3]!.replaceAll(' ', ''),
      'kind': 'Lịch học',
    });
  }
  return events;
}
