import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yui/assistant.dart';

const incident = {
  'id': 'A',
  'driver': 'An',
  'summary': 'Truck 0014 has a flat tire.',
  'status': 'Đang xử lý',
  'owner': 'private-owner',
};
const messages = [
  {'source': 'Quo', 'cid': 'A', 'body': 'Truck 0014 has a flat tire.'},
  {'source': 'Google Chat', 'cid': 'A', 'body': 'Mechanic ETA 18:30 PT'},
  {'source': 'Quo', 'cid': 'A', 'body': 'Thanks!'},
  {'source': 'Quo', 'cid': 'B', 'body': 'Another truck'},
];
const report = 'Write sheet summary';
const followUp = 'Suggest one unresolved follow-up';

void main() {
  test(
    'Reports preserve the driver’s figures, attribution and latest ETA',
    () async {
      final result = await assist(incident, messages, {'task': report});
      expect(
        result,
        'Truck 0014 has a flat tire.\nGoogle Chat — Mechanic ETA 18:30 PT',
      );
      final saved = {...incident, 'summary': result};
      expect(await assist(saved, messages, {'task': report}), result);
    },
  );

  test(
    'A thank you leaves the case open and never discloses another case',
    () async {
      final update = await assist(incident, messages, {
        'task': 'Write a brief Google Chat update to management',
      });
      expect(update, contains('An · Open'));
      expect(update, isNot(contains('Another truck')));
      expect(
        await assist(incident, messages, {'task': followUp}),
        contains('ETA'),
      );
    },
  );

  test(
    'Driver response after arrival asks about next steps, closed cases stop follow-ups',
    () async {
      final reply = await assist(
        incident,
        [
          ...messages,
          {'body': 'Mechanic is here', 'source': 'Quo'},
        ],
        {'task': 'Draft reply to driver'},
      );
      expect(reply, startsWith('Hi An'));
      expect(reply, contains('next steps'));
      expect(reply, isNot(contains('ETA')));
      final done = {...incident, 'status': 'Đã xử lý'};
      expect(await assist(done, messages, {'task': followUp}), 'NONE');
    },
  );

  test(
    'Light English edits preserve store number, time and punctuation',
    () async {
      const task = 'Refine English reply';
      expect(
        await assist(incident, messages, {
          'task': task,
          'draft': '  can you   confirm the eta for store 003 at 10:30 PT  ',
        }),
        'Can you confirm the ETA for store 003 at 10:30 PT?',
      );
      expect(
        await assist(incident, messages, {
          'task': task,
          'draft': 'pls let me know when i can call.',
        }),
        'Please let me know when I can call.',
      );
      await expectLater(
        assist(incident, messages, {'task': task, 'draft': ' '}),
        throwsException,
      );
    },
  );

  test(
    'Model cannot invent numbers, remove leading zeros or prematurely close a case',
    () {
      for (final bad in [
        'Truck 999',
        'Truck 14',
        'Case is closed.',
        'No further action needed.',
        ' ',
      ]) {
        expect(
          () => validateModelDraft(bad, [incident['summary']!], closed: false),
          throwsException,
        );
      }
      expect(
        validateModelDraft(' Truck 0014 ', [
          incident['summary']!,
        ], closed: false),
        'Truck 0014',
      );
      expect(
        validateModelDraft('Case closed.', [], closed: true),
        'Case closed.',
      );
    },
  );

  test(
    'Only an explicit request in a configured build can contact the model',
    () async {
      final client = _Client();
      await HttpOverrides.runZoned(() async {
        await assist(incident, messages, {'task': report});
        expect(client.request, isNull);
        final optedIn = assist(incident, messages, {
          'task': report,
          'useModel': true,
        });
        if (!modelConfigured ||
            const String.fromEnvironment(
              'YUI_MODEL_URL',
            ).startsWith('http://')) {
          await expectLater(optedIn, throwsException);
          expect(client.request, isNull);
          return;
        }
        expect(await optedIn, 'Truck 0014');
        final req = client.request!;
        expect(req.followRedirects, isFalse);
        final prompt = utf8.decode(req.data);
        expect(prompt, contains('Mechanic ETA 18:30 PT'));
        expect(prompt, isNot(contains('Another truck')));
        expect(prompt, isNot(contains('private-owner')));
      }, createHttpClient: (_) => client);
    },
  );
}

class _Client extends Fake implements HttpClient {
  _Request? request;
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> postUrl(Uri url) async => request = _Request();
  @override
  void close({bool force = false}) {}
}

class _Request extends Fake implements HttpClientRequest {
  @override
  bool followRedirects = true;
  @override
  final headers = _Headers();
  late List<int> data;
  @override
  void add(List<int> value) {
    data = value;
  }

  @override
  Future<HttpClientResponse> close() async => _Response();
}

class _Headers extends Fake implements HttpHeaders {
  @override
  set contentType(ContentType? type) {}
}

class _Response extends StreamView<List<int>> implements HttpClientResponse {
  _Response()
    : super(
        Stream.value(
          utf8.encode('{"choices":[{"message":{"content":"Truck 0014"}}]}'),
        ),
      );
  @override
  int get statusCode => 200;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
