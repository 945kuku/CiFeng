import 'dart:math';

import 'model.dart';
import 'projection.dart';

const sorts = ['随机', '字母', '学习时间', '遗忘次数', '熟练度', '到期时间'];
const dateRanges = [
  '不限',
  '今天',
  '昨天',
  '近 3 天',
  '近 7 天',
  '近 15 天',
  '近 30 天',
  '自定义',
];
const groups = ['今日新词', '今日遗忘', '今日模糊', '长期难词', '自选'];
const defaultFilter = <String, dynamic>{
  'range': '不限',
  'basis': '首次学习',
  'start': '',
  'end': '',
  'book': '',
  'chapter': '',
  'tag': '',
  'state': '全部',
  'due': false,
  'star': false,
  'rating': 0,
  'forgot': 0,
  'count': 0,
  'sort': '随机',
  'ids': <String>[],
};

List<String> selectWords(
  Projection v,
  Json query,
  int now, {
  bool shuffle = false,
}) {
  final q = {...defaultFilter, ...query};
  final ids = strings(q['ids']).toSet();
  final today = v.cal.day(now);
  String start = '', end = '';
  if (q['range'] == '自定义') {
    start = q['start'];
    end = q['end'];
  } else if (q['range'] != '不限') {
    final days = number(RegExp(r'\d+').firstMatch(q['range'])?.group(0), 1);
    end = q['range'] == '昨天' ? v.cal.plus(today, -1) : today;
    start = v.cal.plus(end, 1 - days);
  }
  final list = v.words.keys.where((id) {
    final word = v.words[id]!;
    final p = v.states[id]!;
    if (ids.isNotEmpty && !ids.contains(id)) return false;
    if (q['book'] != '' && !word.books.containsKey(q['book'])) return false;
    if (q['chapter'] != '' &&
        !(q['book'] == '' ? word.books.values : [str(word.books[q['book']])])
            .contains(q['chapter'])) {
      return false;
    }
    if (q['tag'] != '' && !word.tags.contains(q['tag'])) return false;
    if (q['state'] == '已学' && !p.studied || q['state'] == '未学' && p.studied) {
      return false;
    }
    if (q['state']=='已学未排期' && !p.needsSchedule) return false;
    if (q['state'] == '已暂停' && !p.paused ||
        q['state'] == '已掌握' && !p.mastered) {
      return false;
    }
    if (q['due'] && !p.dueAt(now) || q['star'] && !word.star) return false;
    if (p.forgotten < number(q['forgot']) || p.count < number(q['count'])) {
      return false;
    }
    if (q['rating'] != 0 && p.rating != q['rating']) return false;
    if (start.isNotEmpty || end.isNotEmpty) {
      final time = q['basis'] == '首次学习' ? p.first : p.last;
      if (time == null) return false;
      final day = v.cal.day(time);
      if (day.compareTo(start) < 0 ||
          end.isNotEmpty && day.compareTo(end) > 0) {
        return false;
      }
    }
    return true;
  }).toList();
  int value(String k) {
    final p = v.states[k]!;
    return switch (q['sort']) {
      '学习时间' => -(p.first ?? 0),
      '遗忘次数' => -p.forgotten,
      '熟练度' => p.rating,
      '到期时间' => p.due ?? 9000000000000000,
      _ => 0,
    };
  }

  if (q['sort'] == '随机' && shuffle) {
    list.shuffle();
  } else {
    list.sort((a, b) {
      final cmp = value(a).compareTo(value(b));
      return cmp != 0
          ? cmp
          : normalized(v.words[a]!.text)
                .compareTo(normalized(v.words[b]!.text));
    });
  }
  return list;
}

class DayStats {
  final Set<String> fresh = {}, review = {}, forgot = {}, fuzzy = {};
  int elapsed = 0, attempts = 0, practices = 0, recall = 0, samples = 0;
  bool get active => attempts + practices > 0 || elapsed >= 1000;
}

/// 事件按结束时间递增，只需合并相交的尾部区间。包含、部分重叠都不会双计。
class _Intervals {
  final List<(int, int)> _segments = [];
  int total = 0;
  void add(int start, int end) {
    if (start >= end) return;
    while (_segments.isNotEmpty && _segments.last.$2 >= start) {
      final (a, b) = _segments.removeLast();
      start = min(start, a);
      end = max(end, b);
      total -= b - a;
    }
    _segments.add((start, end));
    total += end - start;
  }
}

class Insights {
  final Projection view;
  int now;
  final Map<String, DayStats> days = {};
  final Map<String, int> load = {};
  final Map<String, int> sessionTimes = {};
  final Map<int, Map<String, bool>> retention = {1: {}, 7: {}, 30: {}};
  late final String date;
  DayStats on(String date) => days.putIfAbsent(date, DayStats.new);
  DayStats get today => on(date);
  int overdue = 0;
  int get streak {
    var day = today.active ? date : view.cal.plus(date, -1);
    var n = 0;
    while (days[day]?.active == true) {
      n++;
      day = view.cal.plus(day, -1);
    }
    return n;
  }

  final _seen = <String>{};
  final _dueByWord = <String, String>{};
  final _sessions = <String, _Intervals>{}, _daily = <String, _Intervals>{};
  final _study = _Intervals();
  int _grades = 0, _times = 0;
  Insights(this.view, this.now) {
    date = view.cal.day(now);
    for (final id in view.states.keys) {
      _updateLoad(id);
    }
    _advance();
  }

  /// 单调追加时沿用当天索引，撤销、换日、乱序合并、切换账号则从头计算。
  Insights refreshed(Projection current, int at) {
    if (!identical(view, current) || view.cal.day(at) != date) {
      return Insights(current, at);
    }
    now = at;
    _advance();
    return this;
  }

  void _updateLoad(String id) {
    final p = view.states[id];
    final day = p == null || p.due == null || !p.active
        ? null
        : view.cal.day(p.due!);
    final old = _dueByWord[id];
    if (day == old) return;
    if (old != null) {
      _dueByWord.remove(id);
      if (old.compareTo(date) < 0) {
        overdue--;
      } else if (load[old] == 1) {
        load.remove(old);
      } else {
        load[old] = load[old]! - 1;
      }
    }
    if (day == null) return;
    _dueByWord[id] = day;
    if (day.compareTo(date) < 0) {
      overdue++;
    } else {
      load[day] = (load[day] ?? 0) + 1;
    }
  }

  void _advance() {
    final cal = view.cal;
    while (_grades < view.grades.length) {
      final g = view.grades[_grades++];
      final day = cal.day(g.effective);
      final stats = on(day);
      if (g.practice) {
        stats.practices++;
        continue;
      }
      stats.attempts++;
      _updateLoad(g.key);
      final first = view.states[g.key]?.first;
      final isFirst = _seen.add(g.key);
      if (isFirst && (first == null || first == g.effective)) {
        stats.fresh.add(g.key);
      } else {
        stats.review.add(g.key);
      }
      if (g.rating == 1) stats.forgot.add(g.key);
      if (g.rating == 2) stats.fuzzy.add(g.key);
      if (g.data['known'] == true || g.data['mode'] == 'new') continue;
      stats.recall += number(g.data['recall']);
      stats.samples++;
      if (first == null) continue;
      // 只取首次学习后的第 N 个自然日内第一次独立自评，先错后对不覆盖。
      final n = cal.gap(cal.day(first), day);
      retention[n]?.putIfAbsent(g.key, () => g.rating >= 2);
    }
    while (_times < view.times.length) {
      final op = view.times[_times++];
      final end = op.effective;
      var start = end - number(op.data['ms']);
      final times = _sessions.putIfAbsent(op.key, _Intervals.new)
        ..add(start, end);
      sessionTimes[op.key] = times.total;
      while (start < end) {
        final day = cal.day(start);
        final next = min(end, cal.start(cal.plus(day, 1)));
        if (next <= start) break;
        final spans = _daily.putIfAbsent(day, _Intervals.new)..add(start, next);
        on(day).elapsed = spans.total;
        if (day == date && ['review', 'new'].contains(op.data['mode'])) {
          _study.add(start, next);
        }
        start = next;
      }
    }
  }

  int forecast(int n) => List.generate(
    n,
    (i) => load[view.cal.plus(date, i + 1)] ?? 0,
  ).fold(0, (a, b) => a + b);
  List<String> group(String scope, List<String> chosen) {
    final result = switch (scope) {
      '今日新词' => today.fresh,
      '今日遗忘' => today.forgot,
      '今日模糊' => today.fuzzy,
      '长期难词' => view.hard,
      _ => chosen,
    };
    return result.where(view.words.containsKey).toSet().toList();
  }

  int get recommendation {
    final prefs = view.prefs;
    final remaining = min(view.candidates('new',now).length,
      max(0, number(prefs['goal']) - today.fresh.length));
    final last = view.grades.reversed.where((g) => !g.practice).take(120);
    int average(String type, int fallback) {
      final costs = last
          .where((g) => g.data['mode'] == type && number(g.data['spent']) > 0)
          .map((g) => number(g.data['spent']))
          .toList();
      return costs.isEmpty
          ? fallback
          : costs.reduce((a, b) => a + b) ~/ costs.length;
    }

    final dueTime =
        average('review', 8000) * view.candidates('review', now).length;
    final newTime = average('new', 16000);
    final budget =
        (number(prefs['reviewMin']) + number(prefs['newMin'])) * 60000;
    final spent = _study.total;
    return min(
      remaining,
      max(0, budget - spent - dueTime) ~/ max(1000, newTime),
    );
  }
}

/// 以单调时钟测量前台活动，后台和长时间无操作不积累。
class ActiveClock {
  final int idleMs;
  int previous, activity, elapsed = 0;
  bool paused = false;
  ActiveClock(int now, {this.idleMs = 45000}) : previous = now, activity = now;
  int tick(int now, {bool interact = false}) {
    final delta = max(0, min(now, activity + idleMs) - previous);
    if (!paused && now - previous <= idleMs) elapsed += delta;
    previous = now;
    if (interact) activity = now;
    return elapsed;
  }

  void pause(int now) {
    tick(now);
    paused = true;
  }

  void resume(int now) {
    previous = activity = now;
    paused = false;
  }
}
