import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/controller.dart';
import 'package:wordflow/core/model.dart';
import 'package:wordflow/core/insights.dart';
import 'package:wordflow/core/store.dart';
import 'package:wordflow/core/sync.dart';
import 'package:wordflow/platform.dart';

class TestApi extends Api {
  TestApi() : super('https://127.0.0.1:1');
  late Json Function(Json) onSync;
  @override
  Future<Json> exchange(String token, Json body) async => onSync(body);
  @override
  Future<Json> login(
    String name,
    String password, {
    bool register = false,
  }) async => {
    'address': address,
    'certificate': '',
    'username': name,
    'token': 'temporary',
    'expires': utcNow() + 60000,
    'userId': name,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);
  late Database db;
  late Store s;
  late TestApi api;
  final account = {'userId': newId(), 'token': 'test'};
  setUp(() {
    db = sqlite3.openInMemory();
    addTearDown(db.close);
    api = TestApi();
    addTearDown(api.close);
    s = Store(db, 'user-${account['userId']}');
  });

  test('拒绝错误游标、错账号、内容篡改和缺失回执，撤销中途切换账号的同步', () async {
    s.saveWord({'word': 'cloud'}, {'note': 'original'});
    final count = s.pending;
    Future<void> sync({bool Function()? cancelled}) =>
        Replicator(s, api, account).run(cancelled: cancelled);
    for (final invalid in ['cursor', 'owner', 'body', 'lost', 'cancel']) {
      bool cancelled = false;
      api.onSync = (req) {
        final data = (req['operations'] as List)
            .map((e) => Json.from(e))
            .toList();
        if (invalid == 'owner') data.first['owner'] = newId();
        if (invalid == 'body') data.first['data'] = {'word': 'different'};
        if (invalid == 'cancel') cancelled = true;
        return {
          'cursor': invalid == 'cursor' ? 999 : data.length,
          'more': false,
          'serverTime': utcNow(),
          'changes': data,
          'ack': invalid == 'lost' ? [] : data,
        };
      };
      if (invalid == 'cancel') {
        await sync(cancelled: () => cancelled);
      } else {
        await expectLater(sync(), throwsFormatException);
      }
      expect(s.pending, count);
      expect(s.cursor, 0);
      expect(s.success, isNull);
      expect(s.view.words.values.single.text, 'cloud');
    }
  });

  test('多批次 6 小时偏差每条只应用一次，后续评价沿用偏移', () async {
    const drift = 6 * 3600000;
    final before = utcNow();
    final words = [
      for (int i = 0; i < 163; i++) s.op('word', 'w$i', {'word': 'word$i'}),
    ];
    s.add(words);
    var calls = 0;
    api.onSync = (req) {
      calls++;
      expect(
        (req['clientTime'] as int) - utcNow(),
        inInclusiveRange(-2000, 2000),
      );
      final data = (req['operations'] as List)
          .map((e) => Json.from(e))
          .toList();
      for (final op in data) {
        if (op['at'] == op['effective']) op['effective'] += drift;
      }
      return {
        'cursor': req['cursor'] + data.length,
        'more': false,
        'serverTime': utcNow() + drift,
        'changes': data,
        'ack': data,
      };
    };
    await Replicator(s, api, account).run();
    expect(calls, 3);
    expect(s.pending, 0);
    expect(s.cursor, words.length);
    for (final w in words) {
      expect(s.view.all[w.id]!.effective, w.at + drift);
    }
    final note = s.op('personal', 'w0', {'note': 'ok'});
    expect(note.at, greaterThanOrEqualTo(before - 100));
    expect(note.effective - note.at, closeTo(drift, 100));
    s.add([note]);
    await Replicator(s, api, account).run();
    expect(s.view.all[note.id]!.effective, note.effective);
  });

  test('重算校验和也不能恢复损坏的设置、内容或不合理的评价', () {
    final guest = Store(db);
    guest.saveWord({'word': 'safe'}, {});
    for (final invalid in [
      guest.op('settings', 'goal', {'value': -1}),
      guest.op('settings', 'days', {
        'value': [1, 2, 2],
      }),
      guest.op('settings', 'zone', {'value': 'invalid'}),
      guest.op('article', 'note', {'body': 4}),
      guest.op('personal', 'w', {'first': '2026-02-29'}),
      guest.op('filter', 'q', {
        'query': {'due': 'yes'},
        'name': 'range',
      }),
      guest.op('grade', 'w', {'rating': 8}),
      guest.op('grade', 'w', {'_deleted': true}),
    ]) {
      final payload = jsonEncode({
        'version': 1,
        'scope': 'guest',
        'operations': [invalid.json],
      });
      final bytes = utf8.encode(
        jsonEncode({
          'wordflow': payload,
          'sha256': sha256.convert(utf8.encode(payload)).toString(),
        }),
      );
      expect(() => guest.inspectBackup(bytes), throwsFormatException);
      expect(
        () => guest.restore([invalid], replace: true),
        throwsFormatException,
      );
      guest.reload();
      expect(guest.view.words.values.single.text, 'safe');
    }
  });

  test('同轮并发只计一张，撤销后保留另一端的回答。笔记和收藏可独立合并', () {
    final id = s.saveWord({'word': 'bridge'}, {'note': 'old', 'star': false});
    final session = s.start([id], 'sync', 'review');
    final now = utcNow();
    s.grade(
      session,
      id,
      3,
      shown: now - 2000,
      revealed: now - 1000,
      recall: 1000,
    );
    final original = s.view.grades.single;
    final other = Op(
      newId(),
      newId(),
      'grade',
      id,
      original.at + 1,
      original.effective + 1,
      {...original.data, 'rating': 1},
    );
    s.add([other]);
    s.annotate(id, {'note': 'edit'});
    s.add([
      s.op('personal', id, {'star': true}),
    ]);
    expect(s.view.words[id]!.note, 'edit');
    expect(s.view.words[id]!.star, isTrue);
    expect(s.view.grades.single.id, original.id);
    expect(Insights(s.view, s.now()).today.attempts, 1);
    s.put('undo', original.id, {'session': session});
    expect(s.view.grades.single.id, other.id);
    expect(s.view.states[id]!.forgotten, 1);
    expect(s.view.rounds[session]!.done.length, 1);
    expect(s.view.all.values.where((o) => o.kind == 'grade').length, 2);
  });

  test('本机凭据恢复与登录切换隔离访客、两个账号和未传队列', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      Device.channel,
      (c) async => c.arguments,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(Device.channel, null));
    final a = newId(), b = newId();
    final c = FlowController(db, automatic: false);
    c.change((s) => s.saveWord({'word': 'guest'}, {}));
    await c.login(api, a, 'unused', true);
    expect(c.view.words, isEmpty);
    c.change((s) => s.saveWord({'word': 'alpha'}, {}));
    final count = c.store.pending;
    expect(count, greaterThan(0));
    c.dispose();
    final reopened = FlowController(db, automatic: false);
    addTearDown(reopened.dispose);
    await reopened.restoreAccount();
    expect(reopened.view.words.values.single.text, 'alpha');
    await reopened.logout();
    expect(reopened.view.words.values.single.text, 'guest');
    await reopened.login(api, b, 'unused', true);
    expect(reopened.view.words, isEmpty);
    expect(reopened.store.pending, 0);
    await reopened.logout();
    await reopened.login(api, a, 'unused', false);
    expect(reopened.view.words.values.single.text, 'alpha');
    expect(reopened.store.pending, count);
  });
  test('拒绝局域网明文、嵌入用户名、伪证书与混入私钥，公开证书可读', () {
    for (final url in [
      'http://192.168.0.2',
      'https://bad@host',
      'https://host?a=2',
    ]) {
      expect(() => Api(url), throwsFormatException);
    }
    for (final text in [
      'abc',
      '-----BEGIN PRIVATE KEY-----',
      '-----BEGIN CERTIFICATE-----\nabc\n-----END CERTIFICATE-----',
    ]) {
      expect(() => Api('https://127.0.0.1', text), throwsFormatException);
    }
    final pem = File('../.local/http-test/public-127.0.0.1-avd.pem');
    if (pem.existsSync()) {
      final text = pem.readAsStringSync();
      expect(publicFingerprint(text), hasLength(64));
      Api('https://127.0.0.1', text).close();
      expect(
        () => publicFingerprint('$text\n-----BEGIN PRIVATE KEY-----'),
        throwsFormatException,
      );
    }
  });
}
