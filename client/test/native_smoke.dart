import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:wordflow/platform.dart';
import 'package:wordflow/core/store.dart';
import 'package:timezone/data/latest.dart' as tz;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final log = File(
    '${Platform.isAndroid ? Directory.systemTemp.path : '.'}/native-check.log',
  );
  try {
    tz.initializeTimeZones();
    final directory = await Device.home();
    if (!directory.existsSync()) throw StateError('home');
    if (await Device.unseal(await Device.seal('wordflow-test-中文')) !=
        'wordflow-test-中文') {
      throw StateError('credentials');
    }
    final db = sqlite3.openInMemory();
    final store = Store(db);
    store.saveWord({'word': 'local'}, {});
    if (store.view.words.length != 1) throw StateError('SQLite');
    db.close();
    log.writeAsStringSync('PASS directory, credentials, SQLite, UTF-8');
    debugPrint('WordFlow native PASS ${Platform.operatingSystem}');
    exit(0);
  } catch (e, stack) {
    debugPrint("WordFlow native ERROR $e");
    log.writeAsStringSync('$e\n$stack');
    exit(1);
  }
}
