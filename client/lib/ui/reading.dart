part of 'pages.dart';

class ReadingPage extends ConsumerStatefulWidget {
  const ReadingPage({super.key});
  @override
  ConsumerState<ReadingPage> createState() => _ReadingState();
}

class _ReadingState extends ConsumerState<ReadingPage> {
  String theme = themes.first, level = levels[2], scope = groups.first;
  final prompt = TextEditingController(),
      prior = TextEditingController(),
      title = TextEditingController(),
      body = TextEditingController(),
      translation = TextEditingController();
  final Set<String> selected = {};
  String? editing;
  bool starOnly = false;
  @override
  void dispose() {
    for (final t in [prompt, prior, title, body, translation]) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) {
    final c = ref.watch(appProvider), a = c.insights, v = c.view;
    final ids = a.group(scope, {...c.chosen, ...selected}.toList());
    final entries = v.articles.entries.toList().reversed.where(
      (e) => !starOnly || e.value['star'] == true,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('语境阅读')),
      body: Content(width: 860, [
        Text('用目标词写一篇文章', style: heading(ctx)),
        gap8,
        Text('提示词只在本机生成。复制后由你决定是否粘贴到 ChatGPT，也可以直接保存自己的文章。', style: dim(ctx)),
        gap,
        Panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              selectField(
                '选词范围',
                scope,
                options(groups),
                (v) => setState(() => scope = v),
              ),
              gap,
              if (scope == '自选') ...[
                Text('词库已勾选 ${c.chosen.length} 个，可在下方补选。', style: dim(ctx)),
                FilledButton.tonal(
                  onPressed: () async {
                    var q = '';
                    await showDialog<void>(
                      context: ctx,
                      builder: (ctx) => StatefulBuilder(
                        builder: (ctx, set) => AlertDialog(
                          title: const Text('补选目标词'),
                          content: SizedBox(
                            width: 450,
                            height: 400,
                            child: Column(
                              children: [
                                TextField(
                                  decoration: const InputDecoration(
                                    hintText: '搜索单词',
                                  ),
                                  onChanged: (v) =>
                                      set(() => q = normalized(v)),
                                ),
                                Expanded(
                                  child: ListView(
                                    children: [
                                      for (final w
                                          in v.words.values
                                              .where(
                                                (w) =>
                                                    normalized(w.text)
                                                        .contains(q),
                                              )
                                              .take(100))
                                        CheckboxListTile(
                                          title: Text(w.text),
                                          value:
                                              selected.contains(w.id) ||
                                              c.chosen.contains(w.id),
                                          onChanged: c.chosen.contains(w.id)
                                              ? null
                                              : (b) => set(() {
                                                  if (b!) {
                                                    selected.add(w.id);
                                                  } else {
                                                    selected.remove(w.id);
                                                  }
                                                }),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('完成'),
                            ),
                          ],
                        ),
                      ),
                    );
                    if (mounted) setState(() {});
                  },
                  child: const Text('补选单词'),
                ),
                gap8,
              ],
              Text(
                '${ids.length} 个目标词    ${ids.take(15).map((k) => v.words[k]!.text).join('  ')}',
                style: dim(ctx),
              ),
              gap,
              FitGrid(
                children: [
                  selectField(
                    '主题',
                    theme,
                    options(themes),
                    (v) => setState(() => theme = v),
                  ),
                  selectField(
                    '难度',
                    level,
                    options(levels),
                    (v) => setState(() => level = v),
                  ),
                ],
              ),
              gap,
              TextField(
                controller: prior,
                minLines: 1,
                maxLines: 5,
                decoration: const InputDecoration(labelText: '前情或情境要求（可选）'),
              ),
              gap,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: ids.isEmpty
                        ? null
                        : () {
                            prompt.text = makePrompt(
                              theme,
                              level,
                              ids.map((id) => v.words[id]!).toList(),
                              prior.text,
                            );
                          },
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('生成提示词'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (prompt.text.isEmpty) {
                        message(ctx, '先选择目标词并生成提示词');
                        return;
                      }
                      await Clipboard.setData(ClipboardData(text: prompt.text));
                      if (ctx.mounted) message(ctx, '已复制到剪贴板');
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('复制'),
                  ),
                ],
              ),
              gap,
              TextField(
                controller: prompt,
                minLines: 3,
                maxLines: 10,
                decoration: const InputDecoration(labelText: '可编辑提示词'),
              ),
            ],
          ),
        ),
        Section(
          editing == null ? '粘贴并保存' : '编辑文章',
          action: TextButton(
            onPressed: () async {
              final clip = await Clipboard.getData(Clipboard.kTextPlain);
              if (clip?.text == null) return;
              final parts = splitArticle(clip!.text!);
              body.text = parts['body'];
              translation.text = parts['translation'];
            },
            child: const Text('从剪贴板粘贴并分段'),
          ),
        ),
        Panel(
          Column(
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: '标题'),
              ),
              gap,
              TextField(
                controller: body,
                minLines: 4,
                maxLines: 16,
                decoration: const InputDecoration(labelText: '英文正文'),
              ),
              gap,
              TextField(
                controller: translation,
                minLines: 2,
                maxLines: 12,
                decoration: const InputDecoration(labelText: '翻译、搭配与理解题（可选）'),
              ),
              gap,
              FilledButton(
                onPressed: () => guard(ctx, () async {
                  if (body.text.trim().isEmpty) {
                    throw const FormatException('请先粘贴英文正文');
                  }
                  final id = editing ?? newId();
                  final old = v.articles[id];
                  final article = {
                    'body': body.text.trim(),
                    'title': title.text.trim() == ''
                        ? '$theme · ${a.date}'
                        : title.text.trim(),
                    'translation': translation.text,
                    'targets':
                        old?['targets'] ??
                        ids.map((id) => v.words[id]!.text).toList(),
                    'star': old?['star'] ?? false,
                    'created': old?['created'] ?? c.store.now(),
                  };
                  c.change((s) => s.put('article', id, article));
                  setState(() {
                    editing = null;
                    body.clear();
                    title.clear();
                    translation.clear();
                  });
                  await Navigator.push(
                    ctx,
                    MaterialPageRoute(builder: (_) => Reader(id)),
                  );
                }),
                child: const Text('保存并阅读'),
              ),
            ],
          ),
        ),
        Section(
          '文章历史',
          action: FilterChip(
            label: const Text('只看收藏'),
            selected: starOnly,
            onSelected: (x) => setState(() => starOnly = x),
          ),
        ),
        if (entries.isEmpty)
          const Blank('暂无文章。粘贴自己的英文内容即可开始。', icon: Icons.auto_stories_outlined),
        for (final e in entries) ...[
          Panel(
            padding: 6,
            ListTile(
              title: Text(e.value['title']),
              subtitle: Text(c.cal.stamp(e.value['created'])),
              leading: IconButton(
                tooltip: '收藏',
                icon: Icon(
                  e.value['star'] == true ? Icons.star : Icons.star_outline,
                ),
                onPressed: () => c.change(
                  (s) => s.put('article', e.key, {
                    ...e.value,
                    'star': e.value['star'] != true,
                  }),
                ),
              ),
              onTap: () => Navigator.push(
                ctx,
                MaterialPageRoute(builder: (_) => Reader(e.key)),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (action) async {
                  if (action == 'delete' &&
                      await ask(ctx, '删除文章？', '文章删除将同步到其他设备。')) {
                    c.change((s) => s.remove('article', e.key));
                  }
                  if (action == 'edit') {
                    setState(() {
                      editing = e.key;
                      body.text = e.value['body'];
                      title.text = e.value['title'];
                      translation.text = e.value['translation'];
                    });
                    if (ctx.mounted) message(ctx, '已放入上方编辑区，保留原目标词');
                  }
                  if (action == 'continue') {
                    final text = str(e.value['body']);
                    prior.text = text.substring(max(0, text.length - 800));
                    setState(() => theme = themes.first);
                    if (ctx.mounted) message(ctx, '已把文章结尾填入前情，可在上方生成下一章');
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'continue', child: Text('续写下一章')),
                  PopupMenuItem(value: 'edit', child: Text('编辑')),
                  PopupMenuItem(value: 'delete', child: Text('删除')),
                ],
              ),
            ),
          ),
          gap8,
        ],
      ]),
    );
  }
}

class Reader extends ConsumerStatefulWidget {
  final String id;
  const Reader(this.id, {super.key});
  @override
  ConsumerState<Reader> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<Reader> with WidgetsBindingObserver {
  late final FlowController c;
  final clock = ActiveClock(0), watch = Stopwatch()..start();
  late final Timer timer;
  final key = newId();
  bool show = false;
  int saved = 0, minutes = 0;
  int get ms => watch.elapsedMilliseconds;
  @override
  void initState() {
    super.initState();
    c = ref.read(appProvider);
    minutes = c.prefs['readMin'];
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (clock.paused) return;
      clock.tick(ms);
      if (clock.elapsed - saved >= 15000) flush();
      if (minutes > 0 && clock.elapsed >= minutes * 60000) {
        clock.pause(ms);
        flush();
      }
      setState(() {});
    });
  }

  void flush({bool later = false}) {
    final duration = clock.elapsed - saved;
    if (duration <= 0) return;
    final owner = c.store;
    final op = owner.op('time', key, {
      'ms': duration,
      'mode': 'read',
      'article': widget.id,
    });
    saved = clock.elapsed;
    void write() {
      if (!c.disposed && c.store == owner) c.change((s) => s.add([op]));
    }

    if (later) {
      scheduleMicrotask(write);
    } else {
      write();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      clock.pause(ms);
      flush();
    }
  }

  @override
  void dispose() {
    timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    clock.pause(ms);
    flush(later: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) {
    final v = ref.watch(appProvider).view;
    final entry = v.articles[widget.id];
    if (entry == null) {
      return Scaffold(appBar: AppBar(), body: const Blank('文章已删除'));
    }
    final expired = minutes > 0 && clock.elapsed >= minutes * 60000;
    return Scaffold(
      appBar: AppBar(
        title: Text(entry['title']),
        actions: [
          Text(durationText(clock.elapsed)),
          IconButton(
            tooltip: '暂停或继续',
            onPressed: () => setState(() {
              if (clock.paused) {
                if (expired) minutes += 5;
                clock.resume(ms);
              } else {
                clock.pause(ms);
                flush();
              }
            }),
            icon: Icon(clock.paused ? Icons.play_arrow : Icons.pause),
          ),
          IconButton(
            tooltip: '收藏',
            onPressed: () => c.change(
              (s) => s.put('article', widget.id, {
                ...entry,
                'star': entry['star'] != true,
              }),
            ),
            icon: Icon(entry['star'] == true ? Icons.star : Icons.star_outline),
          ),
        ],
      ),
      body: Listener(
        onPointerDown: (_) => clock.tick(ms, interact: true),
        onPointerSignal: (_) => clock.tick(ms, interact: true),
        child: Content(width: 800, [
          if (clock.paused)
            Panel(
              ListTile(
                title: Text(expired ? '阅读预算已用完' : '已暂停计时'),
                trailing: TextButton(
                  onPressed: () => setState(() {
                    if (expired) minutes += 5;
                    clock.resume(ms);
                  }),
                  child: Text(expired ? '延长 5 分钟' : '继续'),
                ),
              ),
            ),
          gap,
          Panel(_Passage(entry['body'], strings(entry['targets']), c)),
          gap,
          OutlinedButton(
            onPressed: () => setState(() => show = !show),
            child: Text(show ? '隐藏翻译' : '查看翻译与练习'),
          ),
          if (show) ...[
            gap,
            Panel(
              SelectableText(
                str(entry['translation']).isEmpty
                    ? '暂无翻译'
                    : entry['translation'],
                style: const TextStyle(height: 1.8, fontSize: 16),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Passage extends StatefulWidget {
  final String text;
  final List<String> targets;
  final FlowController c;
  const _Passage(this.text, this.targets, this.c);
  @override
  State<_Passage> createState() => _PassageState();
}

class _PassageState extends State<_Passage> {
  final taps = <String, TapGestureRecognizer>{};
  @override
  void dispose() {
    for (final t in taps.values) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> lookup(String word) async {
    final c = widget.c;
    final id = forms(word).map(c.view.idFor).whereType<String>().firstOrNull;
    final w = c.view.words[id];
    final add = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(w?.text ?? word),
        content: SingleChildScrollView(
          child: w == null ? const Text('本地词库暂无此词') : WordInfo(c, w),
        ),
        actions: [
          IconButton(
            tooltip: '发音',
            onPressed: () => speak(ctx, c, word),
            icon: const Icon(Icons.volume_up),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('返回'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('加入生词本'),
          ),
        ],
      ),
    );
    if (add != true) return;
    if (w != null) {
      c.change((s) => s.annotate(w.id, {'vocab': true}));
    } else if (mounted) {
      final meaning = await input(context, '$word 的释义（可留空）');
      if (meaning != null) {
        c.change(
          (s) => s.saveWord(
            {'word': word, 'meaning': meaning, 'source': '阅读摘词'},
            {'vocab': true},
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext ctx) {
    final spans = <InlineSpan>[];
    final targets = widget.targets.map(plainWord).toSet();
    final covered = <String>{};
    var index = 0;
    final multi = targets
        .where((t) => t.contains(' '))
        .map(RegExp.escape)
        .toList();
    final expr = RegExp(
      [
        if (multi.isNotEmpty) '\\b(?:${multi.join('|')})\\b',
        r"[a-zA-Z]+(?:['’-][a-zA-Z]+)*",
      ].join('|'),
      caseSensitive: false,
    );
    for (final m in expr.allMatches(widget.text)) {
      final token = m.group(0)!;
      final key = forms(token).where(targets.contains).firstOrNull;
      if (key != null) covered.add(key);
      spans.add(TextSpan(text: widget.text.substring(index, m.start)));
      spans.add(
        TextSpan(
          text: token,
          recognizer: taps.putIfAbsent(
            token,
            () => TapGestureRecognizer()..onTap = () => lookup(token),
          ),
          style: key == null
              ? null
              : TextStyle(
                  color: colors(ctx).onPrimaryContainer,
                  backgroundColor: colors(ctx).primaryContainer,
                  fontWeight: FontWeight.w700,
                ),
        ),
      );
      index = m.end;
    }
    spans.add(TextSpan(text: widget.text.substring(index)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '点词查义 · 目标词匹配 ${covered.length} / ${targets.length}',
          style: dim(ctx),
        ),
        gap,
        Text.rich(
          TextSpan(children: spans),
          style: const TextStyle(
            fontFamily: 'Georgia',
            fontSize: 20,
            height: 1.9,
          ),
        ),
        if (targets.isNotEmpty) ...[
          gap,
          const Divider(),
          gap,
          Text('匹配到    ${covered.join('、')}', style: dim(ctx)),
          Text(
            '未匹配    ${targets.difference(covered).join('、')}（按拼写和常见词形估算）',
            style: dim(ctx),
          ),
        ],
      ],
    );
  }
}
