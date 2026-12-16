import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'controller.dart';

import 'core/sync.dart';
import 'platform.dart';
import 'ui/pages.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Startup());
}

class Startup extends StatefulWidget {
  const Startup({super.key});
  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  FlowController? controller;
  String? error;
  @override
  void initState() {
    super.initState();
    open();
  }

  Future<void> open() async {
    try {
      tz.initializeTimeZones();
      final dir = await Device.home();
      final db = sqlite3.open('${dir.path}/wordflow-v1.sqlite');
      final c = FlowController(db);
      await c.restoreAccount();
      if (mounted) setState(() => controller = c);
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (controller != null) {
      return ProviderScope(
        overrides: [appProvider.overrideWith((ref) => controller!)],
        child: const WordFlow(),
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              brandIcon(54),
              const SizedBox(height: 16),
              const Text(
                '词逢',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 18),
              if (error == null)
                const CircularProgressIndicator()
              else ...[
                Text('词库暂时无法打开\n$error'),
                FilledButton(
                  onPressed: () {
                    setState(() => error = null);
                    open();
                  },
                  child: const Text('重试'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class WordFlow extends ConsumerStatefulWidget {
  const WordFlow({super.key});
  @override
  ConsumerState<WordFlow> createState() => _WordFlowState();
}

class _WordFlowState extends ConsumerState<WordFlow>
    with WidgetsBindingObserver {
  final navigator = GlobalKey<NavigatorState>();
  late final GoRouter router = GoRouter(
    navigatorKey: navigator,
    initialLocation: '/home',
    routes: [
      for (final (i, path) in routes.indexed)
        GoRoute(
          path: path,
          builder: (_, state) => ShellPage(index: i),
        ),
      GoRoute(
        path: '/round/:id',
        builder: (_, state) => ReviewPage(id: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/filter',
        builder: (_, state) =>
            FilterPage(initial: state.extra as Map<String, dynamic>?),
      ),
      GoRoute(path: '/reading', builder: (_, state) => const ReadingPage()),
      GoRoute(
        path: '/word',
        builder: (_, state) => WordPage(id: state.extra as String?),
      ),
      GoRoute(path: '/test', builder: (_, state) => const QuizPage()),
      GoRoute(path: '/account', builder: (_, state) => const AccountPage()),
    ],
  );
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 20), (_) {
      final c = ref.read(appProvider);
      if (!c.foreground) return;
      final now = c.store.now();
      if (c.cal.day(now) != c.insights.date ||
          c.view.states.values.any(
            (p) => p.dueAt(now) && !p.dueAt(c.insights.now),
          )) {
        c.refresh();
      }
    });
    Device.channel.setMethodCallHandler((call) async {
      if (call.method == 'networkReady') {
        ref.read(appProvider).networkReady();
        return;
      }
      final ctx = navigator.currentState?.overlay?.context;
      if (call.method == 'drop' && ctx != null) {
        try {
          final file = await Device.readPath(call.arguments);
          if (ctx.mounted) {
            await previewImport(ctx, ref.read(appProvider), file);
          }
        } catch (e) {
          if (ctx.mounted) message(ctx, friendlyError(e));
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(appProvider).lifecycle(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    timer.cancel();
    Device.channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(appProvider.select((c) => c.prefs['theme']));
    return MaterialApp.router(
      title: '词逢',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: wordTheme(Brightness.light),
      darkTheme: wordTheme(Brightness.dark),
      themeMode: switch (theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
    );
  }
}
