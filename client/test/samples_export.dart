import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wordflow/core/tabular.dart';
import 'package:wordflow/core/transfer.dart';
import 'package:wordflow/core/store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  test('从正式导出器生成导入模板和独立演示词条', () {
    tz.initializeTimeZones();
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final s = Store(db);
    final root = Directory('../samples')..createSync();
    for (final ext in ['xlsx', 'csv', 'txt']) {
      final bytes = exportWords(s, ext, template: true);
      File('${root.path}/WordFlow-template.$ext').writeAsBytesSync(bytes);
      expect(Tabular.parse('a.$ext', bytes).first, fields.values);
    }
    const data = [
      [
        'recall',
        '回忆起',
        'v.',
        'recall a detail',
        'I could recall the first line of the poem.',
        '我能想起这首诗的第一行。',
      ],
      [
        'interval',
        '间隔',
        'n.',
        'at regular intervals',
        'We took short breaks at regular intervals.',
        '我们每隔一段时间短暂休息。',
      ],
      [
        'retain',
        '记住，保留',
        'v.',
        'retain information',
        'I retain more when I explain a concept to a friend.',
        '把一个概念讲给朋友听时，我能记住更多。',
      ],
      [
        'context',
        '语境',
        'n.',
        'in context',
        'Try reading the sentence in context.',
        '试着结合语境读这个句子。',
      ],
      [
        'adapt',
        '适应，调整',
        'v.',
        'adapt to change',
        'The team learned to adapt to change.',
        '团队学会了适应变化。',
      ],
    ];
    for (final row in data) {
      s.saveWord(
        {
          'word': row[0],
          'meaning': row[1],
          'pos': row[2],
          'phrase': row[3],
          'example': row[4],
          'translation': row[5],
          'source': 'WordFlow 原创演示 · CC0',
        },
        {
          'tags': ['演示'],
        },
      );
    }
    final json = exportWords(s, 'json');
    File('${root.path}/WordFlow-example.json').writeAsBytesSync(json);
    expect(SheetInput.read('a.json', json).rows.length, 5);
  });
}
