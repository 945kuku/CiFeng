import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/core/model.dart';
import 'package:wordflow/core/insights.dart';
import 'package:wordflow/core/projection.dart';
import 'package:wordflow/core/store.dart';
import 'package:wordflow/core/reading.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  late Store s;
  late String word;
  late int day;
  setUp(() {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    s = Store(db);
    day = s.view.cal.start('2026-12-10');
    word = s.saveWord(
      {'word': 'recall', 'meaning': '回忆'},
      {
        'tags': ['test'],
        'star': true,
      },
    );
  });
  String grade(
    int rating,
    int when, {
    bool practice = false,
    String? key,
    String mode = 'review',
  }) {
    final w = key ?? word;
    final id = s.start([w], '复习', mode, practice: practice);
    s.grade(
      id,
      w,
      rating,
      shown: when - 3000,
      revealed: when - 2000,
      recall: 1000,
      at: when,
    );
    return id;
  }

  test('近 7 天 + 模糊，练习不更新，补偿恢复，跨日首次表现', () {
    const d = 86400000;
    grade(3, day, mode: 'new');
    grade(1, day + d + 1000);
    grade(2, day + d + 2000);
    final q = {
      'range': '近 7 天',
      'basis': '最近复习',
      'rating': 2,
      'star': true,
      'tag': 'test',
    };
    expect(selectWords(s.view, q, day + 7 * d), [word]);
    expect(selectWords(s.view, q, day + 8 * d), isEmpty);
    final before = s.view.states[word]!;
    grade(4, day + 3 * d, practice: true);
    expect(s.view.states[word]!.due, before.due);
    expect(s.view.states[word]!.count, 3);
    final id = grade(3, day + 7 * d);
    var stats = Insights(s.view, day + 7 * d);
    expect(stats.retention[1]![word], false);
    expect(stats.retention[7]![word], true);
    expect(stats.retention[30], isEmpty);
    s.undo(id);
    expect(s.view.states[word]!.memory!.toMap(), before.memory!.toMap());
    expect(s.view.states[word]!.due, before.due);
    expect(Insights(s.view, day + 7 * d).retention[7], isEmpty);
  });
  test('固定四档与暂停、恢复、掌握、改期；跨午夜和夏令时', () {
    final now = day + 86400000 - 60000;
    const offsets = [0, 60000, 600000, 60000, 2 * 86400000 + 60000];
    for (int i = 1; i <= 4; i++) {
      final id = grade(i, now);
      expect(s.view.states[word]!.due, now + offsets[i], reason: 'rating $i');
      s.undo(id);
    }
    grade(1, now);
    void manual(String action) =>
        s.put('manual', word, {'action': action, 'due': day});
    manual('pause');
    expect(s.view.due(now + 100000), isEmpty);
    manual('resume');
    expect(s.view.due(now + 100000), [word]);
    manual('master');
    expect(s.view.due(now + 100000), isEmpty);
    manual('due');
    expect(s.view.states[word]!.due, day);
    final ny = Calendar('America/New_York');
    expect(ny.start('2026-03-09') - ny.start('2026-03-08'), 23 * 3600000);
  });
  test('FSRS 参数快照，固定间隔切换，逆序重放及撤销', () {
    grade(3, day);
    s.preferences({'algo': 'fsrs', 'retention': 0.85});
    grade(4, day + 86400000);
    final previous = s.view.states[word]!;
    expect(previous.due, previous.memory!.due.millisecondsSinceEpoch);
    s.preferences({
      'algo': 'fixed',
      'days': [1, 2, 7],
      'retention': 0.95,
    });
    final id = grade(2, day + 3 * 86400000);
    final other = Projection(s.view.all.values.toList().reversed);
    expect(
      other.states[word]!.memory!.toMap(),
      s.view.states[word]!.memory!.toMap(),
    );
    expect(other.states[word]!.due, s.view.states[word]!.due);
    s.undo(id);
    expect(s.view.states[word]!.due, previous.due);
    expect(s.view.formal.last.data['retention'], .85);
  });
  test('计时排除后台、暂停和闲置，跨日两端时段只计并集', () {
    final clock = ActiveClock(0);
    clock.tick(1000);
    clock.pause(3000);
    clock.tick(30000);
    clock.resume(60000);
    expect(clock.tick(61000), 4000);
    for (int i = 62; i <= 130; i++) {
      clock.tick(i * 1000);
    }
    expect(clock.elapsed, 48000);
    s.add([
      s.op('time', 'a', {'ms': 4000}, at: day + 2000),
      s.op('time', 'b', {'ms': 4000}, at: day + 3000),
    ]);
    final a = Insights(s.view, day);
    expect(a.today.elapsed, 3000);
    expect(a.on('2026-12-09').elapsed, 2000);
  });
  test('磁盘关闭重启，手动跳过未评不改排期，用户分区隔离', () {
    final dir = Directory.systemTemp.createTempSync('wf_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/test.sqlite';
    var db = sqlite3.open(path);
    final a = Store(db, 'A');
    final ids = [
      for (int n = 0; n < 5; n++) a.saveWord({'word': 'word$n'}, {}),
    ];
    final id = a.start(ids, '正式', 'review');
    a.skip(id, ids.first);
    a.grade(id, ids[1], 3, shown: day, revealed: day + 1, recall: 1);
    expect(a.view.states[ids.first]!.forgotten, 0);
    final count = a.pending;
    db.close();
    db = sqlite3.open(path);
    final b = Store(db, 'A');
    expect(b.view.rounds[id]!.remaining(b.view.words), ids.skip(2).toList());
    expect(b.pending, count);
    expect(Store(db, 'B').view.words, isEmpty);
    expect(Store(db).view.grades, isEmpty);
    db.close();
  });
  test('无密钥提示词、分段、词形和文章持久化', () {
    final prompt = makePrompt(themes.first, levels.first, [
      s.view.words[word]!,
    ], '上一章');
    expect(prompt, contains('recall'));
    expect(prompt, contains('5 道'));
    final a = splitArticle('## English\nI recalled it.\n## 中文翻译\n我想起来了。');
    expect(a['body'], 'I recalled it.');
    expect(a['translation'], '我想起来了。');
    expect(forms('recalled'), contains('recall'));
    a.addAll({
      'title': '测试',
      'targets': ['recall'],
      'created': day,
    });
    s.put('article', '1', a);
    s.reload();
    expect(s.view.articles['1'], a);
    expect(s.view.grades, isEmpty);
  });

  test('当前词书限制建议，排期未知保留原状，手动改期不产生学习记录',(){
    s.put('book','a',{'name':'A'});
    s.put('book','b',{'name':'B'});
    final recalled=s.saveWord({'word':'prior'}, {'first':'2025-11-01'},books:{'a':'one'});
    s.saveWord({'word':'other'}, {},books:{'b':'one'});
    final active=s.saveWord({'word':'new'}, {},books:{'a':'two'});
    final due=s.saveWord({'word':'planned'},{'due':'2026-12-09'},books:{'a':'two'});
    s.preferences({'book':'a'});
    expect(s.view.candidates('new',day),[active]);
    expect(s.view.candidates('review',day),[due]);
    expect(s.view.candidates('unscheduled',day),[recalled]);
    expect(selectWords(s.view,{'state':'已学未排期','book':'a'},day),[recalled]);
    expect(s.view.states[due]!.studied,isFalse);
    expect(s.view.states[recalled]!.due,isNull);
    expect(Insights(s.view,day).recommendation,1);
    s.preferences({'newMin':0,'reviewMin':0});
    expect(Insights(s.view,day).recommendation,0);
    expect(s.view.grades,isEmpty);
    expect(Insights(s.view,day).today.attempts,0);
    s.remove('book','a');
    expect(s.view.activeBook,isEmpty);
    expect(s.view.candidates('new',day),hasLength(3));
  });

  test('首页优先恢复最近活动的队列，关闭不更改未评词',(){
    final second=s.saveWord({'word':'example'}, {});
    final old=s.start([word,second],'先开的练习','review');
    final recent=s.start([word,second],'后开的练习','test',practice:true);
    expect(s.view.openRounds.first.id,recent);
    expect(s.view.rounds[recent]!.start.data['questionType'],'englishToChinese');
    s.skip(old,word);
    expect(s.view.openRounds.first.id,old);
    s.reload();
    expect(s.view.openRounds.first.id,old);
    s.put('close',old,{});
    expect(s.view.openRounds.single.id,recent);
    expect(s.view.states[second]!.count,0);
    expect(s.view.states[second]!.due,isNull);
  });

  test('次日、7 天、30 天按首次正式样本。未来负荷与已逾期不重复',(){
    const d=86400000;
    grade(3,day,mode:'new');
    for(final n in [1,7,30]){
      grade(4,day+n*d,practice:true);
      grade(n==30?2:1,day+n*d+10);
      grade(3,day+n*d+500);
    }
    final i=Insights(s.view,day+30*d+600);
    expect(i.retention,{1:{word:false},7:{word:false},30:{word:true}});
    expect(i.today.practices,1);
    expect(i.today.attempts,2);
    expect(i.today.review.length,1);
    expect(i.forecast(7),1);
    expect(i.forecast(30),1);
    expect(i.overdue,0);
    final later=Insights(s.view,day+d*55);
    expect(later.forecast(30),0);
    expect(later.overdue,1);
  });
}
