import 'package:flutter/material.dart';
import 'platform_android.dart';

class MessageImport extends StatefulWidget {
  const MessageImport({
    super.key,
    required this.zone,
    required this.onSave,
    required this.now,
    required this.pickMoment,
    this.target,
  });

  final String zone, now;
  final Data Function(Data) onSave;
  final Future<List<String>?> Function(String, String) pickMoment;
  final Data? target;

  @override
  State<MessageImport> createState() => _MessageImportState();
}

class _MessageImportState extends State<MessageImport> {
  final driver = TextEditingController();
  final body = TextEditingController();
  late String moment = widget.now;
  String source = 'Quo', error = '';
  int? posted;
  bool saving = false;

  @override
  void dispose() {
    driver.dispose();
    body.dispose();
    super.dispose();
  }

  String deviceTime(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 16);

  Future<void> choosePreview() async {
    try {
      final items = await device.invokeListMethod<dynamic>('workPreviews', {
        'source': source,
      });
      if (!mounted) return;
      if (items == null) {
        final grant = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Quyền đọc thông báo'),
            content: const Text(
              'Android cấp quyền xem thông báo của nhiều ứng dụng. Yui chỉ lấy bản xem trước của Quo hoặc Google Chat khi bạn bấm chọn, bỏ qua Gmail. Chỉ tin bạn xác nhận mới được lưu trên PC.\n\nNếu được phép, bật Yui trong cài đặt Android, quay lại rồi bấm chọn lần nữa. Bạn có thể tắt quyền tại đó bất cứ lúc nào.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Dán thủ công'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Mở cài đặt'),
              ),
            ],
          ),
        );
        if (grant == true) await device.invokeMethod('notificationAccess');
        return;
      }
      if (items.isEmpty) {
        setState(
          () => error =
              'Không có thông báo $source phù hợp. Hãy kiểm tra ứng dụng gốc hoặc dán tin.',
        );
        return;
      }
      final chosen = await showDialog<Map>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('Thông báo $source'),
          children: [
            for (final item in items)
              ListTile(
                title: Text(
                  item['title'],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  "${deviceTime(item['posted_ms'])}\n${item['body']}",
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.pop(ctx, item),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      setState(() {
        posted = chosen['posted_ms'];
        body.text = chosen['body'];
        error = '';
      });
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Không đọc được thông báo. Bạn vẫn có thể dán tin.',
        );
    }
  }

  Future<void> save() async {
    if (saving) return;
    if (body.text.trim().isEmpty ||
        (widget.target == null && driver.text.trim().isEmpty)) {
      setState(() => error = 'Điền tài xế và nội dung tin nhắn.');
      return;
    }
    setState(() {
      saving = true;
      error = '';
    });
    final data = {
      'source': source,
      'body': body.text.trim(),
      if (widget.target == null)
        'driver': driver.text.trim()
      else
        'id': widget.target!['id'],
      if (posted != null)
        'posted_ms': posted
      else ...{
        'day': moment.split(' ').first,
        'clock': moment.split(' ').last,
        'zone': widget.zone,
      },
    };
    try {
      final result = widget.onSave(data);
      if (mounted) Navigator.pop(context, {...data, ...result});
    } catch (e) {
      if (mounted)
        setState(() {
          saving = false;
          error = e.toString().startsWith('Exception: ')
              ? e.toString().substring(11)
              : 'Chưa lưu được. Kiểm tra dữ liệu trên máy và thử lại.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(
        widget.target == null
            ? 'Nhập tin vào vụ mới'
            : "Thêm tin · ${widget.target!['driver']}",
      ),
      scrollable: true,
      content: SizedBox(
        width: 400,
        child: AbsorbPointer(
          absorbing: saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Quo', label: Text('Quo')),
                  ButtonSegment(
                    value: 'Google Chat',
                    label: Text('Google Chat'),
                  ),
                ],
                selected: {source},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() {
                  source = v.first;
                  error = '';
                }),
              ),
              TextButton.icon(
                onPressed: choosePreview,
                icon: const Icon(Icons.notifications_outlined),
                label: const Text('Chọn thông báo Android'),
              ),
              const SizedBox(height: 12),
              if (widget.target == null) ...[
                TextField(
                  controller: driver,
                  decoration: const InputDecoration(
                    labelText: 'Tài xế',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: body,
                minLines: 3,
                maxLines: 6,
                maxLength: 6000,
                decoration: const InputDecoration(
                  labelText: 'Nội dung tin nhắn',
                  hintText: 'Dán hoặc nhập nội dung',
                  border: OutlineInputBorder(),
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(
                  posted == null
                      ? 'Nhận · $moment · ${widget.zone}'
                      : 'Thông báo · ${deviceTime(posted!)} · giờ máy',
                ),
                onPressed: () async {
                  final dt = await widget.pickMoment(
                    'Giờ nhận · ${widget.zone}',
                    moment,
                  );
                  if (dt != null && mounted)
                    setState(() {
                      moment = dt.join(' ');
                      posted = null;
                    });
                },
              ),
              Text(
                posted == null
                    ? 'Chỉ lưu trên điện thoại này. Không gửi tin đi.'
                    : 'Kiểm tra tài khoản, nội dung và giờ nhận trong app gốc. Thông báo có thể bị cắt hoặc gộp.',
              ),
              if (error.isNotEmpty)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: saving ? null : save,
          child: Text(
            saving
                ? 'Đang lưu…'
                : widget.target == null
                ? 'Tạo vụ'
                : 'Lưu tin',
          ),
        ),
      ],
    ),
  );
}
