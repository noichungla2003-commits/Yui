import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

typedef Data = Map<String, dynamic>;
const device = MethodChannel('yui/device');
const configuredEndpoint = String.fromEnvironment('SERVER');
const usbEndpoint = 'http://127.0.0.1:8765';
const emulatorEndpoint = 'http://10.0.2.2:8765';
String preferredEndpoint = usbEndpoint;

Future<HttpClientRequest> openRequest(HttpClient client, String action) async {
  if (configuredEndpoint.isNotEmpty)
    return client.postUrl(Uri.parse('$configuredEndpoint/$action'));
  final first = preferredEndpoint;
  try {
    return await client.postUrl(Uri.parse('$first/$action'));
  } on SocketException {
    final other = first == usbEndpoint ? emulatorEndpoint : usbEndpoint;
    final request = await client.postUrl(Uri.parse('$other/$action'));
    preferredEndpoint = other;
    return request;
  }
}

Future<Data> api(String action, [Data? values]) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final req = await openRequest(client, action);
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(values ?? {}));
    final res = await req.close().timeout(const Duration(seconds: 60));
    final result = jsonDecode(await utf8.decoder.bind(res).join()) as Data;
    if (res.statusCode != 200) throw Exception(result['error']);
    return result;
  } finally {
    client.close(force: true);
  }
}

Future<String> encodedImage(String path) async =>
    base64Encode(await File(path).readAsBytes());
Future<void> releaseImage(String path) async {
  await File(path).delete();
}

ImageProvider? customWallpaper(String path) =>
    File(path).existsSync() ? FileImage(File(path)) : null;
Future<void> launchService(String service) async {
  await device.invokeMethod('openService', {'service': service});
}
