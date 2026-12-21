import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yui/main.dart';

class StateHttp extends HttpOverrides {
  final Map<String, dynamic> state;
  final List<Map<String, dynamic>> imports = [];
  StateHttp(this.state);
  @override
  HttpClient createHttpClient(SecurityContext? context) => Client(this);
}

class Client extends Fake implements HttpClient {
  final StateHttp server;
  Client(this.server);
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> postUrl(Uri uri) async => Request(server, uri.path);
  @override
  void close({bool force = false}) {}
}

class Request extends Fake implements HttpClientRequest {
  final StateHttp server;
  final String path;
  Request(this.server, this.path);
  @override
  final HttpHeaders headers = Headers();
  @override
  void write(Object? value) {
    if (path == '/import_message')
      server.imports.add(jsonDecode(value.toString()));
  }

  @override
  Future<HttpClientResponse> close() async => Response(
    path == '/import_message'
        ? {'id': 'test', 'received': '2025-01-01T00:00:00+00:00'}
        : server.state,
  );
}

class Headers extends Fake implements HttpHeaders {
  @override
  set contentType(ContentType? type) {}
}

class Response extends StreamView<List<int>> implements HttpClientResponse {
  Response(Map<String, dynamic> state)
    : super(Stream.value(utf8.encode(jsonEncode(state))));
  @override
  int get statusCode => 200;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('Android previews need a deliberate choice and confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final server = StateHttp({
      'today': '2025-01-01',
      'local_now': '2025-01-01 07:00',
      'zone': 'Asia/Ho_Chi_Minh',
      'settings': {},
      'cases': [],
      'events': [],
      'messages': [],
      'shifts': [],
      'timers': [],
    });
    bool allowed = false;
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('yui/device'), (
          call,
        ) async {
          calls.add(call.method);
          if (call.method == 'workPreviews' && allowed) {
            expect(call.arguments['source'], 'Google Chat');
            return [
              {'title': 'Team A', 'body': 'Test', 'posted_ms': 1735689600123},
            ];
          }
          return null;
        });
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      // The desk shows a continuous progress bar behind modal dialogs.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(target);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    await HttpOverrides.runWithHttpOverrides(() async {
      await tester.pumpWidget(const MaterialApp(home: Desk()));
      await tester.pumpAndSettle();
      await tap('Công việc');
      await tap('Nhập tin nhắn');
      expect(calls, isNot(contains('workPreviews')));
      await tap('Chọn thông báo Android');
      await tap('Dán thủ công');
      expect(calls, isNot(contains('notificationAccess')));
      await tap('Tạo vụ');
      expect(server.imports, isEmpty);
      await tap('Hủy');
      await tap('Nhập tin nhắn');
      await tap('Google Chat');
      allowed = true;
      await tap('Chọn thông báo Android');
      await tap('Team A');
      expect(find.text('Test'), findsOneWidget);
      expect(server.imports, isEmpty);
      await tester.enterText(find.byType(TextField).first, 'Alex');
      await tester.enterText(find.byType(TextField).last, 'Tin đã duyệt');
      await tap('Tạo vụ');
      expect(server.imports.single, {
        'driver': 'Alex',
        'body': 'Tin đã duyệt',
        'source': 'Google Chat',
        'posted_ms': 1735689600123,
      });
      expect(find.text('Đã tạo vụ từ Google Chat.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, server);
  });

  testWidgets(
    'Ten open carryovers stay folded; closed current cases remain on the desk',
    (tester) async {
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(
        const MethodChannel('yui/device'),
        (c) async => null,
      );
      final state = {
        'today': stamp,
        'local_now': '$stamp 10:00',
        'zone': 'Asia/Ho_Chi_Minh',
        'shifts': [],
        'timers': [],
        'messages': [],
        'settings': {},
        'events': [],
        'cases': [
          for (var n = 0; n < 10; n++)
            {
              'id': 'p$n',
              'past': true,
              'current': false,
              'status': 'Đang xử lý',
              'seen': 0,
              'driver': 'Tài xế $n',
              'summary': 'Flat tire',
              'local': '2024-01-10 07:00',
              'day': '2024-01-10',
            },
          {
            'id': 'done',
            'past': false,
            'current': true,
            'status': 'Đã xử lý',
            'seen': 1,
            'driver': 'Jane',
            'summary': 'Completed',
            'local': '$stamp 09:00',
            'day': stamp,
          },
        ],
      };
      await HttpOverrides.runWithHttpOverrides(() async {
        await tester.pumpWidget(const MaterialApp(home: Desk()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Công việc'));
        await tester.pumpAndSettle();
        expect(find.text('10+'), findsOneWidget);
        expect(find.text('Jane'), findsOneWidget);
        expect(find.text('Tài xế 0'), findsNothing);
        await tester.tap(find.text('Vụ còn từ ca trước'));
        await tester.pumpAndSettle();
        expect(find.text('Tài xế 0'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }, StateHttp(state));
    },
  );
}
