import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
const uuid = Uuid();
final uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
String newId() => uuid.v4();
String normalized(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
String keyOf(String value) =>
    sha256.convert(utf8.encode(normalized(value))).toString();
String str(Object? v) => v?.toString() ?? '';
List<String> strings(dynamic v) => v is List ? v.map(str).toList() : [];
List<String> parts(String text) => text
    .split(RegExp(r'[,，;；|\n]'))
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .toSet()
    .toList();
int number(Object? v, [int fallback = 0]) => int.tryParse(str(v)) ?? fallback;
DateTime instant(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
int utcNow() => DateTime.now().millisecondsSinceEpoch;
String two(int n) => n.toString().padLeft(2, '0');
String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
String durationText(int ms) =>
    '${(ms ~/ 60000).toString().padLeft(2, '0')}:${two(ms ~/ 1000 % 60)}';
const defaultZone = 'Asia/Shanghai';

/// 先转换到本地日历再做日期运算。夏令时的一天可能不满 24 小时。
class Calendar {
  final tz.Location location;
  Calendar([String zone = defaultZone]) : location = tz.getLocation(zone);
  tz.TZDateTime local(int ms) =>
      tz.TZDateTime.fromMillisecondsSinceEpoch(location, ms);
  String day(int ms) => ymd(local(ms));
  String stamp(int? ms) {
    if (ms == null) return '暂无';
    final d = local(ms);
    return '${ymd(d)} ${two(d.hour)}:${two(d.minute)}';
  }

  int start(String date) {
    final d = DateTime.parse('${date}T00:00:00Z');
    return tz.TZDateTime(
      location,
      d.year,
      d.month,
      d.day,
    ).millisecondsSinceEpoch;
  }

  String plus(String date, int days) =>
      ymd(DateTime.parse('${date}T00:00:00Z').add(Duration(days: days)));
  int gap(String from, String to) =>
      DateTime.parse('${to}T00:00:00Z')
          .difference(DateTime.parse('${from}T00:00:00Z'))
          .inDays;
}

const defaultDays = [1, 2, 4, 7, 15, 30, 60, 90];
const defaultPrefs = <String, dynamic>{
  'goal': 30,
  'reviewMin': 8,
  'newMin': 8,
  'readMin': 10,
  'testMin': 4,
  'zone': defaultZone,
  'algo': 'fixed',
  'days': defaultDays,
  'retention': 0.90,
  'gestures': true,
  'voice': 'en-US',
  'rate': 1.0,
  'theme': 'system',
  'steps': ['sound', 'meaning', 'phrase', 'sample', 'recall'],
  'single': false,
  'autoSound': false,
  'book': '',
};
const stepLabels = {
  'sound': '发音',
  'meaning': '核心含义',
  'phrase': '搭配',
  'sample': '例句',
  'recall': '遮义回忆',
};
const ratingLabels = ['未评', '完全忘记', '记忆模糊', '正确认识', '非常熟练'];
const kinds = {
  'word',
  'personal',
  'book',
  'member',
  'grade',
  'undo',
  'skip',
  'session',
  'close',
  'manual',
  'settings',
  'article',
  'filter',
  'time',
};
const eventKinds = {'grade', 'undo', 'skip', 'manual', 'close', 'time'};

/// at 是原设备记录的 UTC 毫秒，effective 是服务端校准后的唯一排序时间。
/// 不用本机写入顺序做合并依据，避免重试/分批接收得到不同结果。
class Op {
  final String id, device, kind, key;
  final int at, effective;
  final Json data;
  const Op(
    this.id,
    this.device,
    this.kind,
    this.key,
    this.at,
    this.effective,
    this.data,
  );
  factory Op.from(Json row) => Op(
    row['id'],
    row['device'],
    row['kind'],
    row['key'],
    row['at'],
    row['effective'] ?? row['at'],
    Map<String, dynamic>.from(row['data']),
  );
  Json get json => {
    'id': id,
    'device': device,
    'kind': kind,
    'key': key,
    'at': at,
    'effective': effective,
    'data': data,
  };
  int compare(Op other) {
    final t = effective.compareTo(other.effective);
    return t == 0 ? id.compareTo(other.id) : t;
  }

  String get session => str(data['session']);
  bool get practice => data['practice'] == true;
  int get rating => number(data['rating']);
  bool get deleted => data['_deleted'] == true;
}

class Word {
  final String id;
  final Json dictionary, personal;
  final Map<String, String> books;
  Word(this.id, this.dictionary, this.personal, this.books);
  String get text => str(dictionary['word']);
  String get meaning => str(dictionary['meaning']);
  String get note => str(personal['note']);
  List<String> get tags => strings(personal['tags']);
  bool get star => personal['star'] == true;
  bool get hard => personal['hard'] == true;
  bool get vocab => personal['vocab'] == true;
  String get first => str(personal['first']);
  String get due => str(personal['due']);
  String field(String key) => str(dictionary[key]);
}

/// 目前开放英译中自评，后续题型沿用同一队列，以独立的评分依据记录结果。
enum QuestionType { englishToChinese, chineseToEnglish, spelling, listening, cloze, context }

class Round {
  final Op start;
  final Set<String> done;
  final bool closed;
  Round(this.start, this.done, this.closed);
  String get id => start.key;
  String get title => str(start.data['title']);
  String get mode => str(start.data['mode']);
  bool get practice => start.practice;
  late final List<String> ids = List.unmodifiable(strings(start.data['ids']));
  String? nextWord(Map<String, Word> words) => ids
      .where((id) => words.containsKey(id) && !done.contains(id))
      .firstOrNull;
  int get minutes => number(start.data['minutes']);
  List<String> remaining(Map<String, Word> words) =>
      ids.where((id) => words.containsKey(id) && !done.contains(id)).toList();
}
