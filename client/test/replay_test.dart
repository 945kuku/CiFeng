import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/core/insights.dart';
import 'package:wordflow/core/model.dart';
import 'package:wordflow/core/projection.dart';
import 'package:wordflow/core/store.dart';
import 'package:wordflow/core/transfer.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  late Store store;
  setUp(() {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    store = Store(db);
  });

  test('单调追加与逆序重放结果相同，包括撤销、跨日、跳过、练习和两个算法', () {
    final keys = [
      for (int i = 0; i < 9; i++) store.saveWord({'word': 'word$i'}, {}),
    ];
    var stats = Insights(store.view, store.now());
    void check() {
      final now = store.view.latestTime;
      final replay = Projection(store.view.all.values.toList().reversed);
      final truth = Insights(replay, now);
      stats = stats.refreshed(store.view, now);
      expect(stats.load, truth.load);
      expect(stats.overdue, truth.overdue);
      expect(stats.retention, truth.retention);
      expect(stats.today.elapsed, truth.today.elapsed);
      expect(stats.today.forgot, truth.today.forgot);
      expect(stats.today.fresh, truth.today.fresh);
      expect(stats.today.review, truth.today.review);
      expect(stats.sessionTimes, truth.sessionTimes);
      expect(stats.forecast(30), truth.forecast(30));
      for (final id in keys) {
        final a = store.view.states[id]!, b = replay.states[id]!;
        expect(
          [
            a.first,
            a.last,
            a.due,
            a.count,
            a.forgotten,
            a.streak,
            a.rating,
            a.step,
            a.memory?.toMap(),
          ],
          [
            b.first,
            b.last,
            b.due,
            b.count,
            b.forgotten,
            b.streak,
            b.rating,
            b.step,
            b.memory?.toMap(),
          ],
        );
      }
      for (final r in replay.rounds.values) {
        expect(
          store.view.rounds[r.id]!.remaining(store.view.words),
          r.remaining(replay.words),
        );
      }
    }

    for (int i = 0; i < 6; i++) {
      if (i == 2) store.preferences({'algo': 'fsrs', 'retention': .89});
      final session = store.start(keys, '测试', 'review', practice: i == 4);
      check();
      for (final (n, k) in keys.indexed) {
        final v = store.view;
        if (n == 5) {
          store.skip(session, k);
        } else {
          final t = store.now();
          store.grade(
            session,
            k,
            (n + i) % 4 + 1,
            shown: t - 1500,
            revealed: t - 500,
            recall: 1000,
            extra: [
              store.op('time', session, {'ms': 1200, 'mode': 'review'}),
            ],
          );
        }
        expect(identical(v, store.view), isTrue);
        check();
        if (n == 4) {
          store.undo(session);
          check();
        }
      }
    }
    final tomorrow = store.view.cal.start(store.view.cal.plus(stats.date, 1));
    expect(stats.refreshed(store.view, tomorrow).today.attempts, 0);
    final old = store.view;
    store.receive([], [], 0, 0);
    expect(identical(old, store.view), isTrue);
  });
  test('包含和交叠的区间在跨夜与会话内精确去重', () {
    final t = store.view.cal.start('2026-11-02');
    for (final (key, ms, end) in [
      ('a', 1000, 1000),
      ('a', 5000, 2000),
      ('b', 500, 3000),
      ('b', 3000, 4000),
    ]) {
      store.add([
        store.op('time', key, {'ms': ms}, at: t + end),
      ]);
    }
    final i = Insights(store.view, t);
    expect(i.sessionTimes, {'a': 5000, 'b': 3000});
    expect(i.on('2026-11-01').elapsed, 3000);
    expect(i.today.elapsed, 4000);
  });
  test('导入预览不移动逻辑时钟，保持行序和不同义项', () {
    final rows = SheetInput(
      ['word', 'meaning', 'sense'],
      {0: 'word', 1: 'meaning', 2: 'sense'},
      [
        ['bat', '球棒', ''],
        ['bat', '蝙蝠', '动物'],
        ['bee', '蜜蜂', ''],
      ],
      2,
    );
    final draft = ImportPlan(store, rows);
    expect(store.view.all, isEmpty);
    store.add(draft.operations);
    expect(store.view.words.values.map((w) => w.meaning), ['球棒', '蝙蝠', '蜜蜂']);
    expect(ImportPlan(store, rows).operations, isEmpty);
    expect(store.view.latestTime, lessThanOrEqualTo(store.now() + 1));
  });
  test('SQLite 写入故障保留原状态，无半条评价和时长', () {
    final word = store.saveWord({'word': 'case'}, {});
    final session = store.start([word], 'round', 'review');
    store.db.execute(
      "CREATE TRIGGER reject_insert BEFORE INSERT ON ops WHEN NEW.body LIKE '%grade%' BEGIN SELECT RAISE(ABORT,'fault'); END",
    );
    expect(
      () => store.grade(
        session,
        word,
        1,
        shown: utcNow() - 2,
        revealed: utcNow() - 1,
        recall: 1,
        extra: [
          store.op('time', session, {'ms': 1}),
        ],
      ),
      throwsA(isA<SqliteException>()),
    );
    expect(store.view.times, isEmpty);
    expect(store.view.grades, isEmpty);
    store.reload();
    expect(store.view.times, isEmpty);
    expect(store.view.rounds[session]!.remaining(store.view.words), [word]);
  });
}
