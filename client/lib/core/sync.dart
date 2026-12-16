import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'model.dart';
import 'store.dart';

String friendlyError(Object error) {
  if (error is FormatException) return error.message;
  if (error is DioException) {
    final data = error.response?.data;
    final code = error.response?.statusCode;
    if (code == 401) return '账号或密码错误，或登录已过期。请重新登录';
    if (code == 409) return '用户名已使用或操作编号冲突';
    if (code == 429) return '尝试过于频繁，请稍后再试';
    if (data is Map && data['message'] != null) return str(data['message']);
    if (code != null) return '同步服务返回 HTTP $code';
    if (error.error is HandshakeException ||
        error.type == DioExceptionType.badCertificate) {
      return '证书验证失败，请核对服务器地址、证书和设备时间';
    }
    return '服务器暂时不可达，请检查 Wi-Fi、地址和服务状态。学习记录已保存在本机';
  }
  return error.toString();
}

/// 只接受单张公开证书。指纹和服务启动脚本一致，按 DER 字节计算，换行不影响结果。
String publicFingerprint(String certificate) {
  final value = certificate.trim();
  if (value.isEmpty) return '';
  if (value.length > 32768 || value.contains('PRIVATE KEY')) {
    throw const FormatException('请选择公开 PEM 证书，不要提供私钥');
  }
  final match = RegExp(
    r'^-----BEGIN CERTIFICATE-----\s*([a-zA-Z0-9/+=\s]+)-----END CERTIFICATE-----$',
  ).firstMatch(value);
  if (match == null) throw const FormatException('需要一份完整的 PEM 公开证书');
  try {
    final der = base64Decode(match[1]!.replaceAll(RegExp(r'\s+'), ''));
    if (der.length < 128) throw const FormatException();
    return sha256.convert(der).toString().toUpperCase();
  } on FormatException {
    throw const FormatException('公开证书内容无效，请重新选择');
  }
}

class Api {
  final String address, certificate;
  late final Dio dio;
  Api(this.address, [this.certificate = '']) {
    final url = Uri.tryParse(address);
    if (url == null ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasFragment ||
        url.hasQuery ||
        (url.scheme != 'https' &&
            !(url.scheme == 'http' &&
                ['127.0.0.1', 'localhost', '::1'].contains(url.host)))) {
      throw const FormatException('请使用 HTTPS 地址。仅本机回环地址允许 HTTP');
    }
    dio = Dio(
      BaseOptions(
        baseUrl: address.replaceFirst(RegExp(r'/+$'), ''),
        followRedirects: false,
        connectTimeout: const Duration(seconds: 6),
        sendTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 25),
        contentType: 'application/json',
      ),
    );
    if (certificate.trim().isNotEmpty) {
      publicFingerprint(certificate);
      final context = SecurityContext(withTrustedRoots: false);
      try {
        context.setTrustedCertificatesBytes(utf8.encode(certificate.trim()));
      } on TlsException {
        throw const FormatException('无法加载证书，请选择服务器生成的公开 PEM 文件');
      }
      // 严格校验主机名和证书链，仅信任用户为该地址选定的根证书。
      dio.httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient(context: context),
      );
    }
  }
  Future<Json> ping() async {
    final r = (await dio.get('/api/health')).data;
    if (r is! Json || r['protocol'] != 1) {
      throw const FormatException('当前地址不是兼容的 WordFlow 同步服务');
    }
    return r;
  }

  Future<Json> login(
    String name,
    String password, {
    bool register = false,
  }) async {
    final r = (await dio.post(
      '/api/auth/${register ? 'register' : 'login'}',
      data: {'username': name.trim(), 'password': password},
    )).data;
    if (r is! Json ||
        r['userId'] is! String ||
        !uuidPattern.hasMatch(r['userId']) ||
        r['username'] != name.trim().toLowerCase() ||
        r['token'] is! String ||
        (r['token'] as String).isEmpty ||
        r['expires'] is! int) {
      throw const FormatException('登录响应格式不正确，未保存登录状态');
    }
    return {...r, 'address': address, 'certificate': certificate};
  }

  Options auth(String token) =>
      Options(headers: {'Authorization': 'Bearer $token'});
  Future<void> logout(String token) async {
    await dio.post('/api/auth/logout', options: auth(token));
  }

  Future<Json> exchange(String token, Json body) async =>
      (await dio.post('/api/sync', data: body, options: auth(token))).data
          as Json;
  void close() => dio.close(force: true);
}

class Replicator {
  final Store store;
  final Api api;
  final Json account;
  Replicator(this.store, this.api, this.account);
  Future<void> run({bool Function()? cancelled}) async {
    final owner = account['userId'];
    while (cancelled?.call() != true) {
      final batch = <Op>[];
      int size = 0;
      for (final op in store.outbound()) {
        size += utf8.encode(jsonEncode(op.json)).length;
        if (size > 1000000 && batch.isNotEmpty) break;
        batch.add(op);
      }
      final t = utcNow();
      final result = await api.exchange(account['token'], {
        'cursor': store.cursor,
        'owner': owner,
        'device': store.device,
        // 固定发送设备原始时钟。跨多个批次的积压操作才能按各自校准标记处理。
        'clientTime': t,
        'operations': [
          for (final op in batch) {...op.json, 'owner': owner},
        ],
      });
      if (cancelled?.call() == true) return;
      List<Op> read(String name) => (result[name] as List).map((row) {
        if (row['owner'] != owner) throw const FormatException('返回数据不属于当前账号');
        return Op.from(row);
      }).toList();
      final rows = read('changes'), acks = read('ack');
      final cursor = result['cursor'] as int;
      if (cursor != store.cursor + rows.length ||
          rows.length > 100 ||
          rows.map((o) => o.id).toSet().length != rows.length ||
          result['more'] is! bool ||
          result['serverTime'] is! int ||
          result['serverTime'] < 946684800000 ||
          result['serverTime'] > 7258118400000 ||
          result['more'] == true && cursor == store.cursor ||
          batch.length != acks.length ||
          !acks.map((o) => o.id).toSet().containsAll(batch.map((o) => o.id))) {
        throw const FormatException('服务器确认不完整，保留本地操作待重试');
      }
      final drift = (result['serverTime'] as int) - (t + utcNow()) ~/ 2;
      final complete = result['more'] != true && store.pending <= batch.length;
      store.receive(
        rows,
        acks,
        cursor,
        drift.abs() > 30000 ? drift : 0,
        complete: complete,
      );
      if (complete && store.pending == 0) return;
    }
  }
}

int retryDelay(int failures) =>
    min(300, 5 * (1 << min(6, max(0, failures - 1))));
