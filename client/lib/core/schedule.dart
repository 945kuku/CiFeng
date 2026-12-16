import 'dart:math';

import 'package:fsrs/fsrs.dart' as fs;

import 'model.dart';

/// 版本与参数跟随每一次评价。修改偏好只影响下一次评价，不反向改写历史。
Json scheduleSnapshot(Json prefs) => {
  'engine': prefs['algo'] == 'fsrs' ? 'fsrs-2.0.1' : 'fixed-1',
  'zone': prefs['zone'],
  'retention': prefs['retention'],
  'days': prefs['days'],
};

class Progress {
  int? first, last, due;
  int count = 0, forgotten = 0, streak = 0, rating = 0, step = 0;
  bool paused = false, mastered = false, imported = false;
  fs.Card? memory;
  bool get studied => count > 0 || first != null || imported || mastered;
  bool get needsSchedule=>studied && active && due==null;
  bool get active => !paused && !mastered;
  bool dueAt(int now) => active && due != null && due! <= now;
  double? get difficulty => memory?.difficulty;
  double? get stability => memory?.stability;
}

abstract interface class ReviewRule {
  int next(Progress p, Op op, Calendar calendar);
}

class FixedRule implements ReviewRule {
  @override
  int next(Progress p, Op op, Calendar calendar) {
    final days = (op.data['days'] as List).cast<int>();
    final at = op.effective;
    if (op.rating == 1) {
      p.step = 0;
      return at + 60000;
    }
    if (op.rating == 2) {
      // 费力答对保级。第一阶段当天 10 分钟后再看，之后等半个阶段。
      if (p.step == 0) return at + 600000;
      final gap = days[p.step] - days[p.step - 1];
      return calendar.start(
        calendar.plus(calendar.day(at), max(1, (gap / 2).ceil())),
      );
    }
    final old = p.step;
    p.step = min(days.length - 1, old + (op.rating == 4 ? 2 : 1));
    final interval = old == p.step ? days.last : days[p.step] - days[old];
    return calendar.start(calendar.plus(calendar.day(at), interval));
  }
}

class FsrsRule implements ReviewRule {
  @override
  int next(Progress p, Op op, Calendar calendar) =>
      p.memory!.due.millisecondsSinceEpoch;
}

class Scheduler {
  static final rules = <String, ReviewRule>{
    'fixed-1': FixedRule(),
    'fsrs-2.0.1': FsrsRule(),
  };
  final _schedulers = <double, fs.Scheduler>{};
  Progress replay(Word word, List<Op> history, Calendar cal) {
    final p = Progress();
    if (word.first.isNotEmpty) p.first = cal.start(word.first);
    if (word.due.isNotEmpty) p.due = cal.start(word.due);
    // 只有用户提供的学习标记、首次日期或正式评价能证明已学。改期本身不是学习。
    p.imported = word.personal['learned'] == true;
    for (final op in history) {
      if (op.kind == 'manual') {
        switch (op.data['action']) {
          case 'pause':
            p.paused = true;
          case 'resume':
            p.paused = false;
            p.mastered = false;
          case 'master':
            p.mastered = true;
            p.paused = false;
          case 'due':
            p.due = op.data['due'];
            p.paused = false;
            p.mastered = false;
        }
        continue;
      }
      if (op.kind != 'grade' || op.practice) continue;
      final clock = Calendar(op.data['zone']);
      final retention = (op.data['retention'] as num).toDouble();
      final engine = _schedulers.putIfAbsent(
        retention,
        () => fs.Scheduler(desiredRetention: retention, enableFuzzing: false),
      );
      final at = instant(op.effective);
      // 固定排期下也从真实事件维护 FSRS 状态。切换引擎无需假设早期记忆强度。
      p.memory = engine
          .reviewCard(
            p.memory ?? fs.Card(cardId: 1, due: at),
            fs.Rating.fromValue(op.rating),
            reviewDateTime: at,
          )
          .card;
      p.first = p.first == null ? op.effective : min(p.first!, op.effective);
      p.last = op.effective;
      p.count++;
      p.rating = op.rating;
      if (op.rating == 1) {
        p.forgotten++;
        p.streak = 0;
      } else {
        p.streak++;
      }
      p.step = min(p.step, (op.data['days'] as List).length - 1);
      final rule = rules[op.data['engine']]!;
      p.due = rule.next(p, op, clock);
      if (rule is FsrsRule) {
        p.step = min(p.streak, (op.data['days'] as List).length - 1);
      }
    }
    return p;
  }
}
