import 'dart:async';
import 'message_import.dart';
import 'motion.dart';
import 'platform_android.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'assistant.dart' as helper;
import 'planner.dart' show wall;
import 'schedule_ocr.dart';
import 'legacy_import.dart';

final appearance = ValueNotifier((ThemeMode.system, 0xff755788));
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ValueListenableBuilder(
      valueListenable: appearance,
      builder: (context, style, _) {
        ThemeData theme(Brightness b) => ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Color(style.$2),
            brightness: b,
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              side: BorderSide(
                width: 1.8,
                color: ColorScheme.fromSeed(
                  seedColor: Color(style.$2),
                  brightness: b,
                ).outline,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
          cardTheme: const CardThemeData(elevation: 0),
        );
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Yui',
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          themeMode: style.$1,
          home: const Desk(),
        );
      },
    ),
  );
}

class Desk extends StatefulWidget {
  const Desk({super.key, this.store});
  final YuiStore? store;
  @override
  State<Desk> createState() => _Desk();
}

class _Desk extends State<Desk> {
  YuiStore? _store;
  YuiStore get store => _store!;
  int tab = 0;
  String? active;
  bool busy = false;
  String error = '';
  List<Data> events = [], cases = [], messages = [];
  Data settings = {};
  List<Data> shifts = [], timers = [];
  String zone = 'Asia/Ho_Chi_Minh',
      today = '',
      selected = '',
      localNow = '',
      historyDay = '';
  bool history = false, refreshing = false;
  DateTime month = DateTime.now();
  Timer? clockTick;
  final scheduled = <String, String>{};
  bool restored = false;
  @override
  void dispose() {
    clockTick?.cancel();
    if (widget.store == null) _store?.close();
    device.setMethodCallHandler(null);
    super.dispose();
  }

  bool flag(String k, [bool fallback = false]) =>
      settings[k] == null ? fallback : settings[k] == '1';
  final priority = RegExp(
    r'accident|injur|fire|blowout|flat (?:front |rear )?tire|broke down|breakdown|smoking|liftgate (?:stuck|failed)',
    caseSensitive: false,
  );
  @override
  void initState() {
    super.initState();
    _store = widget.store;
    clockTick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!busy && !refreshing) reload();
    });
    device.setMethodCallHandler((m) async {
      if (m.method == 'reminder') note(m.arguments.toString());
      if (m.method == 'opened') await open(m.arguments.toString());
    });
    reload().then((_) async {
      if (!mounted || error.isNotEmpty) return;
      final k = await device.invokeMethod<String>('launch');
      if (k != null) await open(k);
    });
  }

  void note(String s) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> reload() async {
    try {
      refreshing = true;
      String? deviceZone;
      try {
        deviceZone = await device.invokeMethod<String>('zone');
      } on MissingPluginException {
        deviceZone = null;
      }
      if (!mounted) return;
      if (_store == null) {
        final opened = await openStore();
        if (!mounted || _store != null) {
          opened.close();
          return;
        }
        _store = opened;
      }
      final r = store.state(deviceZone);

      if (!mounted) return;
      setState(() {
        events = List<Data>.from(r['events']);
        cases = List<Data>.from(r['cases']);
        messages = List<Data>.from(r['messages']);
        settings = Data.from(r['settings']);
        shifts = List<Data>.from(r['shifts']);
        timers = List<Data>.from(r['timers']);
        zone = r['zone'];
        if (selected.isEmpty || selected == today) selected = r['today'];
        today = r['today'];
        localNow = r['local_now'];
        error = '';
      });
      appearance.value = (
        switch (settings['theme']) {
          'Tối' => ThemeMode.dark,
          'Sáng' => ThemeMode.light,
          _ => ThemeMode.system,
        },
        int.tryParse(settings['color'] ?? '') ?? 0xff755788,
      );
      try {
        await syncAlarms();
      } on PlatformException {
        note('Đã đọc dữ liệu. Hãy kiểm tra quyền thông báo và lời nhắc.');
      }
    } catch (e) {
      if (mounted)
        setState(
          () => error =
              'Không đọc được dữ liệu trên điện thoại. Hãy kiểm tra bộ nhớ rồi bấm Thử lại.',
        );
    } finally {
      refreshing = false;
    }
  }

  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } catch (e) {
      note(e.toString());
    } finally {
      await reload();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<List<String>?> form(
    String title,
    List<String> labels,
    List<String> initial, {
    String save = 'Lưu',
  }) async {
    final values = [...initial];
    return showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < labels.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextFormField(
                    initialValue: values[i],
                    maxLines: 4,
                    minLines: 1,
                    onChanged: (v) => values[i] = v.trim(),
                    decoration: InputDecoration(
                      labelText: labels[i],
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Bỏ qua'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, values),
            child: Text(save),
          ),
        ],
      ),
    );
  }

  Future<void> alarm(
    String key,
    String title,
    String body, {
    DateTime? at,
    bool speak = false,
  }) => device.invokeMethod('alarm', {
    'key': key,
    'title': title,
    'body': body,
    'at': at?.millisecondsSinceEpoch ?? 0,
    'voice': speak,
  });
  Future<void> setting(String k, String v) async {
    store.setting(k, v);
    settings[k] = v;
  }

  Future<void> bells() async {
    final periods = ['1', '4', '7'];
    final v = await form(
      'Giờ nhắc theo tiết',
      periods.map((p) => 'Tiết $p · HH:mm').toList(),
      periods.map((p) => settings['period$p']?.toString() ?? '').toList(),
    );
    if (v == null) return;
    if (v.any(
      (s) =>
          s.isNotEmpty && !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(s),
    ))
      throw Exception('Giờ dùng định dạng HH:mm.');
    for (var i = 0; i < v.length; i++) {
      await setting('period${periods[i]}', v[i]);
    }
  }

  Future<void> edit(Data e) async {
    final keys = ['day', 'name', 'slot', 'room', 'kind'];
    final incomplete = e['slot']?.toString().startsWith('?-') == true;
    var values = keys.map((k) => e[k]?.toString() ?? '').toList();
    while (true) {
      final v = await form(
        incomplete
            ? 'Kiểm tra tiết bắt đầu còn thiếu'
            : 'Duyệt buổi trong lịch',
        [
          'Ngày · YYYY-MM-DD',
          'Tên môn hoặc ca',
          'Tiết hoặc giờ bắt đầu',
          'Phòng / địa điểm',
          'Loại lịch',
        ],
        values,
      );
      if (v == null) return;
      values = v;
      if (!incomplete ||
          (v[2].isNotEmpty && !v[2].contains('?') && !v[2].startsWith('-')))
        break;
    }
    final updated = {...e, ...Map.fromIterables(keys, values)};
    updated['zone'] =
        e['zone'] ?? (e['kind'] == 'Lịch học' ? 'Asia/Ho_Chi_Minh' : zone);
    store.saveEvent(updated);
  }

  Future<void> migrate() async {
    final choice = await choose(
      'Nhập bản sao demo.sqlite của Yui 0.2.2? Chỉ chọn tệp của bạn khi chưa có dữ liệu trên máy.',
      ['Hủy', 'Chọn tệp'],
    );
    if (choice != 'Chọn tệp') return;
    final path = await device.invokeMethod<String>('pickLegacy');
    if (path == null) return;
    try {
      if (!mounted) return;
      final count = importLegacy(store, path);
      note('Đã nhập $count bản ghi từ Yui 0.2.2.');
    } finally {
      await releaseTemporaryFile(path);
    }
  }

  Future<void> importImages() async {
    final paths = await device.invokeListMethod<String>('images') ?? [];
    for (final path in paths) {
      try {
        final text = await device.invokeMethod<String>('recognizeSchedule', {
          'path': path,
        });
        final rows = parseSchedule(text ?? '');
        if (rows.isEmpty) note('Chưa đọc được lịch từ ảnh này.');
        for (final row in rows) {
          await edit(row);
        }
      } finally {
        await releaseTemporaryFile(path);
      }
    }
  }

  Future<void> open(String id) async {
    if (id.startsWith('shift/')) {
      if (mounted)
        setState(() {
          tab = 1;
          active = null;
          history = false;
        });
      return;
    }
    if (id.startsWith('timer/')) {
      final t = timers.where((x) => 'timer/${x['id']}' == id).firstOrNull;
      if (t?['cid'] != null) {
        await open(t!['cid']);
      } else if (mounted) {
        setState(() => tab = 1);
      }
      return;
    }
    if (id.startsWith('event/')) {
      final item = events.where((e) => 'event/${e['id']}' == id).firstOrNull;
      if (mounted)
        setState(() {
          tab = 0;
          selected = item?['local_day'] ?? today;
        });
      return;
    }
    if (id.startsWith('unread/')) id = id.substring(7);
    try {
      final c = cases.where((x) => x['id'] == id).firstOrNull;
      if (c == null) return;
      store.review(id);
      await device.invokeMethod('dismiss', {'key': id});
      await device.invokeMethod('cancel', {'key': 'unread/$id'});
      if (c['seen'] == 0 &&
          flag('remind', true) &&
          priority.hasMatch(c['summary']) &&
          c['due'] == null &&
          c['status'] != 'Đã xử lý') {
        track(c, 'Đang xử lý', 15);
      }
      if (mounted)
        setState(() {
          active = id;
          tab = 1;
        });
      await reload();
    } catch (e) {
      note(e.toString());
    }
  }

  void track(Data c, String status, int minutes) {
    final due = DateTime.now().add(Duration(minutes: minutes));
    store.track(c['id'], status, due: due);
  }

  Future<void> addCase() async {
    final dt = await pickMoment('Thời điểm nhận tin', localNow);
    if (dt == null) return;
    final v = await form(
      'Mô phỏng tin tài xế · ${dt.join(' ')}',
      ['Tài xế', 'Tin nhắn'],
      ['Alex', 'Truck 104 has a flat front tire.'],
    );
    if (v == null) return;
    final r = store.importMessage({
      'driver': v[0],
      'body': v[1],
      'day': dt[0],
      'clock': dt[1],
      'zone': zone,
    }, demo: true);
    await offerEta(r['id'], v[0], v[1], dt);
    if (priority.hasMatch(v[1])) {
      await alarm(
        r['id'],
        'Tin ưu tiên từ ${v[0]}',
        v[1],
        speak: flag('voice'),
      );
      if (flag('unread', true)) {
        await alarm(
          'unread/${r['id']}',
          'Tin chưa xác nhận · ${v[0]}',
          v[1],
          at: DateTime.now().add(const Duration(minutes: 5)),
        );
      }
    }
  }

  Future<void> importMessage([Data? target]) async {
    if (localNow.isEmpty || error.isNotEmpty) {
      await reload();
      if (!mounted || error.isNotEmpty) return;
    }
    final result = await showDialog<Data>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MessageImport(
        zone: zone,
        onSave: store.importMessage,
        now: localNow,
        pickMoment: pickMoment,
        target: target,
      ),
    );
    if (result == null || !mounted) return;
    note(
      target == null
          ? 'Đã tạo vụ từ ${result['source']}.'
          : 'Đã thêm tin vào vụ.',
    );
    try {
      await offerEta(
        result['id'],
        target?['driver'] ?? result['driver'],
        result['body'],
        null,
        received: result['received'],
      );
    } catch (e) {
      note('Đã lưu tin. Chưa đặt được hẹn ETA. $e');
    }
    if (target != null && flag('summary') && mounted) {
      final suggestion = await helper.assist(
        target,
        [
          ...messages,
          {...result, 'cid': result['id']},
        ],
        {'task': 'Write sheet summary'},
      );
      if (mounted) await report(target, suggestion);
    }
  }

  Future<void> report(Data c, [String? ai]) async {
    final v = await form(
      'Bản nháp cho Sheet',
      ['Shift Summary / Key Events', 'Required Follow-Up / Owner'],
      [ai ?? c['summary'], c['owner']],
    );
    if (v != null) store.report(c['id'], v[0], v[1]);
  }

  Future<void> assist(Data c, String task) async {
    String draft = c['summary'];
    if (task == 'Refine English reply') {
      final v = await form(
        'Sửa tiếng Anh',
        ['Câu bạn vừa viết'],
        [''],
        save: 'Refine',
      );
      if (v == null) return;
      draft = v[0];
    }
    bool useModel = false;
    if (helper.modelConfigured) {
      final selection = await choose(
        'Dùng mẫu trên máy hay gửi tên tài xế, trạng thái, tin nhắn và bản nháp của vụ này đến ${helper.modelHost}?',
        ['Dùng mẫu ngoại tuyến', 'Gửi tới ${helper.modelHost}'],
      );
      if (selection == null) return;
      useModel = selection.startsWith('Gửi tới ');
    }
    final text = await helper.assist(c, messages, {
      'task': task,
      'draft': draft,
      'useModel': useModel,
    });
    if (!mounted) return;
    if (task == 'Suggest one unresolved follow-up') {
      if (text.trim().toUpperCase() == 'NONE') {
        note('Yui chưa tìm thấy việc mới cần hỏi.');
        return;
      }
      final v = await form(
        'Duyệt lời nhắc',
        ['Câu hỏi tiếp theo', 'Sau bao nhiêu phút?'],
        [text, '15'],
        save: 'Đặt nhắc',
      );
      if (v != null) {
        final m = int.tryParse(v[1]);
        if (m == null || m < 1 || m > 10080)
          throw Exception('Chọn từ 1 phút đến 7 ngày.');
        track(c, v[0], m);
      }
      return;
    }
    if (task == 'Write sheet summary') {
      await report(c, text);
      return;
    }
    final v = await form(
      'Đề xuất của Yui',
      ['Duyệt nội dung'],
      [text],
      save: 'Sao chép',
    );
    if (v != null) await Clipboard.setData(ClipboardData(text: v[0]));
  }

  Future<void> openService(String name) async {
    try {
      await launchService(name);
    } catch (e) {
      note('Không mở được ứng dụng. ${e.toString()}');
    }
  }

  List<Widget> serviceButtons() => [
    OutlinedButton.icon(
      onPressed: () => openService('quo'),
      icon: const Icon(Icons.open_in_new, size: 16),
      label: const Text('Mở Quo'),
    ),
    OutlinedButton.icon(
      onPressed: () => openService('chat'),
      icon: const Icon(Icons.open_in_new, size: 16),
      label: const Text('Mở Google Chat'),
    ),
  ];

  Widget btn(String name, Future<void> Function() f) =>
      OutlinedButton(onPressed: busy ? null : () => run(f), child: Text(name));
  Widget buttons(List<Widget> list) =>
      Wrap(spacing: 8, runSpacing: 3, children: list);
  Widget heading(String s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text(s, style: Theme.of(context).textTheme.titleLarge),
  );
  Widget toggle(String k, String label, [bool defaultValue = false]) =>
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 2),
        title: Text(label),
        value: flag(k, defaultValue),
        onChanged: busy ? null : (b) => run(() => setting(k, b ? '1' : '0')),
      );
  String iso(DateTime d) => d.toIso8601String().substring(0, 10);
  String dateLabel(String d) => d.length >= 10
      ? '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}'
      : d;
  String when(dynamic stamp) =>
      stamp == null ? '' : '${dateLabel(stamp)} · ${stamp.substring(11, 16)}';
  String get day => selected.isEmpty ? iso(DateTime.now()) : selected;
  Future<List<String>?> pickMoment(String title, String initial) async {
    final start = DateTime.tryParse(initial) ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      helpText: title,
      initialDate: start,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      helpText: title,
      initialTime: TimeOfDay.fromDateTime(start),
    );
    if (time == null) return null;
    return [
      iso(date),
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
    ];
  }

  Future<String?> choose(String title, List<String> values) =>
      showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: values
              .map(
                (v) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, v),
                  child: Text(v),
                ),
              )
              .toList(),
        ),
      );

  Future<void> manageShifts() async {
    final options = [
      '+ Thêm ca làm',
      ...shifts.map((s) => "${when(s['from_local'])} – ${when(s['to_local'])}"),
    ];
    final choice = await choose('Ca làm', options);
    if (choice == null) return;
    final index = options.indexOf(choice);
    if (index == 0) {
      await editShift();
      return;
    }
    await modify({...shifts[index - 1], 'shift': true, 'title': choice});
  }

  Future<void> editShift([Data? shift]) async {
    final zoneName = shift?['zone'] ?? zone;
    String date = shift?['home_day'] ?? day,
        begin = shift?['begin'] ?? '',
        end = shift?['finish'] ?? '',
        mode = shift?['mode'] ?? 'Tự động',
        weeks = '1';
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Future<void> clock(bool first) async {
            final value = first ? begin : end;
            final parts = value.split(':');
            final picked = await showTimePicker(
              context: ctx,
              initialTime: value.isEmpty
                  ? TimeOfDay.now()
                  : TimeOfDay(
                      hour: int.parse(parts[0]),
                      minute: int.parse(parts[1]),
                    ),
            );
            if (picked == null || !ctx.mounted) return;
            final text =
                '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
            update(() {
              if (first) {
                begin = text;
              } else {
                end = text;
              }
            });
          }

          return AlertDialog(
            title: const Text('Ca làm'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(zoneName),
                  ListTile(
                    leading: const Icon(Icons.calendar_today_outlined),
                    title: Text(dateLabel(date)),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: DateTime.parse(date),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (d != null && ctx.mounted) update(() => date = iso(d));
                    },
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => clock(true),
                          child: Text(begin.isEmpty ? 'Bắt đầu' : begin),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => clock(false),
                          child: Text(end.isEmpty ? 'Kết thúc' : end),
                        ),
                      ),
                    ],
                  ),
                  if (end.isNotEmpty && end.compareTo(begin) < 0)
                    const Text('Kết thúc vào ngày hôm sau'),
                  DropdownButtonFormField<String>(
                    initialValue: mode,
                    decoration: const InputDecoration(labelText: 'Nhãn buổi'),
                    items: [
                      for (final m in [
                        'Tự động',
                        'Sáng',
                        'Trưa',
                        'Chiều',
                        'Tối',
                        'Ẩn',
                      ])
                        DropdownMenuItem(value: m, child: Text(m)),
                    ],
                    onChanged: (v) => update(() => mode = v ?? 'Tự động'),
                  ),
                  if (shift == null)
                    TextFormField(
                      initialValue: '1',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Lặp hằng tuần · số tuần',
                      ),
                      onChanged: (v) => weeks = v,
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: begin.isEmpty || end.isEmpty || begin == end
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('Lưu ca'),
              ),
            ],
          );
        },
      ),
    );
    if (save == true)
      store.planner.saveShift({
        'id': shift?['id'],
        'day': date,
        'begin': begin,
        'finish': end,
        'weeks': weeks,
        'mode': mode,
        'zone': zoneName,
      });
  }

  Future<void> newTimer([Data? c]) async {
    final v = await form(
      'Bộ hẹn giờ',
      ['Nhắc bạn việc gì?'],
      [c == null ? '' : 'Xác nhận mechanic đã đến · ${c['driver']}'],
    );
    if (v == null) return;
    final at = await pickMoment('Thời điểm thông báo · $zone', localNow);
    if (at == null) return;
    store.planner.timer({
      'name': v[0],
      'day': at[0],
      'clock': at[1],
      'zone': zone,
      'cid': c?['id'],
    });
  }

  Future<void> offerEta(
    String cid,
    String driver,
    String text,
    List<String>? stamp, {
    String? received,
  }) async {
    if (!RegExp(r'\bETA\b', caseSensitive: false).hasMatch(text)) return;
    final base = received != null
        ? DateTime.parse(received)
        : stamp == null
        ? DateTime.now()
        : wall(stamp.first, stamp.last, zone);
    for (final o in store.planner.etaOptions(text, base, zone)) {
      final v = await form(
        'Hẹn theo ETA · ${o['zone']}',
        ['Tên lời nhắc', 'Ngày (YYYY-MM-DD)', 'Giờ đến (HH:mm)'],
        ['Xác nhận đã đến · $driver', o['day'], o['clock']],
        save: 'Đặt hẹn',
      );
      if (v != null)
        store.planner.timer({
          'name': v[0],
          'day': v[1],
          'clock': v[2],
          'zone': o['zone'],
          'cid': cid,
        });
    }
  }

  Future<void> timerList() async {
    final future = timers
        .where((t) => DateTime.parse(t['due']).isAfter(DateTime.now()))
        .toList();
    final selection = await choose('Bộ hẹn giờ', [
      '+ Đặt hẹn giờ',
      ...future.map((t) => "${when(t['local'])} · ${t['name']}"),
    ]);
    if (selection == null) return;
    if (selection.startsWith('+')) {
      await newTimer();
      return;
    }
    final t = future.firstWhere(
      (t) => "${when(t['local'])} · ${t['name']}" == selection,
    );
    if (await choose('Hủy lời nhắc này?', ['Giữ lại', 'Hủy hẹn giờ']) ==
        'Hủy hẹn giờ')
      store.deleteTimer(t['id']);
  }

  Future<void> syncAlarms() async {
    // A reboot or force-stop clears AlarmManager but can leave our cache intact.
    // Re-register future reminders once per app launch with the same keys.
    final firstLoad = !restored;
    if (firstLoad) {
      try {
        final old = await device.invokeMapMethod<String, String>('alarmCache');
        scheduled.addAll(old ?? {});
      } on MissingPluginException {}
    }
    final previous = Map<String, String>.from(scheduled);
    final keep = <String>{};
    final now = DateTime.now();
    Future<void> plan(
      String key,
      String title,
      String body,
      DateTime at,
    ) async {
      if (!at.isAfter(now)) return;
      keep.add(key);
      final signature = '${at.millisecondsSinceEpoch}|$title|$body';
      if (firstLoad || scheduled[key] != signature) {
        await alarm(key, title, body, at: at);
        scheduled[key] = signature;
      }
    }

    for (final c in cases) {
      if (c['due'] != null && c['status'] != 'Đã xử lý') {
        await plan(
          c['id'],
          'Theo dõi · ${c['driver']}',
          c['status'] == 'Đang xử lý'
              ? 'Kiểm tra tiến độ · ${c['summary']}'
              : c['status'],
          DateTime.parse(c['due']),
        );
      }
    }
    for (final e in events) {
      if (e['at'] != null)
        await plan(
          'event/${e['id']}',
          e['name'],
          e['room'],
          DateTime.parse(e['at']),
        );
    }
    for (final t in timers) {
      await plan(
        'timer/${t['id']}',
        'Yui · Đến giờ',
        t['name'],
        DateTime.parse(t['due']),
      );
    }
    for (final s in shifts) {
      final start = DateTime.parse(s['start']);
      final pending = cases
          .where(
            (c) =>
                c['status'] != 'Đã xử lý' &&
                c['received'] != null &&
                DateTime.parse(c['received']).isBefore(start),
          )
          .length;
      await plan(
        'shift/${s['id']}',
        'Bắt đầu ca làm',
        pending == 0
            ? 'Ca làm của bạn đã bắt đầu.'
            : 'Còn $pending vụ từ ca trước.',
        start,
      );
    }
    for (final key in scheduled.keys.toList()) {
      if (!keep.contains(key)) {
        if (int.parse(scheduled[key]!.split('|').first) >
            now.millisecondsSinceEpoch)
          await device.invokeMethod('cancel', {'key': key});
        scheduled.remove(key);
      }
    }
    if (previous.length != scheduled.length ||
        scheduled.entries.any((e) => previous[e.key] != e.value)) {
      await device.invokeMethod('storeAlarmCache', scheduled);
    }
    restored = true;
  }

  Future<void> timeZone() async {
    final z = await choose('Quốc gia / múi giờ', [
      'Tự động theo thiết bị',
      'Việt Nam · Asia/Ho_Chi_Minh',
      'Singapore · Asia/Singapore',
      'Mỹ · America/Los_Angeles',
      'Mỹ · America/Chicago',
      'Múi giờ IANA khác…',
    ]);
    if (z == null) return;
    String value = '';
    if (z.contains(' · ')) {
      value = z.split(' · ').last;
    } else if (z.endsWith('…')) {
      final v = await form('Múi giờ IANA', ['Tên múi giờ'], [zone]);
      if (v == null) return;
      value = v.first;
    }
    await setting('zone', value);
  }

  Widget drawerItem(
    String label,
    Future<void> Function() f, {
    IconData? icon,
  }) => ListTile(
    leading: icon == null ? null : Icon(icon),
    title: Text(label),
    onTap: () {
      Navigator.pop(context);
      run(f);
    },
  );
  Widget menu() => Drawer(
    width: 300,
    child: SafeArea(
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(22),
            child: Text(
              tab == 0 ? 'Lịch cá nhân' : 'Công việc',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          if (tab == 0)
            ExpansionTile(
              title: const Text('Điều chỉnh lịch'),
              leading: const Icon(Icons.tune),
              children: [
                drawerItem('Nhập ảnh lịch', importImages),
                drawerItem(
                  'Thêm lịch',
                  () => edit({'day': day, 'kind': 'Lịch học'}),
                ),
                drawerItem('Giờ theo tiết', bells),
              ],
            ),
          if (tab == 1)
            drawerItem('Ca làm', manageShifts, icon: Icons.work_outline),
          drawerItem('Quốc gia / múi giờ', timeZone, icon: Icons.public),
          if (tab == 1) ...[
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('Lịch sử'),
              onTap: () {
                Navigator.pop(context);
                setState(() {
                  history = true;
                  active = null;
                  historyDay = today;
                  month = DateTime.tryParse(today) ?? DateTime.now();
                });
              },
            ),
            drawerItem('Bộ hẹn giờ', timerList, icon: Icons.timer_outlined),
            ExpansionTile(
              leading: const Icon(Icons.notifications_none),
              title: const Text('Cài đặt công việc'),
              children: [
                toggle('voice', 'Đọc cảnh báo ưu tiên'),
                toggle('unread', 'Nhắc tin chưa đọc', true),
                toggle('summary', 'Gợi ý tóm tắt khi có cập nhật'),
                toggle('remind', 'Nhắc kiểm tra vụ đã xem', true),
              ],
            ),
          ],
          ExpansionTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Giao diện'),
            children: [
              drawerItem('Sáng / tối', () async {
                final v = await choose('Chế độ', [
                  'Theo hệ thống',
                  'Sáng',
                  'Tối',
                ]);
                if (v != null) await setting('theme', v);
              }),
              drawerItem('Màu chủ đạo', () async {
                final colors = {
                  'Tím hoa cà': 0xff755788,
                  'Xanh ngọc': 0xff186b5a,
                  'Hồng đất': 0xffa24a61,
                  'Xanh biển': 0xff285fa1,
                };
                final v = await choose('Màu chủ đạo', colors.keys.toList());
                if (v != null) await setting('color', colors[v].toString());
              }),
              drawerItem('Ảnh nền', () async {
                final v = await choose('Ảnh nền', [
                  'Trơn',
                  'Đồi sương',
                  'Hoàng hôn',
                  'Chọn ảnh từ máy',
                ]);
                if (v == null) return;
                if (v == 'Chọn ảnh từ máy') {
                  final files =
                      await device.invokeListMethod<String>('images') ?? [];
                  if (files.isEmpty) return;
                  final path = await device.invokeMethod<String>('wallpaper', {
                    'path': files.first,
                  });
                  if (path != null) await setting('background', path);
                } else {
                  await setting('background', v);
                }
              }),
            ],
          ),
          if (events.isEmpty &&
              cases.isEmpty &&
              shifts.isEmpty &&
              timers.isEmpty)
            drawerItem(
              'Nhập dữ liệu 0.2.2',
              migrate,
              icon: Icons.file_open_outlined,
            ),
        ],
      ),
    ),
  );
  List<Data> dayItems(String d) {
    final items = <Data>[];
    for (final e in events.where((e) => (e['local_day'] ?? e['day']) == d)) {
      items.add({
        ...e,
        'time': e['clock'] ?? '',
        'sort': e['at'] ?? '',
        'title': e['name'],
        'sub': '${e['kind']} · ${e['room']}',
        'shift': false,
      });
    }
    items.sort((a, b) {
      final x = a['sort'].toString(), y = b['sort'].toString();
      if (x.isEmpty && y.isEmpty)
        return (int.tryParse(a['slot'].toString().split('-').first) ?? 99)
            .compareTo(
              int.tryParse(b['slot'].toString().split('-').first) ?? 99,
            );
      if (x.isEmpty) return 1;
      if (y.isEmpty) return -1;
      return DateTime.parse(x).compareTo(DateTime.parse(y));
    });
    return items;
  }

  Widget caption(String s) => Text(
    s,
    style: Theme.of(context).textTheme.labelLarge?.copyWith(
      color: Theme.of(context).colorScheme.primary,
    ),
  );
  Future<void> modify(Data e) async {
    final v = await choose(e['title'], ['Chỉnh sửa', 'Xóa']);
    if (v == 'Chỉnh sửa') {
      if (e['shift'] == true) {
        await editShift(e);
      } else {
        await edit(e);
      }
    }
    if (v == 'Xóa' &&
        await choose('Xóa mục này?', ['Giữ lại', 'Xóa']) == 'Xóa') {
      if (e['shift'] == true) {
        store.deleteShift(e['id']);
      } else {
        store.deleteEvent(e['id']);
      }
      if (e['shift'] != true)
        await device.invokeMethod('cancel', {'key': 'event/${e['id']}'});
    }
  }

  List<Widget> calendar() {
    final chosen = DateTime.parse(day);
    final monday = chosen.subtract(Duration(days: chosen.weekday - 1));
    final items = dayItems(day);
    final now = DateTime.now();
    final next = items
        .where(
          (e) =>
              e['sort'] != '' &&
              (DateTime.parse(e['sort']).isAfter(now) ||
                  (e['shift'] == true &&
                      DateTime.parse(e['end']).isAfter(now))),
        )
        .firstOrNull;
    final hero = day == today
        ? (next ?? items.where((e) => e['sort'] == '').firstOrNull)
        : items.firstOrNull;
    return [
      Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => setState(
              () => selected = iso(chosen.subtract(const Duration(days: 7))),
            ),
          ),
          Expanded(
            child: Center(
              child: TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: chosen,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (d != null && mounted) setState(() => selected = iso(d));
                },
                child: Text('Tháng ${chosen.month} · ${chosen.year}'),
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => selected = today),
            child: const Text('Hôm nay'),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: () => setState(
              () => selected = iso(chosen.add(const Duration(days: 7))),
            ),
          ),
        ],
      ),
      Row(
        children: List.generate(7, (i) {
          final d = monday.add(Duration(days: i));
          final sel = iso(d) == day;
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => selected = iso(d)),
              child: AnimatedContainer(
                duration: motionDuration(context, 180),
                curve: Curves.easeOutCubic,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: sel
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                ),
                child: Column(
                  children: [
                    Text(
                      i == 6 ? 'CN' : 'T${i + 2}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                    Text(
                      '${d.day}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      dayItems(iso(d)).isEmpty ? ' ' : '•',
                      style: const TextStyle(height: .7),
                    ),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
      const SizedBox(height: 16),
      Card(
        color: Theme.of(context).colorScheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    caption(
                      hero == null
                          ? 'Ngày ${dateLabel(day)}'
                          : day != today
                          ? 'Đầu ngày'
                          : hero['shift'] == true &&
                                !DateTime.parse(hero['start']).isAfter(now)
                          ? 'Đang trong ca'
                          : 'Tiếp theo',
                    ),
                    const SizedBox(height: 6),
                    Text(
                      hero?['title'] ??
                          (items.isEmpty ? 'Ngày trống' : 'Xem lịch bên dưới'),
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (hero != null)
                      Text(
                        [
                          if (hero['shift'] != true)
                            (hero['time'] == ''
                                ? 'Tiết ${hero['slot']}'
                                : hero['time']),
                          hero['sub'],
                        ].join(' · '),
                      ),
                  ],
                ),
              ),
              Sparkle(
                key: ValueKey(day),
                child: Image.asset('assets/yui.png', width: 58),
              ),
            ],
          ),
        ),
      ),
      heading('Trong ngày'),
      for (var i = 0; i < items.length; i++)
        timelineEntry(items[i], i == 0, i == items.length - 1),
    ];
  }

  Widget timelineEntry(Data e, bool first, bool last) {
    final colors = Theme.of(context).colorScheme;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 52,
            child: Center(
              child: Text(
                e['time'] == '' ? 'T${e['slot']}' : e['time'],
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
          SizedBox(
            width: 18,
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: 2,
                    color: first ? null : colors.outlineVariant,
                  ),
                ),
                Icon(
                  Icons.circle,
                  size: 9,
                  color: e['shift'] == true ? colors.tertiary : colors.primary,
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: last ? null : colors.outlineVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Card(
              child: ListTile(
                onTap: () => run(() => modify(e)),
                title: Text(e['title']),
                subtitle: Text(e['sub']),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget caseCard(Data c) {
    final closed = c['status'] == 'Đã xử lý', seen = c['seen'] == 1;
    final color = closed
        ? Colors.green
        : seen
        ? Colors.amber.shade800
        : Colors.red;
    return Card(
      child: ListTile(
        onTap: () => run(() => open(c['id'])),
        title: Row(
          children: [
            Expanded(child: Text(c['driver'])),
            Tooltip(
              message: closed
                  ? 'Đã xử lý'
                  : seen
                  ? 'Đang xử lý'
                  : 'Chưa đọc',
              child: Icon(Icons.circle, color: color, size: 12),
            ),
          ],
        ),
        subtitle: Text(
          "${when(c['local'])} · ${closed
              ? 'Đã xử lý'
              : seen
              ? 'Đang xử lý'
              : 'Chưa đọc'}\n${c['summary']}",
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }

  List<Widget> workPage() {
    final old = cases
        .where((c) => c['past'] == true && c['status'] != 'Đã xử lý')
        .toList();
    final current = cases.where((c) => c['current'] == true).toList();
    return [
      FilledButton.icon(
        onPressed: busy ? null : () => run(() => importMessage()),
        icon: const Icon(Icons.add_comment_outlined),
        label: const Text('Nhập tin nhắn'),
      ),
      buttons(serviceButtons()),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: busy ? null : () => run(addCase),
          icon: const Icon(Icons.science_outlined, size: 18),
          label: const Text('Mô phỏng tin tài xế'),
        ),
      ),
      if (old.isNotEmpty)
        Card(
          child: ExpansionTile(
            title: const Text('Vụ còn từ ca trước'),
            trailing: Badge(
              label: Text(old.length >= 10 ? '10+' : '${old.length}'),
            ),
            children: old.map(caseCard).toList(),
          ),
        ),
      heading('Vụ trong ca'),
      if (current.isEmpty) const Text('Chưa có vụ nào trong ca này.'),
      ...current.map(caseCard),
    ];
  }

  List<Widget> archive() {
    final first = DateTime(month.year, month.month, 1),
        days = DateTime(month.year, month.month + 1, 0).day;
    return [
      Row(
        children: [
          IconButton(
            onPressed: () => setState(() => history = false),
            icon: const Icon(Icons.arrow_back),
          ),
          IconButton(
            onPressed: () =>
                setState(() => month = DateTime(month.year, month.month - 1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Center(child: Text('Tháng ${month.month}/${month.year}')),
          ),
          IconButton(
            onPressed: () =>
                setState(() => month = DateTime(month.year, month.month + 1)),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      Row(
        children: [
          for (final s in ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'])
            Expanded(child: Center(child: Text(s))),
        ],
      ),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (int i = 1; i < first.weekday; i++) const SizedBox(),
          for (var i = 1; i <= days; i++)
            Builder(
              builder: (_) {
                final d = iso(DateTime(month.year, month.month, i));
                return InkWell(
                  onTap: () => setState(() => historyDay = d),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: historyDay == d
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                    ),
                    child: Center(
                      child: Text(
                        '$i${cases.any((c) => c['day'] == d) ? '•' : ''}',
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      heading(dateLabel(historyDay)),
      if (!cases.any((c) => c['day'] == historyDay))
        const Text('Chưa có vụ nào.'),
      ...cases.where((c) => c['day'] == historyDay).map(caseCard),
    ];
  }

  List<Widget> details(Data c) => [
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => setState(() => active = null),
        icon: const Icon(Icons.arrow_back),
        label: const Text('Các vụ trong ca'),
      ),
    ),
    heading(c['driver']),
    if (c['status'] == 'Đã xử lý')
      Row(
        children: [
          const Sparkle(child: Icon(Icons.check_circle, color: Colors.green)),
          const SizedBox(width: 10),
          Text(c['status']),
        ],
      )
    else
      Text(c['status']),
    if (c['local'] != null) Text('Nhận · ${when(c['local'])}'),
    if (c['closed_local'] != null)
      Text('Hoàn tất · ${when(c['closed_local'])}'),
    for (final m in messages.where((m) => m['cid'] == c['id']))
      Card(
        child: ListTile(
          title: Text(m['body']),
          subtitle: Text("${m['source']} · ${when(m['local'])}"),
        ),
      ),
    buttons([
      if (c['status'] != 'Đã xử lý')
        btn('Thêm tin nhắn', () => importMessage(c)),
      ...serviceButtons(),
      btn('Hẹn giờ / ETA', () => newTimer(c)),
      btn('Hẹn theo dõi', () async {
        final v = await form(
          'Nhắc lại',
          ['Việc đang chờ', 'Sau bao nhiêu phút?'],
          ['Chờ ETA', '15'],
        );
        if (v == null) return;
        final n = int.tryParse(v[1]);
        if (n == null || n < 1 || n > 10080)
          throw Exception('Chọn 1 phút đến 7 ngày.');
        track(c, v[0], n);
      }),
      btn('Đóng vụ', () async {
        store.track(c['id'], 'Đã xử lý');
        await device.invokeMethod('cancel', {'key': c['id']});
      }),
    ]),
    heading('Report từng vụ'),
    Text(c['summary']),
    Text('Owner · ${c['owner']}'),
    if (c['submitted'] != null) Text('Submitted · ${c['submitted']}'),
    buttons([
      btn('Sửa nháp', () => report(c)),
      btn(
        helper.modelConfigured ? 'AI viết report' : 'Gợi ý report',
        () => assist(c, 'Write sheet summary'),
      ),
      btn('Soạn cho tài xế', () => assist(c, 'Draft reply to driver')),
      btn('Sửa tiếng Anh', () => assist(c, 'Refine English reply')),
      btn(
        'Tin cho quản lý',
        () => assist(c, 'Write a brief Google Chat update to management'),
      ),
      btn(
        'Còn cần hỏi gì?',
        () => assist(c, 'Suggest one unresolved follow-up'),
      ),
      if (c['submitted'] == null)
        btn('Nộp vào demo', () async {
          store.report(c['id'], c['summary'], c['owner'], submit: true);
        })
      else
        btn('Chép 3 ô O–Q', () async {
          await Clipboard.setData(
            ClipboardData(
              text: [c['summary'], c['owner'], c['submitted']]
                  .map(
                    (v) => v.toString().replaceAll(RegExp(r'[\n\t\r]+'), ' '),
                  )
                  .join('\t'),
            ),
          );
          note('Đã chép dòng report.');
        }),
    ]),
  ];
  @override
  Widget build(BuildContext context) {
    final c = cases.where((c) => c['id'] == active).firstOrNull;
    final bg = settings['background'] as String?;
    ImageProvider? photo;
    if (bg == 'Đồi sương' || bg == 'Hoàng hôn') {
      photo = AssetImage(
        bg == 'Đồi sương' ? 'assets/mist.jpg' : 'assets/dusk.jpg',
      );
    } else if (bg != null && bg != 'Trơn') {
      photo = customWallpaper(bg);
    }
    return Scaffold(
      drawer: localNow.isEmpty ? null : menu(),
      appBar: AppBar(
        title: Text(
          tab == 0
              ? 'Lịch cá nhân'
              : history && c == null
              ? 'Lịch sử'
              : 'Công việc',
        ),
      ),
      body: Stack(
        children: [
          if (photo != null)
            Positioned.fill(
              child: Opacity(
                opacity: .32,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                  child: Image(image: photo, fit: BoxFit.cover),
                ),
              ),
            ),
          PageEntrance(
            key: ValueKey((tab, history, c?['id'])),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (busy) const LinearProgressIndicator(),
                if (error.isNotEmpty)
                  ListTile(
                    title: Text(error),
                    trailing: TextButton(
                      onPressed: reload,
                      child: const Text('Thử lại'),
                    ),
                  ),
                if (localNow.isEmpty) ...[
                  if (error.isEmpty) const LinearProgressIndicator(),
                ] else if (tab == 0)
                  ...calendar()
                else if (c != null)
                  ...details(c)
                else if (history)
                  ...archive()
                else
                  ...workPage(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() {
          tab = i;
          history = false;
          active = null;
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            label: 'Lịch cá nhân',
          ),
          NavigationDestination(
            icon: Icon(Icons.work_outline),
            label: 'Công việc',
          ),
        ],
      ),
    );
  }
}
