import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:sqlite3/sqlite3.dart';

import 'core/model.dart';
import 'core/projection.dart';
import 'core/store.dart';
import 'core/insights.dart';
import 'core/sync.dart';
import 'platform.dart';

final appProvider = ChangeNotifierProvider<FlowController>(
  (ref) => throw StateError('未打开数据库'),
);

class FlowController extends ChangeNotifier {
  final Database db;
  late Store store;
  late Insights insights;
  final Set<String> chosen = {};
  Json? account;
  bool syncing = false, foreground = true, disposed = false;
  String? failure;
  int _failed = 0;
  Timer? _retry, _push, _interfaces;
  String? _links;
  // Windows 只检查本机网卡，不探测第三方站点。离线期间网络变化可提前重试。
  Future<void> _checkNetwork() async {
    if (guest || disposed || !foreground || syncing) return;
    final identity = store;
    try {
      final links = await NetworkInterface.list(includeLinkLocal: false);
      if (disposed || store != identity || !foreground) return;
      final addresses = [
        for (final i in links)
          for (final a in i.addresses) a.address,
      ]..sort();
      final before = _links;
      _links = addresses.join(',');
      if (before != null && before != _links && addresses.isNotEmpty) {
        networkReady();
      }
    } on SocketException {
      /* 网络枚举失败依旧使用常规重试 */
    }
  }

  void networkReady() {
    if (guest || disposed || !foreground || !automatic || syncing) return;
    _push?.cancel();
    _push = Timer(const Duration(milliseconds: 600), sync);
  }

  Api? _api;
  final bool automatic;
  FlowController(this.db, {this.automatic = true}) {
    store = Store(db);
    insights = Insights(view, store.now());
  }
  Projection get view => store.view;
  Calendar get cal => view.cal;
  Json get prefs => view.prefs;
  bool get guest => account == null;
  String get username => account?['username'] ?? '本地访客';
  String get status => guest
      ? '离线可用'
      : syncing
      ? '正在同步'
      : failure != null
      ? '等待重连'
      : store.pending > 0
      ? '待传 ${store.pending} 条'
      : store.success == null
      ? '尚未同步'
      : '已同步';
  String get address => account?['address'] ?? _meta('address') ?? '';
  String get certificate =>
      account?['certificate'] ?? _meta('certificate') ?? '';
  String? _meta(String key) => db.select(
    "SELECT value FROM meta WHERE scope='device' AND name=?",
    [key],
  ).firstOrNull?['value'];
  void _set(String key, String value) => db.execute(
    "INSERT OR REPLACE INTO meta VALUES ('device',?,?)",
    [key, value],
  );

  Future<void> restoreAccount() async {
    final locked = _meta('session');
    if (locked != null && locked.isNotEmpty) {
      try {
        _activate(jsonDecode(await Device.unseal(base64Decode(locked))));
      } catch (_) {
        failure = '无法读取本机凭据，请重新登录。各账号数据仍保留在本机';
      }
    }
    if (automatic) unawaited(sync());
  }

  void connection(String address, String pem) {
    _set('address', address);
    _set('certificate', pem);
  }

  Future<void> login(
    Api api,
    String name,
    String password,
    bool register,
  ) async {
    final response = await api.login(name, password, register: register);
    final bytes = await Device.seal(jsonEncode(response));
    _set('session', base64Encode(bytes));
    connection(api.address, api.certificate);
    _activate(response);
    if (automatic) unawaited(sync());
  }

  void _activate(Json? data) {
    _retry?.cancel();
    _push?.cancel();
    _api?.close();
    _api = data == null ? null : Api(data['address'], data['certificate']);
    account = data;
    store = Store(db, data == null ? 'guest' : 'user-${data['userId']}');
    chosen.clear();
    syncing = false;
    _interfaces?.cancel();
    _links = null;
    if (automatic && !guest && Platform.isWindows) {
      unawaited(_checkNetwork());
      _interfaces = Timer.periodic(
        const Duration(seconds: 6),
        (_) => _checkNetwork(),
      );
    }
    failure = null;
    _failed = 0;
    refresh();
  }

  Future<void> logout() async {
    final previous = account;
    if (previous == null) return;
    _set('session', '');
    _activate(null);
    final api = Api(previous['address'], previous['certificate']);
    try {
      await api.logout(previous['token']);
    } catch (_) {
      if (guest) failure = '已清除本机凭据，未能在线注销服务端令牌';
    } finally {
      api.close();
      if (!disposed) notifyListeners();
    }
  }

  void refresh() {
    if (disposed) return;
    chosen.removeWhere((k) => !view.words.containsKey(k));
    insights = insights.refreshed(view, store.now());
    notifyListeners();
  }

  void change(void Function(Store s) action) {
    action(store);
    refresh();
    if (automatic && !guest && !syncing && failure == null) {
      _push?.cancel();
      _push = Timer(const Duration(seconds: 2), sync);
    }
  }

  void lifecycle(bool active) {
    foreground = active;
    if (active) {
      refresh();
      if (automatic) unawaited(sync());
    } else {
      _retry?.cancel();
      _push?.cancel();
    }
  }

  Future<void> sync() async {
    if (guest || syncing || !foreground || disposed) return;
    _retry?.cancel();
    _push?.cancel();
    final current = store;
    syncing = true;
    notifyListeners();
    try {
      await Replicator(
        current,
        _api!,
        account!,
      ).run(cancelled: () => disposed || current != store);
      if (current == store) {
        failure = null;
        _failed = 0;
      }
    } catch (e) {
      if (current == store) {
        failure = friendlyError(e);
        _failed++;
      }
    } finally {
      if (current == store && !disposed) {
        syncing = false;
        refresh();
        if (automatic && foreground) {
          _retry = Timer(
            Duration(seconds: _failed > 0 ? retryDelay(_failed) : 25),
            sync,
          );
        }
      }
    }
  }

  @override
  void dispose() {
    disposed = true;
    _retry?.cancel();
    _push?.cancel();
    _interfaces?.cancel();
    _api?.close();
    super.dispose();
  }
}
