part of 'pages.dart';

Widget brandIcon(double size) => ClipRRect(
  borderRadius: BorderRadius.circular(size * .24),
  child: Image.asset(
    'assets/cifeng.png',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  ),
);

const routes = ['/home', '/study', '/library', '/stats', '/profile'];
const tabs = ['首页', '学习', '词库', '统计', '我的'];
const icons = [
  Icons.home_rounded,
  Icons.layers_rounded,
  Icons.menu_book_rounded,
  Icons.bar_chart_rounded,
  Icons.person_rounded,
];

class ShellPage extends ConsumerWidget {
  final int index;
  const ShellPage({super.key, required this.index});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(appProvider);
    final t = colors(context), size = MediaQuery.sizeOf(context);
    final wide = size.width >= 850;
    final at = c.cal.local(c.store.now());
    final date = '${at.month} 月 ${at.day} 日   星期${'一二三四五六日'[at.weekday - 1]}';
    final headingText = ['今日学习', '学习计划', '我的词库', '学习统计', '我的'][index];
    final sync = TextButton.icon(
      onPressed: () => context.push('/account'),
      icon: Icon(
        c.guest
            ? Icons.cloud_off_rounded
            : c.failure != null
            ? Icons.sync_problem
            : Icons.cloud_done_outlined,
        size: 18,
      ),
      label: Text(c.status),
    );
    return Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: size.width >= 1080 ? 214 : 174,
                decoration: BoxDecoration(
                  color: t.surface,
                  border: Border(right: BorderSide(color: t.outlineVariant)),
                ),
                padding: const EdgeInsets.fromLTRB(14, 30, 14, 20),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            brandIcon(39),
                            space,
                            Text(
                              '词逢',
                              style: heading(context).copyWith(fontSize: 19),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: size.height < 560 ? 12 : 44),
                      Expanded(
                        child: ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            for (int i = 0; i < tabs.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: ListTile(
                                  leading: Icon(icons[i]),
                                  title: Text(
                                    tabs[i],
                                    style: TextStyle(
                                      fontWeight: i == index
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  selected: index == i,
                                  selectedTileColor: t.primaryContainer,
                                  selectedColor: t.primary,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  onTap: () => context.go(routes[i]),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Divider(),
                      gap,
                      InkWell(
                        onTap: () => context.push('/account'),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: t.primaryContainer,
                              child: Icon(
                                Icons.person_outline,
                                color: t.primary,
                              ),
                            ),
                            space,
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.username,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    c.guest ? '数据保存在本机' : '同步与账号',
                                    style: dim(context),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1210),
                  child: Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          wide ? 28 : 18,
                          wide ? 28 : 16,
                          wide ? 28 : 8,
                          0,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    headingText,
                                    style: heading(context)
                                        .copyWith(fontSize: wide ? 28 : 24),
                                  ),
                                  if (index == 0)
                                    Text(date, style: dim(context)),
                                ],
                              ),
                            ),
                            sync,
                          ],
                        ),
                      ),
                      Expanded(
                        child: switch (index) {
                          0 => Home(c),
                          1 => StudyHub(c),
                          2 => LibraryPage(c),
                          3 => StatsPage(c),
                          _ => ProfilePage(c),
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => context.go(routes[i]),
              destinations: [
                for (int i = 0; i < tabs.length; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: tabs[i]),
              ],
            ),
    );
  }
}

class Home extends StatelessWidget {
  final FlowController c;
  const Home(this.c, {super.key});
  @override
  Widget build(BuildContext ctx) {
    final data = c.insights, today = data.today, v = c.view;
    final prefs = c.prefs;
    final now = c.store.now();
    final due = v.candidates('review', now).length;
    final fresh = v.candidates('new', now);
    final unplanned = v.candidates('unscheduled', now).length;
    final recommended = data.recommendation;
    final book = v.books[v.activeBook]?['name'];
    final open = v.openRounds.firstOrNull;
    final empty = v.words.isEmpty;
    final total = [
      'review',
      'new',
      'read',
      'test',
    ].fold<int>(0, (s, k) => s + number(prefs['${k}Min']));
    final target = number(prefs['goal']);
    final active = v.states.values.where((p) => p.studied).length;
    final heroTitle = empty
        ? '从你的词表开始'
        : open != null
        ? '继续${open.title}'
        : due > 0
        ? '有 $due 个词到期了'
        : fresh.isNotEmpty
        ? '学一组新词'
        : '今天想练哪些词？';
    final heroHint = empty
        ? '支持 Excel、CSV、TXT 和 JSON'
        : open != null
        ? '已完成 ${open.done.length} / ${open.ids.length}，从上次的位置接着学'
        : due > 0
        ? '先回忆，再揭晓。随时可以停下。'
        : fresh.isNotEmpty
        ? '还剩 ${fresh.length} 个新词可选'
        : '选择范围，按自己的节奏练习';
    void primary() {
      if (empty) {
        pickImport(ctx, c);
      } else if (open != null) {
        ctx.push('/round/${open.id}');
      } else if (due > 0) {
        quickStart(ctx, c, 'review');
      } else if (fresh.isNotEmpty) {
        quickStart(ctx, c, 'new');
      } else {
        ctx.push('/filter');
      }
    }

    final overview = [
      ('已学新词', '${today.fresh.length} / $target', Icons.eco_outlined),
      ('已复习', '${today.review.length}', Icons.replay_rounded),
      ('当前到期', '$due', Icons.schedule_rounded),
      ('今日遗忘', '${today.forgot.length}', Icons.refresh_rounded),
      ('累计已学', '$active', Icons.collections_bookmark_outlined),
      ('连续学习', '${data.streak} 天', Icons.local_fire_department_outlined),
    ];
    return LayoutBuilder(
      builder: (ctx, b) {
        final desktop = b.maxWidth > 825;
        final narrow = b.maxWidth < 560;
        final dashboard = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Section(book == null ? '快速开始' : '快速开始 · $book'),
            FitGrid(
              columns: b.maxWidth < 360 ? 1 : 2,
              children: [
                _Launch(
                  '到期复习',
                  '$due 个待复习',
                  Icons.history_rounded,
                  () => quickStart(ctx, c, 'review'),
                ),
                _Launch(
                  '学习新词',
                  '${fresh.length} 个可选',
                  Icons.add_box_outlined,
                  () => quickStart(ctx, c, 'new'),
                ),
                _Launch(
                  '自由刷词',
                  '组合筛选',
                  Icons.tune_rounded,
                  () => ctx.push('/filter'),
                ),
                _Launch(
                  '难词再练',
                  '${v.candidates('hard', now).length} 个难词',
                  Icons.bolt_rounded,
                  () => quickStart(ctx, c, 'hard'),
                ),
                _Launch(
                  '语境阅读',
                  '本地提示词',
                  Icons.auto_stories_outlined,
                  () => ctx.push('/reading'),
                ),
                _Launch(
                  '主动回忆',
                  '英译中自测',
                  Icons.psychology_outlined,
                  () => ctx.push('/test'),
                ),
              ],
            ),
          ],
        );
        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Section(
              '今日概览',
              action: InkWell(
                onTap: () => ctx.go('/stats'),
                child: Text(
                  '查看统计 ›',
                  style: TextStyle(color: colors(ctx).primary),
                ),
              ),
            ),
            Panel(
              FitGrid(
                columns: desktop ? 2 : 3,
                spacing: 16,
                children: [
                  for (final (label, value, icon) in overview)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (!narrow) ...[
                              Icon(icon, size: 16, color: colors(ctx).primary),
                              const SizedBox(width: 6),
                            ],
                            Flexible(child: Text(label, style: dim(ctx))),
                          ],
                        ),
                        gap8,
                        Text(
                          value,
                          style: heading(ctx)
                              .copyWith(fontSize: narrow ? 18 : 21),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (unplanned > 0) ...[
              gap,
              Panel(
                padding: 6,
                ListTile(
                  leading: const Icon(Icons.event_note_rounded),
                  title: Text('$unplanned 个已学词还没有复习日'),
                  subtitle: const Text('查看范围，切到正式复习后逐词安排'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => ctx.push(
                    '/filter',
                    extra: <String, dynamic>{
                      'state': '已学未排期',
                      'book': v.activeBook,
                    },
                  ),
                ),
              ),
            ],
            if (!empty &&
                recommended <
                    min(fresh.length, max(0, target - today.fresh.length))) ...[
              gap,
              Text(
                '按近期速度和到期量，建议今天再学 $recommended 个新词。可以自行调整。',
                style: dim(ctx),
              ),
            ],
          ],
        );
        return Content(width: 1210, [
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                colors: [Color(0xff123f3b), Color(0xff086b61)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: CustomPaint(
              painter: _Waves(),
              child: Padding(
                padding: EdgeInsets.all(narrow ? 20 : 30),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '有效学习  ${durationText(today.elapsed)}   /   $total 分钟',
                            style: const TextStyle(
                              color: mint,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          gap,
                          Text(
                            heroTitle,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: narrow ? 23 : 31,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          gap8,
                          Text(
                            heroHint,
                            style: const TextStyle(
                              color: Color(0xffd5eee6),
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),
                          if (narrow) ...[
                            gap,
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: min(
                                  1,
                                  today.elapsed / max(1, total * 60000),
                                ),
                                color: mint,
                                backgroundColor: Colors.white24,
                                minHeight: 5,
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: primary,
                                style: FilledButton.styleFrom(
                                  backgroundColor: mint,
                                  foregroundColor: ink,
                                ),
                                icon: Icon(
                                  empty
                                      ? Icons.file_upload_outlined
                                      : Icons.play_arrow_rounded,
                                ),
                                label: Text(
                                  empty
                                      ? '导入词表'
                                      : open != null
                                      ? '继续学习'
                                      : due > 0
                                      ? '开始复习'
                                      : fresh.isNotEmpty
                                      ? '学习新词'
                                      : '自由刷词',
                                ),
                              ),
                              if (empty)
                                TextButton(
                                  onPressed: () => ctx.push('/word'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                  ),
                                  child: const Text('手动添加'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!narrow)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        child: SizedBox.square(
                          dimension: 144,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: CircularProgressIndicator(
                                  value: min(
                                    1,
                                    today.elapsed / max(1, total * 60000),
                                  ),
                                  strokeWidth: 9,
                                  strokeCap: StrokeCap.round,
                                  color: mint,
                                  backgroundColor: Colors.white.withValues(
                                    alpha: .2,
                                  ),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${(100 * today.elapsed / max(1, total * 60000)).floor()}%',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 32,
                                    ),
                                  ),
                                  const Text(
                                    '时间进度',
                                    style: TextStyle(color: mint),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (c.failure != null) ...[
            gap,
            Text(c.failure!, style: TextStyle(color: colors(ctx).error)),
          ],
          if (desktop)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 6, child: dashboard),
                const SizedBox(width: 24),
                Expanded(flex: 4, child: summary),
              ],
            )
          else ...[
            summary,
            dashboard,
          ],
          if (!narrow)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(
                'Windows 快捷键    空格揭晓    1–4 评价    Z 撤销    S 跳过    P 暂停    Esc 退出',
                style: dim(ctx),
              ),
            ),
        ]);
      },
    );
  }
}

class _Waves extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: .065);
    for (int i = 0; i < 14; i++) {
      final y = size.height + i * 9;
      canvas.drawPath(
        Path()
          ..moveTo(size.width * .2, y)
          ..cubicTo(
            size.width * .6,
            y - 150,
            size.width * .65,
            y + 20,
            size.width + 10,
            y - 200,
          ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Waves old) => false;
}

class _Launch extends StatelessWidget {
  final String title, note;
  final IconData icon;
  final VoidCallback tap;
  const _Launch(this.title, this.note, this.icon, this.tap);
  @override
  Widget build(BuildContext ctx) => Material(
    color: colors(ctx).surface,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: colors(ctx).outlineVariant),
      borderRadius: BorderRadius.circular(17),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: tap,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: LayoutBuilder(
          builder: (ctx, b) {
            final text = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(note, style: dim(ctx)),
              ],
            );
            if (b.maxWidth < 142) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [LabeledIcon(icon), gap8, text],
              );
            }
            return Row(
              children: [
                LabeledIcon(icon),
                space,
                Expanded(child: text),
                if (b.maxWidth > 180)
                  Icon(Icons.chevron_right_rounded, color: colors(ctx).outline),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class StudyHub extends StatelessWidget {
  final FlowController c;
  const StudyHub(this.c, {super.key});
  @override
  Widget build(BuildContext ctx) {
    final rounds = c.view.openRounds;
    final phases = [
      ('review', '快速复习', Icons.replay, '只看英文，想起含义再揭晓'),
      ('new', '学习新词', Icons.eco_outlined, '发音、释义、搭配、例句和回忆'),
      ('read', '语境阅读', Icons.menu_book_rounded, '用自己的词表生成提示词，保存文章'),
      ('test', '主动回忆', Icons.psychology_outlined, '打乱词序，英译中自评'),
    ];
    return Content([
      if (rounds.isNotEmpty) ...[
        const Section('未完成的学习'),
        Panel(
          Column(
            children: [
              for (final r in rounds)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(r.title),
                  subtitle: Text(
                    '${r.done.length} / ${r.ids.length}    ${r.practice ? '练习' : '正式'}',
                  ),
                  onTap: () => ctx.push('/round/${r.id}'),
                  trailing: IconButton(
                    tooltip: '结束本轮',
                    icon: const Icon(Icons.close),
                    onPressed: () async {
                      if (await ask(ctx, '提前结束？', '未评的词保留原排期。')) {
                        c.change((s) => s.put('close', r.id, {}));
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
      Section(
        '每日计划',
        action: TextButton(
          onPressed: () => ctx.go('/profile'),
          child: const Text('调整目标'),
        ),
      ),
      Panel(
        Column(
          children: [
            for (final (key, title, icon, note) in phases)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: LabeledIcon(icon),
                title: Text(title),
                subtitle: Text(note),
                trailing: Text('${c.prefs['${key}Min']} 分钟'),
                onTap: () {
                  if (key == 'read') {
                    ctx.push('/reading');
                  } else if (key == 'test') {
                    ctx.push('/test');
                  } else {
                    quickStart(ctx, c, key);
                  }
                },
              ),
          ],
        ),
      ),
      gap,
      FilledButton.icon(
        onPressed: () => ctx.push('/filter'),
        icon: const Icon(Icons.tune),
        label: const Text('自由刷词 · 自选范围'),
      ),
      gap,
      OutlinedButton.icon(
        onPressed: () => quickStart(ctx, c, 'hard'),
        icon: const Icon(Icons.bolt),
        label: Text('难词再练  ${c.view.candidates('hard', c.store.now()).length}'),
      ),
    ]);
  }
}
