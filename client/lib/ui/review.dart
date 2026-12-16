part of 'pages.dart';

void begin(
  BuildContext ctx,
  FlowController c,
  List<String> ids,
  String title,
  String mode, {
  bool practice = false,
}) {
  if (ids.isEmpty) {
    message(ctx, '没有符合条件的词，可换个范围或导入词表');
    return;
  }
  if (ids.length > 3000) {
    message(ctx, '每轮最多 3000 词，请先调整数量');
    return;
  }
  late String id;
  c.change((s) => id = s.start(ids, title, mode, practice: practice));
  ctx.push('/round/$id');
}

Future<void> quickStart(BuildContext ctx, FlowController c, String mode) async {
  final v = c.view;
  final title = switch (mode) {
    'new' => '学习新词',
    'hard' => '难词再练',
    _ => '快速复习',
  };
  final ids = v.candidates(mode, c.store.now());
  if (ids.isEmpty) {
    message(
      ctx,
      v.words.isEmpty
          ? '请先导入词表或手动添加单词'
          : mode == 'review'
          ? '当前范围暂无到期词，可使用自由刷词'
          : mode == 'hard'
          ? '暂无难词，可在学习时标记'
          : '所选词书没有新词了',
    );
    return;
  }
  if (mode == 'review' && ids.length <= 3000) {
    begin(ctx, c, ids, title, mode);
    return;
  }
  final suggested = mode == 'new'
      ? min(ids.length, c.insights.recommendation)
      : min(ids.length, 3000);
  int count = suggested;
  final ok = await showDialog<bool>(
    context: ctx,
    builder: (context) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '可选 ${ids.length} 个 · ${mode == 'hard' ? '练习不改排期' : '正式学习会更新排期'}',
            ),
            if (mode == 'new') ...[
              gap8,
              Text('按时间预算、实际速度和到期量，建议再学 $suggested 个。可自行修改。', style: dim(ctx)),
            ],
            gap,
            TextFormField(
              initialValue: '$count',
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '本次数量'),
              onChanged: (v) => set(() => count = number(v)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: count < 1 || count > min(3000, ids.length)
                ? null
                : () => Navigator.pop(ctx, true),
            child: const Text('开始'),
          ),
        ],
      ),
    ),
  );
  if (ok == true && ctx.mounted) {
    begin(
      ctx,
      c,
      ids.take(count).toList(),
      title,
      mode == 'hard' ? 'review' : mode,
      practice: mode == 'hard',
    );
  }
}

class ReviewPage extends ConsumerStatefulWidget {
  final String id;
  const ReviewPage({super.key, required this.id});
  @override
  ConsumerState<ReviewPage> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<ReviewPage>
    with WidgetsBindingObserver {
  late final FlowController c;
  late final Store owner;
  late final Timer timer;
  final watch = Stopwatch()..start();
  final clock = ActiveClock(0);
  String? current, voiceNotice;
  Future<void> play(String text) async {
    final word = current;
    try {
      await Device.say(text, c.prefs);
      if (mounted && current == word && voiceNotice != null) {
        setState(() => voiceNotice = null);
      }
    } catch (e) {
      if (mounted && current == word) {
        setState(() => voiceNotice = friendlyError(e));
      }
    }
  }

  int shown = 0,
      revealed = 0,
      recall = 0,
      step = 0,
      base = 0,
      persisted = 0,
      started = 0;
  bool paused = false, expired = false, closing = false;
  final scroll = ScrollController();
  Round? get round => c.view.rounds[widget.id];
  bool get guided => round?.mode == 'new' && c.prefs['single'] != true;
  List<String> get steps => strings(c.prefs['steps']);
  String get phase => guided && step < steps.length ? steps[step] : 'recall';
  bool get visible => revealed > 0;
  int get used => started + clock.elapsed;
  int get limit => (round?.minutes ?? 0) * 60000;
  int get ms => watch.elapsedMilliseconds;
  @override
  void initState() {
    super.initState();
    c = ref.read(appProvider);
    owner = c.store;
    // 撤下从上一页带来的“已导入”等提示，避免遮住单手评分区域。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    });
    started = c.insights.sessionTimes[widget.id] ?? 0;
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(key);
    alignCard();
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || paused || closing || current == null) return;
      clock.tick(ms);
      if (limit > 0 && used >= limit) {
        expired = true;
        pause();
        return;
      }
      if (clock.elapsed - persisted >= 15000) flush();
      setState(() {});
    });
  }

  void alignCard() {
    final next = round?.closed == false ? round?.nextWord(c.view.words) : null;
    if (next == current) return;
    if (next == null) {
      clock.pause(ms);
    } else if (current == null && !paused) {
      clock.resume(ms);
    }
    current = next;
    voiceNotice = null;
    cardStart = used;
    step = 0;
    shown = owner.now();
    revealed = 0;
    recall = 0;
    base = clock.elapsed;
    if (scroll.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients) scroll.jumpTo(0);
      });
    }
    if (next != null && round?.mode == 'new') {
      if (c.prefs['single'] == true) {
        revealed = shown;
      }
      if (c.prefs['autoSound'] == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && current == next) {
            play(c.view.words[next]!.text);
          }
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && !paused && current != null) {
      pause();
    }
  }

  List<Op> timeEntries() {
    final delta = clock.elapsed - persisted;
    if (delta <= 0 || owner != c.store) return [];
    return [
      owner.op('time', widget.id, {
        'ms': delta,
        'mode': round?.mode ?? 'review',
      }),
    ];
  }

  void flush() {
    final times = timeEntries();
    if (times.isEmpty) return;
    c.change((s) => s.add(times));
    persisted = clock.elapsed;
  }

  void pause() {
    if (paused || current == null) return;
    clock.pause(ms);
    flush();
    unawaited(Device.silence());
    setState(() => paused = true);
  }

  void resume({int extra = 0}) {
    if (extra > 0) {
      c.change(
        (s) => s.put('session', widget.id, {
          ...round!.start.data,
          'minutes': round!.minutes + extra,
        }),
      );
    }
    clock.resume(ms);
    setState(() {
      paused = false;
      expired = false;
    });
  }

  void leave({bool finish = false}) {
    if (closing) return;
    closing = true;
    clock.tick(ms);
    flush();
    if (finish) c.change((s) => s.put('close', widget.id, {}));
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/home');
    }
  }

  @override
  void dispose() {
    timer.cancel();
    HardwareKeyboard.instance.removeHandler(key);
    WidgetsBinding.instance.removeObserver(this);
    if (!closing && current != null && owner == c.store) {
      clock.tick(ms);
      final tail = timeEntries();
      if (tail.isNotEmpty) {
        scheduleMicrotask(() {
          if (!c.disposed && owner == c.store) c.change((s) => s.add(tail));
        });
      }
    }
    scroll.dispose();
    unawaited(Device.silence());
    super.dispose();
  }

  void advance() {
    if (paused || visible || current == null) return;
    clock.tick(ms, interact: true);
    setState(() {
      if (phase != 'recall') {
        step++;
        if (phase == 'recall') {
          base = clock.elapsed;
          shown = owner.now();
        }
      } else {
        revealed = owner.now();
        recall = clock.elapsed - base;
      }
    });
  }

  void rate(int rating, {bool known = false}) {
    if (current == null || paused || (!visible && !known)) return;
    clock.tick(ms, interact: true);
    final times = timeEntries();
    final spent = used;
    c.change(
      (s) => s.grade(
        widget.id,
        current!,
        rating,
        shown: shown,
        revealed: known ? owner.now() : revealed,
        recall: known ? clock.elapsed - base : recall,
        known: known,
        spent: spent - cardStart,
        extra: times,
      ),
    );
    persisted = clock.elapsed;
    cardStart = spent;
    unawaited(Device.silence());
    setState(alignCard);
  }

  late int cardStart = started;
  void skip() {
    if (current == null || paused) return;
    clock.tick(ms, interact: true);
    flush();
    cardStart = used;
    c.change((s) => s.skip(widget.id, current!));
    setState(alignCard);
  }

  void undo() {
    if (paused || round?.closed != false) return;
    clock.tick(ms, interact: true);
    flush();
    cardStart = used;
    c.change((s) => s.undo(widget.id));
    setState(alignCard);
  }

  bool key(KeyEvent e) {
    if (e is! KeyDownEvent ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      leave();
      return true;
    }
    if (k == LogicalKeyboardKey.keyP && current != null) {
      if (paused && !expired) {
        resume();
      } else {
        pause();
      }
      return true;
    }
    if (paused) return false;
    if (k == LogicalKeyboardKey.keyZ) {
      undo();
      return true;
    }
    if (k == LogicalKeyboardKey.keyS) {
      skip();
      return true;
    }
    if (k == LogicalKeyboardKey.space) {
      advance();
      return true;
    }
    const numbers = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpad4,
    ];
    final i = numbers.indexOf(k);
    if (i != -1) {
      rate(i % 4 + 1);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext ctx) {
    ref.watch(appProvider);
    final r = round;
    if (r == null) return const Scaffold(body: Center(child: Text('找不到本轮记录')));
    alignCard();
    if (current == null) {
      final records = c.view.grades.where((e) => e.session == widget.id);
      return Scaffold(
        appBar: AppBar(
          title: Text(r.title),
          leading: BackButton(onPressed: leave),
        ),
        body: Content(width: 610, [
          Panel(
            Column(
              children: [
                const LabeledIcon(Icons.done_all_rounded),
                gap,
                Text(r.closed ? '本轮已结束' : '本轮完成', style: heading(ctx)),
                gap,
                Text(
                  '已评 ${records.length} 个 · 跳过 ${r.done.length - records.length} 个 · ${durationText(used)}',
                ),
                gap8,
                Text(
                  r.practice
                      ? '本轮只记录练习，排期保持不变'
                      : '遗忘 ${records.where((e) => e.rating == 1).length} 个，模糊 ${records.where((e) => e.rating == 2).length} 个',
                ),
                gap,
                FilledButton(onPressed: leave, child: const Text('返回')),
                if (!r.closed)
                  TextButton(onPressed: undo, child: const Text('撤销上一张 · Z')),
                if (!r.practice)
                  OutlinedButton(
                    onPressed: () => ctx.pushReplacement('/test'),
                    child: const Text('开始结束自测'),
                  ),
              ],
            ),
          ),
        ]),
      );
    }
    final w = c.view.words[current]!;
    final wide = MediaQuery.sizeOf(ctx).width >= 650;

    final hint = clock.elapsed - base >= 3000;
    final inRecall = phase == 'recall';
    return Listener(
      onPointerDown: (_) => clock.tick(ms, interact: true),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '退出并保留位置 Esc',
            onPressed: leave,
            icon: const Icon(Icons.close),
          ),
          title: Text(
            '${r.title} · ${r.done.length + 1}/${r.ids.length}',
            style: const TextStyle(fontSize: 16),
          ),
          actions: [
            Text('${durationText(used)} / ${r.minutes}′', style: dim(ctx)),
            IconButton(
              tooltip: '暂停 P',
              onPressed: paused ? null : pause,
              icon: const Icon(Icons.pause_rounded),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: LinearProgressIndicator(
              value: r.done.length / r.ids.length,
              minHeight: 3,
            ),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: paused
                  ? Content(width: 510, [
                      Panel(
                        Column(
                          children: [
                            gap,
                            const LabeledIcon(Icons.pause),
                            gap,
                            Text(
                              expired ? '本轮时间到了' : '学习已暂停',
                              style: heading(ctx),
                            ),
                            gap8,
                            const Text('未完成的词会保留原排期。'),
                            gap,
                            if (!expired)
                              FilledButton(
                                onPressed: resume,
                                child: const Text('继续学习'),
                              ),
                            gap8,
                            OutlinedButton(
                              onPressed: () => resume(extra: 5),
                              child: const Text('延长 5 分钟并继续'),
                            ),
                            TextButton(
                              onPressed: leave,
                              child: const Text('退出并保留位置'),
                            ),
                            TextButton(
                              onPressed: () => leave(finish: true),
                              child: const Text('提前结束本轮'),
                            ),
                          ],
                        ),
                      ),
                    ])
                  : Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              Text(
                                r.practice ? '练习 · 不改排期' : '正式 · 更新排期',
                                style: dim(ctx),
                              ),
                              const Spacer(),
                              if (r.mode == 'new' && !visible)
                                TextButton(
                                  onPressed: () => rate(4, known: true),
                                  child: const Text('已认识'),
                                ),
                              IconButton(
                                tooltip: '收藏',
                                onPressed: () => c.change(
                                  (s) => s.annotate(w.id, {'star': !w.star}),
                                ),
                                icon: Icon(
                                  w.star
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  color: w.star
                                      ? const Color(0xffc6821d)
                                      : null,
                                ),
                              ),
                              if (visible || !inRecall)
                                IconButton(
                                  tooltip: '笔记',
                                  onPressed: () async {
                                    pause();
                                    final result = await input(
                                      ctx,
                                      '个人笔记',
                                      initial: w.note,
                                      lines: 3,
                                    );
                                    if (result != null) {
                                      c.change(
                                        (s) =>
                                            s.annotate(w.id, {'note': result}),
                                      );
                                    }
                                    if (mounted) resume();
                                  },
                                  icon: const Icon(Icons.edit_note_rounded),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: advance,
                            onHorizontalDragEnd: c.prefs['gestures']
                                ? (details) {
                                    final speed = details.primaryVelocity ?? 0;
                                    if (speed < -450) skip();
                                    if (speed > 450) advance();
                                  }
                                : null,
                            child: ListView(
                              controller: scroll,
                              padding: EdgeInsets.fromLTRB(
                                18,
                                wide ? 42 : 14,
                                18,
                                30,
                              ),
                              children: [
                                if (guided)
                                  Center(
                                    child: Text(
                                      stepLabels[phase] ?? '',
                                      style: dim(ctx),
                                    ),
                                  ),
                                if (!visible && inRecall)
                                  SizedBox(
                                    height: MediaQuery.sizeOf(ctx).height * .09,
                                  ),
                                Center(
                                  child: Text(
                                    w.text,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: wide ? 56 : 39,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -1.2,
                                    ),
                                  ),
                                ),
                                Center(
                                  child: IconButton.filledTonal(
                                    tooltip: '发音 / 重播',
                                    onPressed: () => play(w.text),
                                    icon: const Icon(Icons.volume_up_rounded),
                                  ),
                                ),
                                if (voiceNotice != null) ...[
                                  gap8,
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      voiceNotice!,
                                      textAlign: TextAlign.center,
                                      style: dim(ctx),
                                    ),
                                  ),
                                ],
                                gap,
                                if (!visible && inRecall)
                                  Center(
                                    child: AnimatedOpacity(
                                      opacity: hint ? 1 : 0,
                                      duration: const Duration(
                                        milliseconds: 300,
                                      ),
                                      child: Text('想不起来也可以揭晓', style: dim(ctx)),
                                    ),
                                  ),
                                if (!inRecall || visible)
                                  Panel(
                                    WordInfo(
                                      c,
                                      w,
                                      phase: visible ? 'all' : phase,
                                      onSpeak: play,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                          child: Column(
                            children: [
                              if (visible) ...[
                                Text('看答案才想起选 1，费力但答对选 2', style: dim(ctx)),
                                gap8,
                                FitGrid(
                                  columns: wide ? 4 : 2,
                                  spacing: 9,
                                  children: [
                                    for (int i = 1; i <= 4; i++)
                                      FilledButton(
                                        onPressed: () => rate(i),
                                        style: FilledButton.styleFrom(
                                          backgroundColor: [
                                            ink,
                                            const Color(0xffa83c3e),
                                            const Color(0xff93500d),
                                            pine,
                                            const Color(0xff325693),
                                          ][i],
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 16,
                                            horizontal: 4,
                                          ),
                                        ),
                                        child: Text('$i  ${ratingLabels[i]}'),
                                      ),
                                  ],
                                ),
                              ] else
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    onPressed: advance,
                                    child: Text(
                                      inRecall
                                          ? (wide ? '揭晓答案    Space' : '揭晓答案')
                                          : '下一步 · ${stepLabels[steps.elementAtOrNull(step + 1) ?? 'recall']}',
                                    ),
                                  ),
                                ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  TextButton(
                                    onPressed: undo,
                                    child: Text(wide ? '撤销 Z' : '撤销'),
                                  ),
                                  TextButton(
                                    onPressed: () => c.change(
                                      (s) =>
                                          s.annotate(w.id, {'hard': !w.hard}),
                                    ),
                                    child: Text(w.hard ? '已列难词' : '稍后再练'),
                                  ),
                                  TextButton(
                                    onPressed: skip,
                                    child: Text(wide ? '跳过 S' : '跳过'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class WordInfo extends StatelessWidget {
  final FlowController c;
  final Word w;
  final String phase;
  final ValueChanged<String>? onSpeak;
  const WordInfo(this.c, this.w, {super.key, this.phase = 'all', this.onSpeak});
  @override
  Widget build(BuildContext ctx) {
    bool show(String which) => phase == 'all' || phase == which;
    final phonetic = [
      if (w.field('uk') != '') '英  ${w.field('uk')}',
      if (w.field('us') != '') '美  ${w.field('us')}',
    ].join('    ');
    final sample = w.field('example');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (show('sound') && (phonetic != '' || phase != 'all'))
          Text(
            phonetic == '' ? '点击上方按钮听发音' : phonetic,
            style: dim(ctx).copyWith(fontSize: 16),
          ),
        if (show('meaning')) ...[
          gap8,
          Text(
            '${w.field('pos')}  ${w.meaning.isEmpty ? '暂缺释义' : w.meaning}'
                .trim(),
            style: heading(ctx),
          ),
          if (w.field('english') != '') Text(w.field('english')),
        ],
        if (show('phrase') && (w.field('phrase') != '' || phase != 'all')) ...[
          gap,
          Text(
            w.field('phrase').isEmpty ? '暂无搭配' : w.field('phrase'),
            style: TextStyle(
              color: colors(ctx).primary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (show('sample') && (sample != '' || phase != 'all')) ...[
          gap,
          Row(
            children: [
              Expanded(
                child: Text(
                  sample.isEmpty ? '暂无例句' : sample,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              if (sample != '')
                IconButton(
                  tooltip: '朗读例句',
                  onPressed: () => onSpeak == null
                      ? speak(ctx, c, sample)
                      : onSpeak!(sample),
                  icon: const Icon(Icons.volume_up_outlined),
                ),
            ],
          ),
          Text(w.field('translation'), style: dim(ctx)),
        ],
        if (phase == 'all') ...[
          for (final k in ['more', 'root', 'syn', 'ant', 'source'])
            if (w.field(k) != '')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${dictionaryFields[k]}    ${w.field(k)}'),
              ),
          if (w.note.isNotEmpty) ...[
            gap,
            Text('笔记    ${w.note}', style: dim(ctx)),
          ],
          if (w.meaning.isEmpty)
            TextButton(
              onPressed: () => ctx.push('/word', extra: w.id),
              child: const Text('补充释义'),
            ),
        ],
      ],
    );
  }
}
