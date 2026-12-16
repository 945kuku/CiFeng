import 'package:flutter_test/flutter_test.dart';
import 'package:wordflow/core/model.dart';
import 'package:wordflow/core/insights.dart';
import 'package:wordflow/core/schedule.dart';
import 'package:wordflow/core/store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;

void main() {
  test('模拟长期学习，5000 词和 20000 条评价', () {
    tz.initializeTimeZones();
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final store = Store(db);
    final words = [
      for (int n = 0; n < 5000; n++)
        store.op('word', 'term$n', {'word': 'term$n'}),
    ];
    final snapshots = scheduleSnapshot(store.view.prefs);
    final now = utcNow();
    final events = [
      for (int n = 0; n < 20000; n++)
        store.op('grade', 'term${n % 5000}', {
          'rating': 3,
          'session': 'round$n',
          'practice': false,
          'mode': 'review',
          'shown': now - 86400000 * 30 + n * 100000 - 2000,
          'revealed': now - 86400000 * 30 + n * 100000 - 400,
          'recall': 1600,
          ...snapshots,
        }, at: now - 86400000 * 30 + n * 100000),
    ];
    final w = Stopwatch()..start();
    store.add([...words, ...events]);
    final importMs = w.elapsedMilliseconds;
    final id = store.start(['term0', 'term1'], '测试', 'review');
    w.reset();
    final initial = Insights(store.view, now);
    final insight = w.elapsedMilliseconds;
    w.reset();
    store.grade(
      id,
      'term0',
      1,
      shown: now - 3000,
      revealed: now - 1000,
      recall: 2000,
    );
    final stats = initial.refreshed(store.view, now);
    final grade = w.elapsedMicroseconds;
    expect(identical(initial, stats), isTrue);
    expect(stats.today.forgot, contains('term0'));
    expect(stats.view.states['term0']!.count, 5);
    printOnFailure(
      'import $importMs ms, grade+stats $grade us, initial stats $insight ms',
    );
    // ignore: avoid_print
    print(
      '5000 words / 20000 grades: import $importMs ms, grade+stats $grade us, initial stats $insight ms',
    );
  });
}
