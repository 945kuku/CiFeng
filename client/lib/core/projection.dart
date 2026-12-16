import 'model.dart';
import 'schedule.dart';

/// 合并是只读投影。保留每个历史操作，令重试、撤销和离线并发都可重算。
class Projection {
  final Map<String, Op> all = {};
  final Map<String, Word> words = {};
  final Map<String, Json> books = {}, articles = {}, filters = {};
  final Map<String, Progress> states = {};
  final Map<String, Round> rounds = {};
  final Map<String, Op> _activity = {};
  void _recordActivity(Op op) {
    final id = switch (op.kind) {
      'session' || 'time' => op.key,
      'grade' || 'skip' || 'undo' => op.session,
      _ => '',
    };
    if (id.isNotEmpty) _activity[id] = op;
  }

  final Map<String, List<Op>> history = {};
  final Map<String, Set<String>> _finished = {};
  final List<Op> grades = [], times = [];
  final Set<String> undone = {}, _closed = {};
  final Map<String, Map<String, Op>> _latest = {};
  final Map<String, Map<String, String>> _members = {};
  final Scheduler scheduler = Scheduler();
  Op? _tail;
  int get latestTime => _tail?.effective ?? 0;
  Json prefs = {...defaultPrefs};
  late Calendar cal;
  Projection(Iterable<Op> input) {
    final ordered = input.toList()..sort((a, b) => a.compare(b));
    final annotations = <String, Json>{};
    for (final op in ordered) {
      all[op.id] = op;
      _recordActivity(op);
      // 批注按字段合并，另一台设备点收藏不会覆盖新笔记。
      if (op.kind == 'personal') {
        if (op.deleted) {
          annotations.remove(op.key);
        } else {
          (annotations[op.key] ??= {}).addAll(op.data);
        }
      }
      if (!eventKinds.contains(op.kind)) {
        (_latest[op.kind] ??= {})[op.key] = op;
      }
    }
    for (final undo in all.values.where((e) => e.kind == 'undo')) {
      final original = all[undo.key];
      if (original == null ||
          (['grade', 'skip'].contains(original.kind) &&
              original.session == undo.session)) {
        undone.add(undo.key);
      }
    }
    _tail = ordered.lastOrNull;
    // 每个设置独立合并，跨设备更改主题不会覆盖每日目标。
    for (final entry in active('settings')) {
      prefs[entry.key] = entry.data['value'];
    }
    cal = Calendar(prefs['zone']);
    for (final op in active('book')) {
      books[op.key] = op.data;
    }
    for (final op in active('member')) {
      if (books.containsKey(op.data['book'])) {
        (_members[op.data['word']] ??= {})[op.data['book']] = str(
          op.data['chapter'],
        );
      }
    }
    for (final op in active('word')) {
      words[op.key] = Word(
        op.key,
        op.data,
        annotations[op.key] ?? {},
        _members[op.key] ?? {},
      );
    }
    for (final op in active('article')) {
      articles[op.key] = op.data;
    }
    for (final op in active('filter')) {
      filters[op.key] = op.data;
    }
    // 同一轮的同一张卡即使两端都评价，也只采纳最早未撤销的一次。
    // 各自发起的不同轮次则分别计入，所有原始事件仍然可导出。
    final seen = <String>{};
    for (final op in all.values) {
      if (undone.contains(op.id)) continue;
      switch (op.kind) {
        case 'grade':
          if (op.session.isNotEmpty && !seen.add('${op.session}/${op.key}')) {
            continue;
          }
          (_finished[op.session] ??= {}).add(op.key);
          grades.add(op);
          (history[op.key] ??= []).add(op);
        case 'skip':
          (_finished[op.session] ??= {}).add(op.key);
        case 'manual':
          (history[op.key] ??= []).add(op);
        case 'close':
          _closed.add(op.key);
        case 'time':
          times.add(op);
      }
    }
    for (final op in active('session')) {
      rounds[op.key] = Round(
        op,
        _finished[op.key] ?? {},
        _closed.contains(op.key),
      );
    }
    for (final word in words.values) {
      states[word.id] = scheduler.replay(word, history[word.id] ?? [], cal);
    }
  }

  /// 正常刷词只重算本张卡。只接受严格有序、无重复且没有补偿的追加。
  /// 在事务前算好下一状态，提交成功才应用。其余情况统一走完整重放。
  void Function()? prepareAppend(List<Op> batch) {
    if (batch.isEmpty || batch.length > 2) return null;
    var last = _tail;
    final seen = <String>{};
    final actions = <void Function()>[];
    for (final op in batch) {
      if ((last != null && op.compare(last) <= 0) ||
          all.containsKey(op.id) ||
          !seen.add(op.id) ||
          undone.contains(op.id) ||
          op.deleted) {
        return null;
      }
      last = op;
      switch (op.kind) {
        case 'time':
          actions.add(() => times.add(op));
        case 'session':
          if (batch.length != 1 || latest('session', op.key) != null) {
            return null;
          }
          final round = Round(
            op,
            _finished[op.key] ?? {},
            _closed.contains(op.key),
          );
          actions.add(() {
            (_latest['session'] ??= {})[op.key] = op;
            rounds[op.key] = round;
          });
        case 'grade':
        case 'skip':
          final round = rounds[op.session];
          final word = words[op.key];
          if (op != batch.last ||
              word == null ||
              round == null ||
              round.closed ||
              round.done.contains(op.key)) {
            return null;
          }
          if (op.kind == 'grade') {
            final next = scheduler.replay(word, [...?history[op.key], op], cal);
            actions.add(() {
              grades.add(op);
              (history[op.key] ??= []).add(op);
              states[op.key] = next;
            });
          }
          actions.add(() {
            round.done.add(op.key);
            _finished[op.session] = round.done;
          });
        default:
          return null;
      }
    }
    return () {
      for (final op in batch) {
        all[op.id] = op;
        _recordActivity(op);
      }
      for (final commit in actions) {
        commit();
      }
      _tail = last;
    };
  }

  Iterable<Op> active(String kind) =>
      (_latest[kind]?.values ?? const <Op>[]).where((op) => !op.deleted);
  Op? latest(String kind, String key) => _latest[kind]?[key];
  List<Round> get openRounds =>
      rounds.values
          .where((r) => !r.closed && r.nextWord(words) != null)
          .toList()
        ..sort(
          (a, b) =>
              (_activity[b.id] ?? b.start).compare(_activity[a.id] ?? a.start),
        );
  String get activeBook =>
      books.containsKey(prefs['book']) ? prefs['book'] : '';

  /// 首页数字、快速开始和建议共用同一词书范围。自由刷词有独立筛选条件。
  List<String> candidates(String mode, int now) {
    final book = activeBook;
    final ids = switch (mode) {
      'new' => fresh,
      'unscheduled'=>states.keys.where((k)=>states[k]!.needsSchedule).toList(),
      'hard' => hard,
      _ => due(now),
    };
    return ids
        .where(
          (k) =>
              states[k]!.active &&
              (book.isEmpty || words[k]!.books.containsKey(book)),
        )
        .toList();
  }

  List<Op> get formal => grades.where((g) => !g.practice).toList();
  String? idFor(String name) => words.values
      .where((w) => normalized(w.text) == normalized(name))
      .firstOrNull
      ?.id;
  List<String> due(int time) =>
      states.keys.where((k) => states[k]!.dueAt(time)).toList()
        ..sort((a, b) => states[a]!.due!.compareTo(states[b]!.due!));
  List<String> get fresh => states.keys
      .where(
        (k) =>
            !states[k]!.studied && states[k]!.active && states[k]!.due == null,
      )
      .toList();
  List<String> get hard => words.keys
      .where(
        (k) =>
            words[k]!.hard ||
            states[k]!.forgotten >= 2 ||
            [1, 2].contains(states[k]!.rating),
      )
      .toList();
  List<Op> actionsIn(String session) => all.values
      .where(
        (op) =>
            ['grade', 'skip'].contains(op.kind) &&
            op.session == session &&
            !undone.contains(op.id),
      )
      .toList();
}
