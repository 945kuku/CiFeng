import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:wordflow/controller.dart';
import 'package:wordflow/main.dart';
import 'package:wordflow/platform.dart';
import 'package:wordflow/core/tabular.dart';
import 'package:wordflow/ui/pages.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  Future<FlowController> mount(
    WidgetTester t,
    Size size, {
    bool dark = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    final c = FlowController(db, automatic: false);
    if (dark) {
      c.change((s) => s.preferences({'theme': 'dark'}));
    }
    await t.pumpWidget(
      ProviderScope(
        overrides: [appProvider.overrideWith((_) => c)],
        child: const WordFlow(),
      ),
    );
    await t.pumpAndSettle();
    return c;
  }

  testWidgets('小屏全程离线，文件预览、新词遮义、四档、手动语境、查词和收藏', (t) async {
    final c = await mount(t, const Size(360, 720));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final bytes = Tabular.encode([
      ['单词', '中文意思', '搭配', '例句', '例句翻译'],
      ['learn', '学习', 'learn from', 'We learn every day.', '我们每天都学习。'],
    ], 'xlsx');
    String clipboard = '';
    messenger.setMockMethodCallHandler(Device.channel, (call) async {
      if (call.method == 'open') return {'name': 'sample.xlsx', 'bytes': bytes};
      if (call.method == 'say') return false;
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = call.arguments['text'];
      }
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(Device.channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    Future<void> tap(String text, {bool scroll = false}) async {
      final f = find.text(text).first;
      if (scroll) {
        if (f.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            f,
            180,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await t.ensureVisible(f);
        await t.pumpAndSettle();
      }
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await tap('导入词表');
    expect(find.text('导入预览'), findsOneWidget);
    expect(c.view.words, isEmpty);
    await tap('确认导入');
    expect(c.view.words.length, 1);
    expect(c.view.grades, isEmpty);
    await tap('学习新词');
    await tap('开始');
    expect(find.text('发音'), findsOneWidget);
    await t.tap(find.byTooltip('发音 / 重播'));
    await t.pumpAndSettle();
    expect(find.textContaining('未找到所选离线英语语音'), findsOneWidget);
    await tap('下一步 · 核心含义');
    expect(find.text('学习'), findsOneWidget);
    await tap('下一步 · 搭配');
    expect(find.text('learn from'), findsOneWidget);
    await tap('下一步 · 例句');
    expect(find.text('We learn every day.'), findsOneWidget);
    await tap('下一步 · 遮义回忆');
    expect(find.text('学习'), findsNothing);
    await tap('揭晓答案');
    expect(find.text('学习'), findsOneWidget);
    expect(find.text('4  非常熟练'), findsOneWidget);
    await tap('3  正确认识');
    expect(find.text('本轮完成'), findsOneWidget);
    expect(c.insights.today.fresh, hasLength(1));
    expect(c.view.grades.single.rating, 3);
    await tap('返回');
    await tap('语境阅读', scroll: true);
    await tap('生成提示词', scroll: true);
    await tap('复制', scroll: true);
    expect(clipboard, contains('learn'));
    expect(clipboard, contains('5 道理解题'));
    clipboard = '## English\nWe learned from a mountain.\n## 中文翻译\n我们向一座山学习。';
    await tap('从剪贴板粘贴并分段', scroll: true);
    await tap('保存并阅读', scroll: true);
    expect(c.view.articles, hasLength(1));
    expect(find.text('点词查义 · 目标词匹配 1 / 1'), findsOneWidget);
    expect(find.textContaining('我们向一座山学习'), findsNothing);
    await tap('查看翻译与练习', scroll: true);
    expect(find.textContaining('我们向一座山学习'), findsOneWidget);
    await tap('隐藏翻译', scroll: true);
    await t.tap(find.byTooltip('收藏'));
    await t.pumpAndSettle();
    expect(c.view.articles.values.single['star'], isTrue);
    await t.tapOnText(find.textRange.ofSubstring('learned'));
    await t.pumpAndSettle();
    expect(find.text('学习'), findsOneWidget);
    await tap('加入生词本');
    expect(c.view.words.values.single.vocab, isTrue);
    await t.tapOnText(find.textRange.ofSubstring('mountain'));
    await t.pumpAndSettle();
    await tap('加入生词本');
    await t.enterText(find.byType(TextField).last, '山');
    await tap('保存');
    expect(c.view.words.values.last.meaning, '山');
    expect(c.view.words.values.last.vocab, isTrue);
    await t.tap(find.byTooltip('暂停或继续'));
    await t.pumpAndSettle();
    expect(find.text('已暂停计时'), findsOneWidget);
    expect(c.view.times.any((op) => op.data['mode'] == 'read'), isTrue);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap('只看收藏', scroll: true);
    expect(c.view.grades, hasLength(1));
    expect(c.store.pending, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('桌面键盘先忆后评，撤销、暂停、跳过、退出续学', (t) async {
    final c = await mount(t, const Size(1240, 820));
    expect(find.text('词逢'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('导入词表'), findsOneWidget);
    expect(c.insights.today.elapsed, 0);
    for (final name in ['able', 'bridge', 'computer']) {
      final id = c.store.saveWord({'word': name, 'meaning': '$name中文'}, {});
      c.store.put('manual', id, {'action': 'due', 'due': c.store.now() - 2000});
    }
    c.refresh();
    await t.pumpAndSettle();
    await t.tap(find.text('开始复习'));
    await t.pumpAndSettle();
    expect(find.byType(ReviewPage), findsOneWidget);
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pump(const Duration(milliseconds: 200));
    }

    final first = c.view.openRounds.first.ids.first;
    final meaning = c.view.words[first]!.meaning;
    expect(find.text(meaning), findsNothing);
    await press(LogicalKeyboardKey.digit3);
    expect(c.view.grades, isEmpty);
    await press(LogicalKeyboardKey.space);
    expect(find.text(meaning), findsOneWidget);
    await press(LogicalKeyboardKey.digit2);
    expect(c.view.states[first]!.rating, 2);
    await press(LogicalKeyboardKey.keyZ);
    expect(c.view.states[first]!.rating, 0);
    await press(LogicalKeyboardKey.keyP);
    expect(find.text('学习已暂停'), findsOneWidget);
    await press(LogicalKeyboardKey.keyP);
    await press(LogicalKeyboardKey.keyS);
    expect(c.view.grades, isEmpty);
    await press(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await t.tap(find.text('继续学习'));
    await t.pumpAndSettle();
    expect(find.text(c.view.words[first]!.text), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  for (final width in [360.0, 430.0, 1050.0]) {
    testWidgets('适配 $width，五个主页面、筛选和阅读无需密钥', (t) async {
      final c = await mount(t, Size(width, 780), dark: width == 430);
      final id = c.store.saveWord({'word': 'learn', 'meaning': '学习'}, {});
      c.chosen.add(id);
      c.refresh();
      await t.pumpAndSettle();
      for (final i in [1, 2, 3, 4, 0]) {
        await t.tap(find.text(tabs[i]).first);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
      await t.scrollUntilVisible(
        find.text('自由刷词'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('自由刷词'));
      await t.pumpAndSettle();
      expect(find.text('匹配 1 个词'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('语境阅读'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('语境阅读'));
      await t.pumpAndSettle();
      expect(find.text('用目标词写一篇文章'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final size in [
    const Size(320, 568),
    const Size(720, 360),
    const Size(930, 460),
    const Size(390, 790),
  ]) {
    testWidgets('小屏横屏和大字号 $size', (t) async {
      if (size.width == 390) {
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final c = await mount(t, size);
      final id = c.store.saveWord({
        'word': 'responsibility',
        'meaning': '责任',
        'example': 'It is our responsibility to listen.',
      }, {});
      c.store.put('manual', id, {'action': 'due', 'due': c.store.now() - 100});
      c.refresh();
      await t.pumpAndSettle();
      final start = find.text('开始复习');
      await t.ensureVisible(start);
      await t.pumpAndSettle();
      await t.tap(start);
      await t.pumpAndSettle();
      expect(find.text('responsibility'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(find.text('1  完全忘记'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('2  记忆模糊'));
      await t.pumpAndSettle();
      expect(c.view.grades.single.rating, 2);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      for (final i in [1, 2, 3, 4]) {
        await t.tap(find.text(tabs[i]).first);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
