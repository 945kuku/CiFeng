import 'dart:convert';

import 'model.dart';

final _entity = RegExp(r'^[A-Za-z0-9_-]{1,100}$');
bool _key(dynamic v) => v is String && _entity.hasMatch(v);
bool _int(dynamic v, int low, int high) => v is int && v >= low && v <= high;
bool _time(dynamic v) => _int(v, 946684800000, 7258118400000);
bool _date(dynamic v) {
  if (v == '') return true;
  if (v is! String || !RegExp(r'^\d{4}-\d\d-\d\d$').hasMatch(v)) return false;
  final t = DateTime.tryParse(v);
  return t != null && ymd(t) == v;
}

bool _days(dynamic v) {
  if (v is! List || v.length < 2 || v.length > 40 || v.first != 1) return false;
  var previous = 0;
  for (final n in v) {
    if (!_int(n, previous + 1, 3650)) return false;
    previous = n;
  }
  return true;
}

bool _zone(dynamic v) {
  if (v is! String) return false;
  try {
    Calendar(v);
    return true;
  } catch (_) {
    return false;
  }
}

bool _setting(String name, dynamic v) => switch (name) {
  'zone' => _zone(v),
  'goal' ||
  'newMin' ||
  'reviewMin' ||
  'readMin' ||
  'testMin' => _int(v, 0, 999),
  'gestures' || 'single' || 'autoSound' => v is bool,
  'algo' => ['fixed', 'fsrs'].contains(v),
  'book' => v == '' || _key(v),
  'theme' => ['system', 'dark', 'light'].contains(v),
  'voice' => ['en-US', 'en-GB'].contains(v),
  'rate' => v is num && v >= .5 && v <= 1.5,
  'retention' => v is num && v >= .7 && v <= .97,
  'steps' =>
    v is List &&
        v.isNotEmpty &&
        v.length <= 5 &&
        v.last == 'recall' &&
        v.toSet().length == v.length &&
        v.every(stepLabels.containsKey),
  'days' => _days(v),
  _ => false,
};

bool _list(dynamic v) => v is List && v.every((e) => e is String);
bool _queue(dynamic v) =>
    v is List &&
    v.isNotEmpty &&
    v.length <= 3000 &&
    v.every(_key) &&
    v.toSet().length == v.length;
bool _query(dynamic v) {
  if (v is! Json) return false;
  for (final e in v.entries) {
    final value = e.value;
    final ok = switch (e.key) {
      'ids' => value is List && value.every(_key),
      'start' || 'end' => _date(value),
      'range' ||
      'basis' ||
      'book' ||
      'chapter' ||
      'tag' ||
      'state' ||
      'sort' => value is String,
      'due' || 'star' => value is bool,
      'rating' => _int(value, 0, 4),
      'forgot' || 'count' => value is int && value >= 0,
      _ => false,
    };
    if (!ok) return false;
  }
  return true;
}

/// 不让损坏的备份或不兼容的服务响应进入数据库。规则与服务端 Journal 同步。
void validateOperation(Op op) {
  final d = op.data;
  if (!uuidPattern.hasMatch(op.id) ||
      !uuidPattern.hasMatch(op.device) ||
      !_key(op.key) ||
      !kinds.contains(op.kind) ||
      !_time(op.at) ||
      !_time(op.effective) ||
      d.containsKey('owner') ||
      d.containsKey('userId')) {
    throw const FormatException('记录版本、编号或时间无效，请核对设备时钟和数据来源');
  }
  if (utf8.encode(jsonEncode(d)).length > 262144) {
    throw const FormatException('单条内容超过 256 KiB，请拆分后保存');
  }
  if (op.deleted) {
    if (eventKinds.contains(op.kind) || op.kind == 'session' || d.length != 1) {
      throw const FormatException('不能直接删除学习事件');
    }
    return;
  }
  final valid = switch (op.kind) {
    'settings' => _setting(op.key, d['value']),
    'word' =>
      d['word'] is String &&
          (d['word'] as String).trim().isNotEmpty &&
          d['word'].length <= 180 &&
          d.values.every((e) => e is String),
    'personal' => d.entries.every(
      (e) => switch (e.key) {
        'first' || 'due' => _date(e.value),
        'tags' => _list(e.value),
        'star' || 'hard' || 'vocab' || 'learned' => e.value is bool,
        _ => e.value is String,
      },
    ),
    'book' => d['name'] is String && (d['name'] as String).trim().isNotEmpty,
    'member' => _key(d['word']) && _key(d['book']) && d['chapter'] is String,
    'session' =>
      _queue(d['ids']) &&
          d['practice'] is bool &&
          d['title'] is String &&
          d['mode'] is String &&
          _int(d['minutes'], 0, 100000),
    'grade' =>
      _int(d['rating'], 1, 4) &&
          _key(d['session']) &&
          d['practice'] is bool &&
          _time(d['shown']) &&
          _time(d['revealed']) &&
          _int(d['recall'], 0, 86400000) &&
          ['fixed-1', 'fsrs-2.0.1'].contains(d['engine']) &&
          ['days', 'zone', 'retention'].every((k) => _setting(k, d[k])),
    'skip' => _key(d['session']),
    'undo' => uuidPattern.hasMatch(op.key) && _key(d['session']),
    'manual' =>
      ['pause', 'resume', 'master', 'due'].contains(d['action']) &&
          (d['action'] != 'due' || _int(d['due'], 0, 7258118400000)),
    'time' => _int(d['ms'], 1, 86400000),
    'article' =>
      d['title'] is String &&
          d['body'] is String &&
          d['translation'] is String &&
          _list(d['targets']) &&
          _time(d['created']),
    'filter' => d['name'] is String && _query(d['query']),
    'close' => true,
    _ => false,
  };
  if (!valid) throw FormatException('记录格式无效（${op.kind}），请核对内容');
}

bool sameJson(dynamic x, dynamic y) {
  if (x == y) return true;
  if (x is Map && y is Map) {
    return x.length == y.length &&
        x.keys.every((k) => y.containsKey(k) && sameJson(x[k], y[k]));
  }
  if (x is List && y is List) {
    return x.length == y.length &&
        x.indexed.every((pair) => sameJson(pair.$2, y[pair.$1]));
  }
  return false;
}

bool sameSource(Op a, Op b) =>
    a.id == b.id &&
    a.at == b.at &&
    a.device == b.device &&
    a.kind == b.kind &&
    a.key == b.key &&
    sameJson(a.data, b.data);

Json changedFields(Json? old, Json current) => {
  for (final e in current.entries)
    if (!sameJson(old?[e.key], e.value)) e.key: e.value,
};
