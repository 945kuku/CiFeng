import 'dart:convert';
import 'dart:typed_data';

import 'model.dart';
import 'store.dart';
import 'tabular.dart';
import 'validation.dart';

const dictionaryFields = {
  'word': '单词',
  'meaning': '中文意思',
  'pos': '词性',
  'uk': '英音',
  'us': '美音',
  'english': '英文释义',
  'more': '其他释义',
  'phrase': '搭配',
  'example': '例句',
  'translation': '例句翻译',
  'root': '词根词缀',
  'syn': '同义词',
  'ant': '反义词',
  'source': '来源',
  'sense': '义项标识',
};
const personalFields = {
  'note': '备注',
  'tags': '标签',
  'star': '收藏',
  'hard': '难词',
  'vocab': '生词本',
  'level': '熟悉度',
  'proof': '依据／状态',
  'first': '首次学习日期',
  'result': '最近测试结果',
  'due': '下次复习日期',
  'conflict': '冲突记录',
  'learned': '已学',
};
const fields = {
  ...dictionaryFields,
  'book': '词书',
  'chapter': '章节',
  ...personalFields,
};
const _aliases = {
  '英文': 'word',
  'english word': 'word',
  'term': 'word',
  '单词/短语': 'word',
  '释义': 'meaning',
  '中文释义': 'meaning',
  '中文': 'meaning',
  '核心义': 'meaning',
  'definition': 'meaning',
  'phonetic': 'us',
  '音标': 'us',
  '英式音标': 'uk',
  '美式音标': 'us',
  '笔记': 'note',
  '依据/状态': 'proof',
  '首次学习': 'first',
  '下次复习': 'due',
  '例句译文': 'translation',
  '词组': 'phrase',
};
final _keys = {
  ..._aliases,
  for (final entry in fields.entries) entry.value: entry.key,
  for (final k in fields.keys) k: k,
};
const policies = {
  'fill': '只补空白，保留原值',
  'replace': '用非空字段更新',
  'skip': '跳过已有单词',
  'sense': '冲突释义另建义项',
};

class SheetInput {
  final List<String> headers;
  final Map<int, String> mapping;
  final List<List<String>> rows;
  final int offset;
  SheetInput(this.headers, this.mapping, this.rows, this.offset);
  factory SheetInput.read(String name, List<int> bytes) {
    final rows = Tabular.parse(name, bytes);
    if (rows.isEmpty) throw const FormatException('没有可读数据');
    final index = rows
        .take(30)
        .toList()
        .indexWhere((row) => row.any((c) => _keys[normalized(c)] == 'word'));
    final header = index >= 0
        ? rows[index]
        : List.generate(rows.first.length, (i) => '第 ${i + 1} 列');
    final map = <int, String>{};
    for (final (i, col) in header.indexed) {
      final key = _keys[normalized(col)];
      if (key != null) map[i] = key;
    }
    if (index < 0) {
      map[0] = 'word';
      if (header.length > 1) map[1] = 'meaning';
    }
    return SheetInput(header, map, rows.skip(index + 1).toList(), index + 2);
  }
}

class ImportPlan {
  final List<Op> operations = [];
  final List<String> errors = [], conflicts = [], preview = [];
  int created = 0, updated = 0, duplicates = 0, missing = 0;
  static String date(String value) {
    if (value.isEmpty) return '';
    final serial = double.tryParse(value);
    if (serial != null && serial >= 61 && serial < 150000) {
      return ymd(
        DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor())),
      );
    }
    final m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[ T].*)?$')
        .firstMatch(value);
    if (m == null) throw const FormatException('日期格式应为 YYYY-MM-DD');
    final text = '${m[1]}-${two(int.parse(m[2]!))}-${two(int.parse(m[3]!))}';
    final d = DateTime.tryParse(text);
    if (d == null || ymd(d) != text) throw const FormatException('日期超出范围');
    return text;
  }

  ImportPlan(
    Store store,
    SheetInput sheet, {
    String policy = 'fill',
    String book = '',
    bool skipFirst = false,
  }) {
    if (!sheet.mapping.containsValue('word')) {
      errors.add('请映射单词列');
      return;
    }
    final v = store.view;
    final values = <String, Json>{
      for (final word in v.words.values)
        word.id: {...word.dictionary, ...word.personal},
    };
    final names = {
      for (final w in v.words.values)
        if (w.field('sense').trim().isEmpty) normalized(w.text): w.id,
    };
    final stamp = store.nextStamp;
    final raw = stamp - store.offset;
    // 同一批次按文件顺序排序。编号前 32 位是批内序号，其余位保留 UUID 随机部分。
    var index = 0;
    Op draft(String kind, String id, Json data) {
      final prefix = (++index).toRadixString(16).padLeft(8, '0');
      return Op(
        prefix + newId().substring(8),
        store.device,
        kind,
        id,
        raw,
        stamp,
        data,
      );
    }

    final membership = <String, Op>{};
    final books = {
      for (final b in v.books.entries) normalized(b.value['name']): b.key,
    };
    final members = {
      for (final w in v.words.values) w.id: Map<String, String>.from(w.books),
    };
    final changed = <String>{};
    for (final (n, row) in sheet.rows.indexed) {
      if ((n == 0 && skipFirst) || row.every((v) => v.trim().isEmpty)) continue;
      final line = n + sheet.offset;
      try {
        final data = <String, dynamic>{};
        for (final e in sheet.mapping.entries) {
          if (e.key >= row.length || e.value.isEmpty) continue;
          final value = row[e.key].trim();
          if (value.isEmpty) continue;
          if (value.length > 16000) {
            throw const FormatException('单字段超过 16000 字');
          }
          data[e.value] = switch (e.value) {
            'tags' => parts(value),
            'first' || 'due' => date(value),
            'star' || 'hard' || 'vocab' || 'learned' => [
              '1',
              'true',
              '是',
              '已学',
              'y',
            ].contains(value.toLowerCase()),
            _ => value,
          };
        }
        final name = str(data['word']);
        if (name.isEmpty || name.length > 180) {
          throw const FormatException('单词为空或过长');
        }
        if (str(data['meaning']).isEmpty) missing++;
        final norm = normalized(name);
        final bookName = book.trim().isNotEmpty
            ? book.trim()
            : str(data.remove('book'));
        final chapter = str(data.remove('chapter'));
        data.remove('book');
        var id = names[norm] ?? keyOf(norm);
        final current = values[id];
        if (str(data['sense']).isNotEmpty) {
          id = keyOf('$norm/${data['sense']}');
        } else if (policy == 'sense' &&
            current != null &&
            data['meaning'] != null &&
            current['meaning'] != null &&
            data['meaning'] != current['meaning']) {
          data['sense'] = data['meaning'];
          id = keyOf('$norm/${data['sense']}');
        }
        final old = values[id];
        if (old != null && policy == 'skip') {
          duplicates++;
          continue;
        }
        final merged = <String, dynamic>{...?old};
        final notes = <String>{
          ...str(old?['conflict']).split('\n').where((s) => s.isNotEmpty),
        };
        if (RegExp('待核实|另列|冲突').hasMatch(str(data['note']))) {
          notes.add(str(data['note']));
          conflicts.add('第 $line 行 $name · ${data['note']}');
        }
        for (final e in data.entries) {
          if (e.key == 'tags') {
            merged[e.key] = {
              ...strings(old?['tags']),
              ...strings(e.value),
            }.toList();
            continue;
          }
          if (e.key == 'conflict') {
            notes.addAll(str(e.value).split('\n'));
            continue;
          }
          final prior = old?[e.key];
          if (prior != null &&
              str(prior).isNotEmpty &&
              str(prior) != str(e.value)) {
            if (e.key == 'word' && normalized(prior) == norm) continue;
            final message = '${fields[e.key]}「$prior」与「${e.value}」';
            conflicts.add('第 $line 行 $name · $message');
            notes.add(message);
            if (policy != 'replace') continue;
          }
          merged[e.key] = e.value;
        }
        if (notes.isNotEmpty) merged['conflict'] = notes.join('\n');
        if (preview.length < 8) {
          preview.add('$name   ${data['meaning'] ?? '（释义留空）'}');
        }
        if (old == null || jsonEncode(old) != jsonEncode(merged)) {
          if (old == null) {
            created++;
          } else {
            updated++;
          }
          values[id] = merged;
          changed.add(id);
          if (str(data['sense']).isEmpty) names.putIfAbsent(norm, () => id);
        } else {
          duplicates++;
        }
        if (bookName.isNotEmpty) {
          final key = books.putIfAbsent(normalized(bookName), () {
            final b = keyOf(bookName);
            operations.add(draft('book', b, {'name': bookName}));
            return b;
          });
          final byBook = members[id] ??= {};
          if (!byBook.containsKey(key) ||
              (chapter.isNotEmpty &&
                  chapter != byBook[key] &&
                  (policy == 'replace' || byBook[key]!.isEmpty))) {
            final membershipId = keyOf('$key/$id');
            membership[membershipId] = draft('member', membershipId, {
              'word': id,
              'book': key,
              'chapter': chapter,
            });
            byBook[key] = chapter;
          }
        }
      } on FormatException catch (e) {
        errors.add('第 $line 行 · ${e.message}');
      }
    }
    operations.addAll(membership.values);
    for (final id in changed) {
      final m = values[id]!;
      final prior = v.words[id];
      final dict = {
        for (final k in dictionaryFields.keys)
          if (m.containsKey(k)) k: m[k],
      };
      final patch = changedFields(prior?.personal, {
        for (final k in personalFields.keys)
          if (m.containsKey(k)) k: m[k],
      });
      if (!sameJson(prior?.dictionary, dict)) {
        operations.add(draft('word', id, dict));
      }
      if (patch.isNotEmpty) operations.add(draft('personal', id, patch));
    }
  }
}

Uint8List exportWords(
  Store s,
  String ext, {
  Set<String>? chosen,
  bool template = false,
}) {
  final table = [fields.values.toList()];
  if (!template) {
    for (final w in s.view.words.values) {
      if (chosen != null && !chosen.contains(w.id)) continue;
      for (final b in w.books.isEmpty ? [''] : w.books.keys) {
        final values = {
          ...w.dictionary,
          ...w.personal,
          'book': s.view.books[b]?['name'],
          'chapter': w.books[b],
        };
        table.add([
          for (final k in fields.keys)
            values[k] is List ? (values[k] as List).join('|') : str(values[k]),
        ]);
      }
    }
  }
  return Tabular.encode(table, ext);
}
