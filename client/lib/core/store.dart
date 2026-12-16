import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'model.dart';
import 'schedule.dart';
import 'validation.dart';
import 'projection.dart';

/// 单表追加日志同时充当发件箱。pending 只在带游标的服务端回执事务里清除。
/// scope 是 guest 或服务端生成的账号 UUID 所属的本地分区，永不按当前用户名猜测归属。
class Store {
  final Database db;
  final String scope;
  late final String device;
  late Projection view;
  int _last = 0;
  Store(this.db, [this.scope = 'guest']) {
    db.execute(
      'PRAGMA busy_timeout=5000; PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;',
    );
    db.execute('''
    CREATE TABLE IF NOT EXISTS meta(scope TEXT NOT NULL,name TEXT NOT NULL,value TEXT NOT NULL,PRIMARY KEY(scope,name));
    CREATE TABLE IF NOT EXISTS ops(scope TEXT NOT NULL,id TEXT NOT NULL,body TEXT NOT NULL,pending INTEGER NOT NULL,PRIMARY KEY(scope,id));
    CREATE INDEX IF NOT EXISTS op_queue ON ops(scope,pending);
    PRAGMA user_version=1;''');
    db.execute("INSERT OR IGNORE INTO meta VALUES ('device','id',?)", [
      newId(),
    ]);
    device = db
        .select("SELECT value FROM meta WHERE scope='device' AND name='id'")
        .single['value'];
    reload();
  }
  String? read(String key) => db.select(
    'SELECT value FROM meta WHERE scope=? AND name=?',
    [scope, key],
  ).firstOrNull?['value'];
  void write(String key, Object value) => db.execute(
    'INSERT OR REPLACE INTO meta VALUES (?,?,?)',
    [scope, key, value.toString()],
  );
  int get offset => number(read('offset'));
  int now() => utcNow() + offset;
  int get cursor => number(read('cursor'));
  int get pending => scope == 'guest'
      ? 0
      : db.select('SELECT count(*) AS n FROM ops WHERE scope=? AND pending=1', [
          scope,
        ]).single['n'];
  int? get success => int.tryParse(read('success') ?? '');
  List<Op> outbound() => db
      .select(
        'SELECT body FROM ops WHERE scope=? AND pending=1 ORDER BY rowid LIMIT 80',
        [scope],
      )
      .map(_decode)
      .toList();
  Op _decode(Row row) => Op.from(jsonDecode(row['body']));
  void reload() {
    view = Projection(
      db
          .select('SELECT body FROM ops WHERE scope=? ORDER BY rowid', [scope])
          .map(_decode),
    );
    _last = view.latestTime;
  }

  // 导入预览共用一个时间戳，不消耗逻辑时钟，取消预览不会把后续评价推到未来。
  int get nextStamp {
    final raw = now();
    return raw <= _last && _last - raw < 10000 ? _last + 1 : raw;
  }

  Op op(String kind, String key, Json data, {int? at}) {
    final stamp = at ?? nextStamp;
    if (at == null) _last = stamp;
    // 两个时间不同即已应用估算偏差。服务端重试时不再二次平移。
    return Op(newId(), device, kind, key, at ?? stamp - offset, stamp, data);
  }

  void _inTransaction(void Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      action();
      db.execute('COMMIT');
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _insert(Iterable<Op> items, {required bool local}) {
    final insert = db.prepare(
      'INSERT OR IGNORE INTO ops(scope,id,body,pending) VALUES(?,?,?,?)',
    );
    try {
      for (final item in items) {
        insert.execute([
          scope,
          item.id,
          jsonEncode(item.json),
          local && scope != 'guest' ? 1 : 0,
        ]);
      }
    } finally {
      insert.close();
    }
  }

  /// 重复投递允许服务器校准 effective，其他源字段始终不可变。
  List<Op> _verified(Iterable<Op> items, {bool replacement = false}) {
    final distinct = <String, Op>{};
    for (final op in items) {
      validateOperation(op);
      final existing =
          distinct[op.id] ?? (replacement ? null : view.all[op.id]);
      if (existing != null && !sameSource(existing, op)) {
        throw const FormatException('相同操作编号对应不同内容，已拒绝覆盖');
      }
      if (distinct.containsKey(op.id) &&
          distinct[op.id]!.effective != op.effective) {
        throw const FormatException('同一批记录包含冲突的时间');
      }
      distinct[op.id] = op;
    }
    return distinct.values.toList();
  }

  void add(Iterable<Op> items) {
    final batch = _verified(items);
    if (batch.isEmpty) return;
    final append = view.prepareAppend(batch);
    if (append != null) {
      _inTransaction(() => _insert(batch, local: true));
      append();
    } else {
      final combined = {...view.all};
      for (final op in batch) {
        combined.putIfAbsent(op.id, () => op);
      }
      final next = Projection(combined.values);
      _inTransaction(() => _insert(batch, local: true));
      view = next;
    }
    _last = view.latestTime;
  }

  /// 先试算投影再落盘。失败时不前移游标，不清除待传标记。
  void receive(
    List<Op> rows,
    List<Op> ack,
    int nextCursor,
    int correction, {
    bool complete = false,
  }) {
    final changes = {
      for (final op in _verified([...rows, ...ack])) op.id: op,
    };
    // 回传自己已知的事件时，只有服务端调整过时间才需要重算排期。
    final unchanged = changes.values.every(
      (op) => view.all[op.id]?.effective == op.effective,
    );
    final next = unchanged
        ? view
        : Projection({...view.all, ...changes}.values);
    _inTransaction(() {
      if (!unchanged) _insert(changes.values, local: false);
      for (final op in changes.values) {
        db.execute('UPDATE ops SET body=?, pending=0 WHERE scope=? AND id=?', [
          jsonEncode(op.json),
          scope,
          op.id,
        ]);
      }
      write('cursor', nextCursor);
      write('offset', correction);
      if (complete) write('success', utcNow() + correction);
    });
    view = next;
    _last = next.latestTime;
  }

  void put(String kind, String key, Json data) => add([op(kind, key, data)]);
  void remove(String kind, String key) => put(kind, key, {'_deleted': true});
  void preferences(Json changes) => add([
    for (final e in changes.entries)
      if (defaultPrefs.containsKey(e.key))
        op('settings', e.key, {'value': e.value}),
  ]);
  String saveWord(
    Json dict,
    Json personal, {
    String? id,
    Map<String, String>? books,
  }) {
    if (str(dict['word']).trim().isEmpty) throw const FormatException('请填写单词');
    final sense = str(dict['sense']).trim();
    final key =
        id ??
        keyOf(
          sense.isEmpty ? dict['word'] : '${normalized(dict['word'])}/$sense',
        );
    final previous = view.words[key];
    final patch = changedFields(previous?.personal, personal);
    final batch = [
      if (!sameJson(previous?.dictionary, dict)) op('word', key, {...dict}),
      if (patch.isNotEmpty) op('personal', key, patch),
    ];
    if (books != null) {
      for (final old in view.words[key]?.books.keys ?? <String>[]) {
        if (!books.containsKey(old)) {
          batch.add(op('member', keyOf('$old/$key'), {'_deleted': true}));
        }
      }
      for (final item in books.entries) {
        if (previous?.books[item.key] != item.value) {
          batch.add(member(key, item.key, item.value));
        }
      }
    }
    add(batch);
    return key;
  }

  Op member(String word, String book, String chapter) => op(
    'member',
    keyOf('$book/$word'),
    {'word': word, 'book': book, 'chapter': chapter},
  );
  void annotate(String id, Json changes) => put('personal', id, {...changes});
  String start(
    List<String> ids,
    String title,
    String mode, {
    bool practice = false,
    int? minutes,
  }) {
    final key = newId();
    final list = ids.toSet().where(view.words.containsKey).toList();
    if (list.isEmpty) throw const FormatException('没有符合条件的单词');
    if (list.length > 3000) throw const FormatException('请分批学习，每轮最多 3000 个词');
    put('session', key, {
      'ids': list,
      'title': title,
      'mode': mode,
      if(mode=='test') 'questionType':QuestionType.englishToChinese.name,
      'practice': practice,
      'minutes': minutes ?? view.prefs['${mode}Min'] ?? 8,
    });
    return key;
  }

  void grade(
    String session,
    String word,
    int rating, {
    required int shown,
    required int revealed,
    required int recall,
    int? at,
    int spent = 0,
    bool known = false,
    List<Op> extra = const [],
  }) {
    final round = view.rounds[session]!;
    if (!round.remaining(view.words).contains(word) ||
        round.closed ||
        rating < 1 ||
        rating > 4) {
      return;
    }
    add([
      ...extra,
      op('grade', word, {
        'rating': rating,
        'session': session,
        'practice': round.practice,
        'mode': round.mode,
        'shown': shown,
        'revealed': revealed,
        'recall': recall,
        'spent': spent,
        'known': known,
        ...scheduleSnapshot(view.prefs),
      }, at: at),
    ]);
  }

  void skip(String session, String word) =>
      put('skip', word, {'session': session});
  void undo(String session) {
    final target = view.actionsIn(session).lastOrNull;
    if (target != null) put('undo', target.id, {'session': session});
  }

  List<int> backup() {
    final payload = jsonEncode({
      'version': 1,
      'scope': scope,
      'operations': view.all.values.map((o) => o.json).toList(),
    });
    return utf8.encode(
      jsonEncode({
        'wordflow': payload,
        'sha256': sha256.convert(utf8.encode(payload)).toString(),
      }),
    );
  }

  List<Op> inspectBackup(List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    final payload = json['wordflow'] as String;
    if (sha256.convert(utf8.encode(payload)).toString() != json['sha256']) {
      throw const FormatException('备份完整性校验失败');
    }
    final root = jsonDecode(payload);
    if (root['version'] != 1) throw const FormatException('不支持此版本的备份');
    if (root['scope'] != scope && scope != 'guest') {
      throw const FormatException('请在原账号恢复，或先恢复到本地访客再确认迁移');
    }
    final items = _verified(
      (root['operations'] as List).map((o) => Op.from(o)),
      replacement: true,
    );
    Projection(items);
    return items;
  }

  void restore(List<Op> items, {bool replace = false}) {
    if (!replace) {
      add(items);
      return;
    }
    if (scope != 'guest') throw const FormatException('登录状态只支持合并恢复');
    final checked = _verified(items, replacement: true);
    final next = Projection(checked);
    _inTransaction(() {
      db.execute('DELETE FROM ops WHERE scope=?', [scope]);
      _insert(checked, local: true);
    });
    view = next;
    _last = next.latestTime;
  }
}
