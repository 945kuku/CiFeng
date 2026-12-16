import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/core/store.dart';
import 'package:wordflow/core/tabular.dart';
import 'package:wordflow/core/transfer.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  late Database db;
  late Store s;
  setUp(() {
    db = sqlite3.openInMemory();
    s = Store(db);
  });
  tearDown(() => db.close());
  test('100 行 XLSX，去重、跨书、冲突、缺失、四种格式、备份恢复与校验', () {
    final rows = [
      ['单词', '中文意思', '章节', '首次学习日期'],
      for (int n = 0; n < 100; n++)
        [
          'term$n',
          n == 0 ? '' : '中文，"$n"\n测试 & <a>',
          '第 1 节',
          n == 2 ? '2026-02-01' : '',
        ],
    ];
    final sheet = SheetInput.read('words.xlsx', Tabular.encode(rows, 'xlsx'));
    final first = ImportPlan(s, sheet, book: 'A');
    expect(first.created, 100);
    expect(first.missing, 1);
    s.add(first.operations);
    expect(s.view.words.length, 100);
    expect(s.view.grades, isEmpty);
    final again = ImportPlan(s, sheet, book: 'A');
    expect(again.duplicates, 100);
    expect(again.operations, isEmpty);
    s.add(ImportPlan(s, sheet, book: 'B').operations);
    expect(s.view.words.values.first.books.length, 2);
    final change = ImportPlan(
      s,
      SheetInput.read(
        'a.csv',
        Tabular.encode([
          rows.first,
          ['term2', '冲突'],
          ['', '少单词'],
          ['error', '无', '', '2025-02-29'],
        ], 'csv'),
      ),
    );
    expect(change.conflicts, hasLength(1));
    expect(change.errors, hasLength(2));
    s.add(change.operations);
    for (final ext in ['xlsx', 'csv', 'json', 'txt']) {
      final copy = Store(db, ext);
      copy.add(
        ImportPlan(
          copy,
          SheetInput.read('export.$ext', exportWords(s, ext)),
        ).operations,
      );
      expect(copy.view.words.length, 100, reason: ext);
      expect(copy.view.words.values.last.meaning, rows.last[1], reason: ext);
      expect(copy.view.words.values.first.books.length, 2);
    }
    final backup = s.backup();
    final restored = Store(db, 'restore');
    final target = Store(sqlite3.openInMemory());
    addTearDown(target.db.close);
    target.restore(target.inspectBackup(backup), replace: true);
    expect(target.view.words.length, 100);
    expect(target.view.all.keys, s.view.all.keys);
    expect(() => restored.inspectBackup(backup), throwsFormatException);
    backup[20] ^= 1;
    expect(() => target.inspectBackup(backup), throwsA(anything));
    expect(target.view.words.length, 100);
  });
  test('只补词典空白不改个人记录，重复导入不产生新操作', () {
    final input = SheetInput.read(
      'words.txt',
      'word\tmeaning\nexample\tsample'.codeUnits,
    );
    s.add(ImportPlan(s, input).operations);
    final extra = SheetInput.read(
      'more.txt',
      'word\tmeaning\tus\texample\nexample\tother\t/test/\tAn example.'
          .codeUnits,
    );
    final plan = ImportPlan(s, extra);
    expect(plan.created, 0);
    s.add(plan.operations);
    final w = s.view.words.values.single;
    expect(w.meaning, 'sample');
    expect(w.field('example'), 'An example.');
    expect(w.field('us'), '/test/');
    expect(ImportPlan(s, extra).operations, isEmpty);
  });
}
