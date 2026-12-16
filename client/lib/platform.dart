import 'dart:io';
import 'dart:convert';

import 'package:flutter/services.dart';

import 'core/model.dart';

typedef InputFile = ({String name, Uint8List bytes});

/// Android 走系统文件选择器，Windows 只对用户挑选或拖进来的路径读写。
class Device {
  static bool get supportsVoicePack => Platform.isAndroid;
  static Future<int?> installVoice() => channel.invokeMethod<int>('installVoice');
  static Future<void> clearVoice() => channel.invokeMethod<void>('clearVoice');
  static const channel = MethodChannel('cn.wordflow/device');
  static Future<Directory> home() async {
    final path = await channel.invokeMethod<String>('home');
    if (path == null || path.isEmpty) {
      throw const FileSystemException('无法访问应用存储目录');
    }
    return Directory(path).create(recursive: true);
  }

  static Future<InputFile> readPath(String path) async {
    final f = File(path);
    if (await f.length() > 64 * 1024 * 1024) {
      throw const FormatException('单个文件不可超过 64 MiB');
    }
    return (name: f.uri.pathSegments.last, bytes: await f.readAsBytes());
  }

  static Future<InputFile?> open() async {
    final file = await channel.invokeMethod('open');
    if (file == null) return null;
    if (file is String) return readPath(file);
    return (name: file['name'] as String, bytes: file['bytes'] as Uint8List);
  }

  static Future<bool> save(String name, List<int> bytes) async {
    final r = await channel.invokeMethod('save', {
      'name': name,
      if (Platform.isAndroid) 'bytes': Uint8List.fromList(bytes),
    });
    if (r is String) {
      await File(r).writeAsBytes(bytes, flush: true);
      return true;
    }
    return r == true;
  }

  static Future<void> say(String text, Json prefs) async {
    if (text.trim().isEmpty) return;
    final ok = await channel.invokeMethod<bool>('say', {
      'text': text,
      'voice': prefs['voice'],
      'rate': (prefs['rate'] as num).toDouble(),
    });
    if (ok != true) {
        throw FormatException(supportsVoicePack
            ? '请在「我的」导入离线语音包，或安装系统英语语音。可以继续学习。'
            : '未找到所选离线英语语音，请安装对应语音包或切换英美音。可以继续学习。');
    }
  }

  static Future<void> silence() async {
    try {
      await channel.invokeMethod('stop');
    } on MissingPluginException {
      return;
    }
  }

  static Future<Uint8List> seal(String text) async =>
      (await channel.invokeMethod<Uint8List>('seal', utf8.encode(text)))!;
  static Future<String> unseal(Uint8List bytes) async =>
      utf8.decode((await channel.invokeMethod<Uint8List>('unseal', bytes))!);
}
