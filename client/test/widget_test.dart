import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/core/store.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  test('空库无记录，四档评价后撤销', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final s = Store(db);
    expect(s.view.words, isEmpty);
    final k = s.saveWord({'word': 'proof'}, {});
    for (int i = 1; i <= 4; i++) {
      final id = s.start([k], '测试', 'review');
      s.grade(id, k, i, shown: s.now() - 2, revealed: s.now() - 1, recall: 1);
      expect(s.view.states[k]!.rating, i);
      expect(s.view.states[k]!.due, isNotNull);
      s.undo(id);
      expect(s.view.states[k]!.due, isNull);
      expect(s.view.rounds[id]!.remaining(s.view.words), [k]);
    }
  });
}
