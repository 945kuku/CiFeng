// Windows Release 界面巡检入口。只使用临时内存数据库和示例词表，不访问正式库。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/controller.dart';
import 'package:wordflow/core/transfer.dart';
import 'package:wordflow/main.dart';
import 'package:wordflow/ui/pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final report = File('gallery.log');
  report.writeAsStringSync('');
  void log(String info) =>
      report.writeAsStringSync('$info\n', mode: FileMode.append, flush: true);
  FlutterError.onError = (details) => log('Flutter error ${details.exception}');
  try {
    tz.initializeTimeZones();
    final root = GlobalKey();
    final db = sqlite3.openInMemory();
    final controller = FlowController(db, automatic: false);
    runApp(
      RepaintBoundary(
        key: root,
        child: ProviderScope(
          overrides: [appProvider.overrideWith((_) => controller)],
          child: const WordFlow(),
        ),
      ),
    );
    Future<void> take(String name) async {
      await Future<void>.delayed(const Duration(milliseconds: 1050));
      await WidgetsBinding.instance.endOfFrame;
      final renderer =
          root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await renderer.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      log('$name ${image.width} x ${image.height}');
      image.dispose();
    }

    await take('desktop-empty');
    GoRouter? router;
    void discover(Element e) {
      if (e.widget is ShellPage) router = GoRouter.of(e);
      if (router == null) e.visitChildElements(discover);
    }

    root.currentContext!.visitChildElements(discover);
    final input = SheetInput.read(
      'wordflow.json',
      File('../samples/WordFlow-example.json').readAsBytesSync(),
    );
    controller.change((s) => s.add(ImportPlan(s, input).operations));
    await take('desktop-home');
    router!.go('/library');
    await take('desktop-library');
    final id = controller.store.start(
      controller.view.words.keys.toList(),
      '快速复习',
      'review',
    );
    controller.refresh();
    router!.push('/round/$id');
    await take('desktop-recall');
    HardwareKeyboard.instance.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.space,
        logicalKey: LogicalKeyboardKey.space,
        timeStamp: Duration(milliseconds: 1),
      ),
    );
    HardwareKeyboard.instance.handleKeyEvent(
      const KeyUpEvent(
        physicalKey: PhysicalKeyboardKey.space,
        logicalKey: LogicalKeyboardKey.space,
        timeStamp: Duration(milliseconds: 2),
      ),
    );
    await take('desktop-answer');
    router!.go('/stats');
    controller.change((s) => s.preferences({'theme': 'dark'}));
    await take('desktop-stats');
    log('PASS');
    exit(0);
  } catch (e, stack) {
    log('FAIL $e $stack');
    exit(1);
  }
}
