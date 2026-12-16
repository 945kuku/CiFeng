// 独立 Release 测试入口，不读取应用正式词库。测试身份和证书由构建时的临时配置传入。
import 'dart:io';
import 'dart:convert';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:dio/dio.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/core/model.dart';
import 'package:wordflow/core/store.dart';
import 'package:wordflow/core/sync.dart';

const username = String.fromEnvironment('RELAY_USER');
const password = String.fromEnvironment('RELAY_PASS');
const pem = String.fromEnvironment('RELAY_PEM');
const source = String.fromEnvironment('RELAY_URL');
final phone = Platform.isAndroid;
void log(String text) {
  debugPrintSynchronously('WFRelay $text');
  if (!phone) {
    File('relay.log')
        .writeAsStringSync('$text\n', mode: FileMode.append, flush: true);
  }
}

void check(bool ok, String label) {
  if (!ok) throw StateError(label);
}

class LossAfterCommit extends Api {
  LossAfterCommit(super.address, super.certificate);
  @override
  Future<Json> exchange(String token, Json body) async {
    await super.exchange(token, body);
    throw const SocketException('模拟服务已提交但回执中断');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  try {
    tz.initializeTimeZones();
    check(username.isNotEmpty && pem.isNotEmpty, '缺少测试参数');
    final base = source.replaceAll(
      '127.0.0.1',
      phone ? '10.0.2.2' : '127.0.0.1',
    );
    final cert = utf8.decode(base64Decode(pem));
    final api = Api(base, cert);
    await api.ping();
    log('HTTPS protocol 1 ${Platform.operatingSystem}');
    Json? active;
    for (int i = 0; i < 60; i++) {
      try {
        active = await api.login(username, password, register: phone);
        break;
      } on DioException catch (e) {
        if (phone && e.response?.statusCode == 409) {
          active = await api.login(username, password);
          break;
        }
        if (e.response?.statusCode != 401 || i > 15) rethrow;
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
    final session = active!;
    final scope = 'user-${session['userId']}';
    final dir = Directory.systemTemp.createTempSync('wf_relay_');
    final path = '${dir.path}/test.sqlite';
    var db = sqlite3.open(path);
    var s = Store(db, scope);
    Future<void> sync() => Replicator(s, api, session).run();
    Future<void> waitFor(bool Function() ok, String name) async {
      for (int n = 0; n < 130; n++) {
        await sync();
        if (ok()) return;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      throw StateError('timeout $name');
    }

    void marker(String key) => s.put('book', key, {'name': key});
    void rate(String round, String k, int r) {
      final now = s.now();
      s.grade(
        round,
        k,
        r,
        shown: now - 3000,
        revealed: now - 1200,
        recall: 1800,
        spent: 3000,
      );
    }

    final ids = [for (int n = 0; n < 30; n++) keyOf('relay$n')];
    late String round;
    if (phone) {
      s.preferences({'algo': 'fsrs', 'retention': .87});
      marker('demo');
      s.add([
        for (int i = 0; i < 30; i++) ...[
          s.op('word', ids[i], {'word': 'relay$i', 'meaning': '测试第 $i 词'}),
          s.op('personal', ids[i], {'note': '测试笔记 $i', 'star': true}),
          s.member(ids[i], 'demo', 'A'),
        ],
      ]);
      s.put('article', 'story', {
        'body': 'A cloud.',
        'title': '测试',
        'translation': '云',
        'targets': ['cloud'],
        'created': s.now(),
      });
      s.put('filter', 'scheme', {
        'name': '我的模糊词',
        'query': {
          'range': '近 7 天',
          'rating': 2,
          'ids': [ids.first],
        },
      });
      round = s.start(ids, '接力', 'new');
      for (final id in ids.take(15)) {
        rate(round, id, 3);
      }
      marker('phoneHalf');
      final pending = s.pending;
      db.close();
      db = sqlite3.open(path);
      s = Store(db, scope);
      check(
        s.pending == pending && s.view.rounds[round]!.done.length == 15,
        '离线冷启动',
      );
      final loss = LossAfterCommit(base, cert);
      try {
        await Replicator(s, loss, session).run();
        throw StateError('没有模拟中断');
      } on SocketException {
        check(s.pending == pending && s.cursor == 0, '丢回执');
      } finally {
        loss.close();
      }
      await sync();
      log('15/30 persisted and replayed after lost response');
      await waitFor(
        () => s.view.books.containsKey('desktopDone'),
        'desktopDone',
      );
      check(s.view.grades.length == 30 && s.view.openRounds.isEmpty, '电脑接力结果');
      log('30/30 visible after desktop completion');
    } else {
      await waitFor(() => s.view.books.containsKey('phoneHalf'), 'phoneHalf');
      final r = s.view.openRounds.single;
      round = r.id;
      check(
        r.done.length == 15 &&
            r.remaining(s.view.words).join() == ids.skip(15).join(),
        '续学顺序',
      );
      check(
        s.view.prefs['retention'] == .87 &&
            s.view.words[ids.first]!.note == '测试笔记 0' &&
            s.view.articles.length == 1 &&
            s.view.filters['scheme']?['query']['rating'] == 2 &&
            s.view.words[ids.first]!.books['demo'] == 'A',
        '跨端设置和词条',
      );
      log('15/30 received, exact remaining 15');
      for (final id in ids.skip(15)) {
        rate(round, id, 4);
      }
      marker('desktopDone');
      await sync();
      log('desktop completed 30/30');
    }
    // 双端先收到同一个待复习会话，再由驱动脚本停掉隔离服务。客户端不能改用其他地址。
    if (phone) {
      s.start([ids[2]], '并发同轮', 'review');
      marker('dualReady');
      await sync();
    } else {
      await waitFor(() => s.view.books.containsKey('dualReady'), 'dualReady');
    }
    final both = s.view.openRounds.single.id;
    Future<void> waitEndpoint(bool target) async {
      for (int i = 0; i < 90; i++) {
        var reachable = true;
        try {
          await api.ping();
        } on DioException {
          reachable = false;
        }
        if (reachable == target) return;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      throw StateError('未观察到预期的服务状态');
    }

    log('READY_FOR_OUTAGE');
    await waitEndpoint(false);
    rate(both, ids[2], phone ? 3 : 4);
    s.annotate(
      ids[2],
      phone ? {'note': 'phone independent note'} : {'star': false},
    );
    final shared = ids.first;
    final single = s.start([shared], '独立复习', 'review');
    rate(single, shared, phone ? 1 : 2);
    s.annotate(shared, {'note': phone ? 'phone edit' : 'desktop edit'});
    if (phone) {
      s.remove('word', ids.last);
    } else {
      s.put('word', ids.last, {'word': 'relay29', 'meaning': 'new definition'});
    }
    marker(phone ? 'offlineA' : 'offlineB');
    try {
      await sync();
      throw StateError('离线请求意外成功');
    } on DioException {
      check(s.pending > 0, '不可达时发件箱未保留');
    }
    final remaining = s.pending;
    db.close();
    db = sqlite3.open(path);
    s = Store(db, scope);
    check(
      s.pending == remaining && s.view.states[ids[2]]!.count == 2,
      '断网重启未保留',
    );
    log('OFFLINE_PERSISTED $remaining');
    await waitEndpoint(true);
    await waitFor(
      () =>
          s.view.books.containsKey('offlineA') &&
          s.view.books.containsKey('offlineB'),
      'offline',
    );
    check(s.view.grades.length == 33, '两端独立历史未保留');
    check(
      s.view.states[ids[2]]!.count == 2 &&
          s.view.rounds[both]!.done.length == 1,
      '同轮重复计数',
    );
    check(
      !s.view.words[ids[2]]!.star &&
          s.view.words[ids[2]]!.note == 'phone independent note',
      '跨字段合并失败',
    );
    marker(phone ? 'bothA' : 'bothB');
    await sync();
    if (phone) {
      await waitFor(() => s.view.books.containsKey('bothB'), 'bothB');
      s.undo(single);
      marker('compensated');
      await sync();
    } else {
      await waitFor(() => s.view.books.containsKey('compensated'), 'undo');
    }
    await sync();
    check(
      s.view.grades.length == 32 && s.view.states[shared]!.count == 2,
      '补偿后计数',
    );
    check(
      s.pending == 0 &&
          s.view.all.values.where((o) => o.kind == 'grade').length == 34,
      '原始事件未保留',
    );
    check(Store(db, 'guest').view.words.isEmpty, '访客隔离');
    log('34 original, 32 effective after same-round merge and undo');
    final p = s.view.states[shared]!;
    final snap = [
      p.due,
      p.difficulty,
      p.stability,
      p.rating,
      s.view.words[shared]!.note,
      s.view.words.containsKey(ids.last),
      s.view.grades.length,
      s.view.states[ids[2]]!.due,
      s.view.states[ids[2]]!.stability,
      s.view.states[ids[2]]!.difficulty,
      s.view.states[ids[2]]!.rating,
      s.cursor,
    ];
    log('CONVERGED ${jsonEncode(snap)}');
    await api.logout(session['token']);
    try {
      await sync();
      throw StateError('令牌未注销');
    } on DioException catch (e) {
      check(e.response?.statusCode == 401, '退出后应拒绝同步');
    }
    api.close();
    db.close();
    dir.deleteSync(recursive: true);
    log('PASS');
    exit(0);
  } catch (e, st) {
    log(
      'FAIL ${friendlyError(e)} ${e is DioException ? e.response?.statusCode : ''} ${st.toString().split('\n').take(4).join(' ')}',
    );
    exit(1);
  }
}
