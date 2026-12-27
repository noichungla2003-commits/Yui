import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:sqlite3/sqlite3.dart';
import 'store.dart';
export 'store.dart' show Data, YuiStore;

const device = MethodChannel('yui/device');

Future<YuiStore> openStore() async {
  final path = await device.invokeMethod<String>('databasePath');
  if (path == null || path.isEmpty)
    throw StateError('Thiếu đường dẫn dữ liệu Yui.');
  return YuiStore(sqlite3.open(path));
}

Future<void> releaseTemporaryFile(String path) async {
  await File(path).delete();
}

ImageProvider? customWallpaper(String path) =>
    File(path).existsSync() ? FileImage(File(path)) : null;
Future<void> launchService(String service) async {
  await device.invokeMethod('openService', {'service': service});
}
