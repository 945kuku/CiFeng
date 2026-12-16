part of 'pages.dart';

Future<void> pickImport(BuildContext ctx, FlowController c) =>
    guard(ctx, () async {
      final file = await Device.open();
      if (file != null && ctx.mounted) await previewImport(ctx, c, file);
    });

Future<void> previewImport(
  BuildContext ctx,
  FlowController c,
  InputFile file,
) async {
  if (file.name.toLowerCase().endsWith('.wfb')) {
    await restoreBackup(ctx, c, file);
    return;
  }
  final sheet = SheetInput.read(file.name, file.bytes);
  var policy = 'fill', book = '';
  bool skip = false;
  var plan = ImportPlan(c.store, sheet);
  final result = await showDialog<bool>(
    context: ctx,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void recheck() => set(
          () => plan = ImportPlan(
            c.store,
            sheet,
            policy: policy,
            book: book,
            skipFirst: skip,
          ),
        );
        return AlertDialog(
          title: const Text('导入预览'),
          insetPadding: const EdgeInsets.all(14),
          content: SizedBox(
            width: 590,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(file.name, style: dim(ctx)),
                  gap8,
                  Text(
                    '新增 ${plan.created}   更新 ${plan.updated}   重复 ${plan.duplicates}',
                    style: heading(ctx).copyWith(fontSize: 17),
                  ),
                  gap8,
                  Text(
                    '缺释义 ${plan.missing}   冲突 ${plan.conflicts.length}   错误 ${plan.errors.length}',
                  ),
                  if (plan.errors.isNotEmpty || plan.conflicts.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('查看冲突和错误行'),
                      children: [
                        SelectableText(
                          [...plan.errors, ...plan.conflicts].join('\n'),
                        ),
                      ],
                    ),
                  gap,
                  selectField('重复词处理', policy, policies, (x) {
                    policy = x;
                    recheck();
                  }),
                  gap,
                  TextFormField(
                    decoration: const InputDecoration(
                      labelText: '指定词书（可选）',
                      hintText: '留空使用文件内词书，或新建一个名称',
                    ),
                    onChanged: (v) => book = v,
                    onEditingComplete: () => recheck(),
                  ),
                  if (sheet.offset == 1)
                    CheckboxListTile(
                      title: const Text('首行是列名，跳过该行'),
                      value: skip,
                      onChanged: (v) {
                        skip = v!;
                        recheck();
                      },
                    ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('字段映射'),
                    subtitle: Text('从第 ${sheet.offset + (skip ? 1 : 0)} 行读取'),
                    children: [
                      for (final (index, name) in sheet.headers.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: selectField(
                            '${index + 1}. ${name.isEmpty ? '空列' : name}',
                            sheet.mapping[index] ?? '',
                            {'': '不导入', ...fields},
                            (val) {
                              sheet.mapping[index] = val;
                              recheck();
                            },
                          ),
                        ),
                    ],
                  ),
                  gap8,
                  Text(
                    plan.preview.join('\n'),
                    maxLines: 10,
                    overflow: TextOverflow.ellipsis,
                  ),
                  gap8,
                  Text('缺失字段保持空白。冲突另存于词条，错误行跳过。只导入有使用权限的内容。', style: dim(ctx)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: plan.created + plan.updated + plan.duplicates == 0
                  ? null
                  : () {
                      recheck();
                      Navigator.pop(ctx, true);
                    },
              child: const Text('确认导入'),
            ),
          ],
        );
      },
    ),
  );
  if (result == true && ctx.mounted) {
    c.change((s) => s.add(plan.operations));
    message(
      ctx,
      '已导入 ${plan.created} 个新词，更新 ${plan.updated} 个，跳过 ${plan.errors.length} 个错误行',
    );
  }
}

Future<void> exportDialog(
  BuildContext ctx,
  FlowController c, {
  bool template = false,
}) async {
  final code = await showDialog<String>(
    context: ctx,
    builder: (ctx) => SimpleDialog(
      title: Text(
        template
            ? '保存导入模板'
            : c.chosen.isEmpty
            ? '导出全部词条'
            : '导出选中 ${c.chosen.length} 词',
      ),
      children: [
        for (final ext in ['xlsx', 'csv', 'txt', 'json'])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, ext),
            child: Text(ext.toUpperCase()),
          ),
      ],
    ),
  );
  if (code == null || !ctx.mounted) return;
  await guard(ctx, () async {
    final rows = exportWords(
      c.store,
      code,
      chosen: c.chosen.isEmpty ? null : c.chosen,
      template: template,
    );
    final ok = await Device.save(
      '词逢-${template ? '模板' : '词库'}.$code',
      rows,
    );
    if (ok && ctx.mounted) message(ctx, '已保存。学习事件和文章请使用完整备份。');
  });
}

class LibraryPage extends StatefulWidget {
  final FlowController c;
  const LibraryPage(this.c, {super.key});
  @override
  State<LibraryPage> createState() => _LibraryState();
}

class _LibraryState extends State<LibraryPage> {
  FlowController get c => widget.c;
  String query = '', collection = '', book = '';
  String? focus;
  int page = 0;
  static const size = 45;
  bool matches(Word w) {
    final q = normalized(query);
    if (q.isEmpty) return true;
    if ([
      w.text,
      w.meaning,
      w.note,
      w.tags.join(','),
      w.field('english'),
      w.field('more'),
    ].any((s) => normalized(s).contains(q))) {
      return true;
    }
    if (q.length < 3) return false;
    int next = 0;
    for (final letter in q.split('')) {
      next = w.text.toLowerCase().indexOf(letter, next);
      if (next < 0) return false;
      next++;
    }
    return true;
  }

  List<Word> get filtered {
    final v = c.view;
    final hard = v.hard.toSet();
    return v.words.values.where((w) {
        if (book.isNotEmpty && !w.books.containsKey(book)) return false;
        return matches(w) &&
            switch (collection) {
              'star' => w.star,
              'vocab' => w.vocab,
              'hard' => hard.contains(w.id),
              'wrong' => v.states[w.id]!.forgotten > 0,
              'conflict' => str(w.personal['conflict']).isNotEmpty,
              'missing' => w.meaning.isEmpty,
              'selected' => c.chosen.contains(w.id),
              _ => true,
            };
      }).toList()
      ..sort((a, b) => normalized(a.text).compareTo(normalized(b.text)));
  }

  Future<void> addBook() async {
    final name = await input(context, '新建词书');
    if (name == null || name.isEmpty) return;
    final id = keyOf(name);
    c.change((s) => s.put('book', id, {'name': name}));
    setState(() {
      book = id;
      page = 0;
    });
  }

  Future<void> batch(String action) async {
    final keys = c.chosen.toList();
    if (keys.isEmpty) return;
    final List<Op> changes = [];
    final s = c.store;
    if (action == 'delete') {
      if (!await ask(
        context,
        '删除 ${keys.length} 个词？',
        '所有词书中都会隐藏这些词，历史仍保留在备份中。',
        yes: '删除',
      )) {
        return;
      }
      for (final k in keys) {
        changes.add(s.op('word', k, {'_deleted': true}));
      }
    } else if (action == 'book') {
      final name = await input(context, '加入词书', tip: '输入已有词书或新名称');
      if (name == null || name.isEmpty) return;
      final b = keyOf(name);
      if (!s.view.books.containsKey(b)) {
        changes.add(s.op('book', b, {'name': name}));
      }
      for (final k in keys) {
        if (!s.view.words[k]!.books.containsKey(b)) {
          changes.add(s.member(k, b, ''));
        }
      }
    } else if (action == 'remove' && book.isNotEmpty) {
      for (final k in keys) {
        changes.add(s.op('member', keyOf('$book/$k'), {'_deleted': true}));
      }
    } else if (action == 'tag') {
      final tag = await input(context, '添加标签', tip: '用逗号分隔多个标签');
      if (tag == null || tag.isEmpty) return;
      for (final k in keys) {
        final w = s.view.words[k]!;
        changes.add(
          s.op('personal', k, {
            'tags': {...w.tags, ...parts(tag)}.toList(),
          }),
        );
      }
    } else if (['pause', 'resume', 'master'].contains(action)) {
      for (final k in keys) {
        changes.add(s.op('manual', k, {'action': action}));
      }
    } else {
      for (final k in keys) {
        changes.add(s.op('personal', k, {action: true}));
      }
    }
    if (changes.isNotEmpty) {
      c.change((db) => db.add(changes));
      if (mounted) message(context, '已处理 ${keys.length} 个词');
    }
  }

  @override
  Widget build(BuildContext ctx) {
    final list = filtered, v = c.view;
    final end = max(0, (list.length - 1) ~/ size);
    page = min(page, end);
    final w = v.words[focus] ?? list.firstOrNull;
    final t = colors(ctx);
    final count = c.chosen.length;
    final books = {
      '': '全部词书',
      for (final b in v.books.entries) b.key: str(b.value['name']),
    };
    const groups = {
      '': '全部词条',
      'star': '收藏',
      'vocab': '生词本',
      'wrong': '易错本',
      'hard': '难词',
      'conflict': '待核实',
      'missing': '缺释义',
      'selected': '手选',
    };
    return LayoutBuilder(
      builder: (ctx, b) {
        final wide = b.maxWidth > 870;
        final tools = Column(
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => ctx.push('/word'),
                  icon: const Icon(Icons.add),
                  label: const Text('添加单词'),
                ),
                OutlinedButton.icon(
                  onPressed: () => pickImport(ctx, c),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('导入'),
                ),
                PopupMenuButton<String>(
                  tooltip: '词库工具',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (action) async {
                    if (action == 'export') {
                      exportDialog(ctx, c);
                    }
                    if (action == 'template') {
                      exportDialog(ctx, c, template: true);
                    }
                    if (action == 'book') {
                      addBook();
                    }
                    if (action == 'del' &&
                        await ask(ctx, '删除这本词书？', '只移除词书分类，词条和学习历史保留。')) {
                      final old = book;
                      c.change(
                        (s) => s.add([
                          s.op('book', old, {'_deleted': true}),
                          for (final w in v.words.values)
                            if (w.books.containsKey(old))
                              s.op('member', keyOf('$old/${w.id}'), {
                                '_deleted': true,
                              }),
                        ]),
                      );
                      setState(() => book = '');
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'export', child: Text('导出词条')),
                    const PopupMenuItem(value: 'template', child: Text('导入模板')),
                    const PopupMenuItem(value: 'book', child: Text('新建词书')),
                    if (book != '')
                      const PopupMenuItem(value: 'del', child: Text('删除当前词书')),
                  ],
                ),
                if (wide) Text('可拖入词表', style: dim(ctx)),
              ],
            ),
            gap,
            TextField(
              onChanged: (v) => setState(() {
                query = v;
                page = 0;
                focus = null;
              }),
              decoration: const InputDecoration(
                hintText: '搜索单词、释义、笔记或标签',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            gap,
            FitGrid(
              children: [
                selectField(
                  '词书',
                  book,
                  books,
                  (v) => setState(() {
                    book = v;
                    page = 0;
                    focus = null;
                  }),
                ),
                selectField(
                  '分类',
                  collection,
                  groups,
                  (v) => setState(() {
                    collection = v;
                    page = 0;
                    focus = null;
                  }),
                ),
              ],
            ),
            Row(
              children: [
                Checkbox(
                  value:
                      list.isNotEmpty &&
                      list.every((w) => c.chosen.contains(w.id)),
                  onChanged: list.isEmpty
                      ? null
                      : (checked) => setState(() {
                          final ids = list.map((w) => w.id);
                          if (checked == true) {
                            c.chosen.addAll(ids);
                          } else {
                            c.chosen.removeAll(ids);
                          }
                        }),
                ),
                Text('${list.length} 个词', style: dim(ctx)),
                const Spacer(),
                if (count > 0) ...[
                  TextButton(
                    onPressed: () =>
                        ctx.push('/filter', extra: {'ids': c.chosen.toList()}),
                    child: Text('练习 $count'),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '批量操作',
                    onSelected: (a) {
                      if (a == 'clear') {
                        setState(c.chosen.clear);
                      } else {
                        batch(a);
                      }
                    },
                    itemBuilder: (_) => [
                      for (final e in {
                        'clear': '取消全部选择',
                        'book': '加入词书',
                        if (book != '') 'remove': '从本书移除',
                        'tag': '添加标签',
                        'star': '收藏',
                        'vocab': '加入生词本',
                        'hard': '标记难词',
                        'pause': '暂停',
                        'resume': '恢复',
                        'master': '标记掌握',
                        'delete': '删除',
                      }.entries)
                        PopupMenuItem(value: e.key, child: Text(e.value)),
                    ],
                  ),
                ] else
                  TextButton(
                    onPressed: () => ctx.push('/filter', extra: {'book': book}),
                    child: const Text('组合筛选'),
                  ),
              ],
            ),
          ],
        );
        final column = ListView(
          padding: const EdgeInsets.only(bottom: 30),
          children: [
            tools,
            if (list.isEmpty)
              Blank(
                v.words.isEmpty ? '还没有单词，导入或手动添加即可开始。' : '没有匹配的词',
                action: TextButton(
                  onPressed: addBook,
                  child: const Text('新建词书'),
                ),
              ),
            if (list.isNotEmpty)
              Panel(
                padding: 6,
                Column(
                  children: [
                    for (final row in list.skip(page * size).take(size))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        selected: wide && row.id == w?.id,
                        selectedTileColor: t.primaryContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        leading: Checkbox(
                          value: c.chosen.contains(row.id),
                          onChanged: (selected) => setState(() {
                            if (selected == true) {
                              c.chosen.add(row.id);
                            } else {
                              c.chosen.remove(row.id);
                            }
                          }),
                        ),
                        title: Text(
                          row.text,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 18,
                          ),
                        ),
                        subtitle: Text(
                          row.meaning == '' ? '暂无释义' : row.meaning,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          tooltip: '收藏',
                          icon: Icon(
                            row.star ? Icons.star : Icons.star_border,
                            color: row.star ? const Color(0xffbc7518) : null,
                          ),
                          onPressed: () => c.change(
                            (s) => s.annotate(row.id, {'star': !row.star}),
                          ),
                        ),
                        onTap: () {
                          if (wide) {
                            setState(() => focus = row.id);
                          } else {
                            showModalBottomSheet(
                              context: ctx,
                              isScrollControlled: true,
                              useSafeArea: true,
                              showDragHandle: true,
                              builder: (_) => Consumer(
                                builder: (ctx, ref, _) {
                                  final item = ref
                                      .watch(appProvider)
                                      .view
                                      .words[row.id];
                                  return item == null
                                      ? const SizedBox()
                                      : SingleChildScrollView(
                                          padding: const EdgeInsets.all(18),
                                          child: WordDetail(c, item),
                                        );
                                },
                              ),
                            );
                          }
                        },
                      ),
                  ],
                ),
              ),
            if (end > 0)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: page > 0 ? () => setState(() => page--) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('${page + 1} / ${end + 1}'),
                  IconButton(
                    onPressed: page < end ? () => setState(() => page++) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
          ],
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(wide ? 28 : 16, 18, wide ? 28 : 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: column),
              if (wide && w != null) ...[
                const SizedBox(width: 22),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 30),
                    child: Panel(WordDetail(c, w)),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class WordDetail extends StatelessWidget {
  final FlowController c;
  final Word w;
  const WordDetail(this.c, this.w, {super.key});
  @override
  Widget build(BuildContext ctx) {
    final p = c.view.states[w.id]!;
    final title = p.mastered
        ? '已掌握'
        : p.paused
        ? '已暂停'
        : ratingLabels[p.rating];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(w.text, style: heading(ctx).copyWith(fontSize: 28)),
            ),
            IconButton(
              tooltip: '发音',
              onPressed: () => speak(ctx, c, w.text),
              icon: const Icon(Icons.volume_up_outlined),
            ),
            IconButton(
              tooltip: '编辑',
              onPressed: () => ctx.push('/word', extra: w.id),
              icon: const Icon(Icons.edit_outlined),
            ),
          ],
        ),
        WordInfo(c, w),
        gap,
        if (w.books.isNotEmpty)
          Text(
            w.books.entries
                .map((e) => '${c.view.books[e.key]?['name']} ${e.value}')
                .join(' · '),
            style: dim(ctx),
          ),
        if (w.tags.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [for (final tag in w.tags) Chip(label: Text(tag))],
          ),
        gap,
        const Divider(),
        gap,
        Text(
          '$title   评价 ${p.count} 次   遗忘 ${p.forgotten} 次   连对 ${p.streak} 次',
        ),
        gap8,
        Text(
          '首次学习    ${p.first == null ? '未知' : c.cal.day(p.first!)}\n最近复习    ${c.cal.stamp(p.last)}\n下次到期    ${c.cal.stamp(p.due)}',
          style: dim(ctx),
        ),
        if (p.memory != null)
          Text(
            'FSRS 难度 ${p.difficulty?.toStringAsFixed(2)}   稳定性 ${p.stability?.toStringAsFixed(2)} 天',
            style: dim(ctx),
          ),
        for (final k in ['level', 'proof', 'result', 'conflict'])
          if (str(w.personal[k]) != '')
            Text(
              '原表${personalFields[k]}    ${w.personal[k]}',
              style: dim(ctx)
                  .copyWith(color: k == 'conflict' ? colors(ctx).error : null),
            ),
        gap,
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final action in {
              'vocab': '生词本',
              'hard': '难词',
              'star': '收藏',
            }.entries)
              FilterChip(
                label: Text(action.value),
                selected: w.personal[action.key] == true,
                onSelected: (value) =>
                    c.change((s) => s.annotate(w.id, {action.key: value})),
              ),
          ],
        ),
        Wrap(
          children: [
            for (final e in {
              if (!p.active) 'resume': '恢复' else 'pause': '暂停',
              if (!p.mastered) 'master': '标记掌握',
              'due': '手动改期',
            }.entries)
              TextButton(
                onPressed: () async {
                  int? due;
                  if (e.key == 'due') {
                    final picked = await showDatePicker(
                      context: ctx,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2150),
                      initialDate: c.cal.local(c.store.now()),
                    );
                    if (picked == null) return;
                    due = c.cal.start(ymd(picked));
                  }
                  c.change(
                    (s) =>
                        s.put('manual', w.id, {'action': e.key, 'due': ?due}),
                  );
                },
                child: Text(e.value),
              ),
            TextButton(
              onPressed: () async {
                if (!await ask(
                  ctx,
                  '删除 ${w.text}？',
                  '所有词书中会隐藏此词，保留历史。',
                  yes: '删除',
                )) {
                  return;
                }
                if (ctx.mounted &&
                    ModalRoute.of(ctx) is ModalBottomSheetRoute) {
                  Navigator.pop(ctx);
                }
                c.change((s) => s.remove('word', w.id));
              },
              child: Text('删除', style: TextStyle(color: colors(ctx).error)),
            ),
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('学习历史'),
          children: [
            for (final g in (c.view.history[w.id] ?? <Op>[]).reversed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  g.kind == 'grade'
                      ? '${g.practice ? '练习' : '正式'}   ${ratingLabels[g.rating]}'
                      : '手动调整 · ${g.data['action']}',
                ),
                subtitle: Text(c.cal.stamp(g.effective)),
              ),
          ],
        ),
      ],
    );
  }
}

class WordPage extends ConsumerStatefulWidget {
  final String? id;
  const WordPage({super.key, this.id});
  @override
  ConsumerState<WordPage> createState() => _WordPageState();
}

class _WordPageState extends ConsumerState<WordPage> {
  final dict = <String, dynamic>{}, personal = <String, dynamic>{};
  final memberships = <String, String>{};
  String newBook = '', chapter = '';
  late final FlowController c;
  @override
  void initState() {
    super.initState();
    c = ref.read(appProvider);
    final w = c.view.words[widget.id];
    if (w != null) {
      dict.addAll(w.dictionary);
      personal.addAll(w.personal);
      memberships.addAll(w.books);
    }
  }

  Future<void> save() async {
    final name = str(dict['word']).trim();
    dict['word'] = name;
    if (name.isEmpty || name.length > 180) {
      message(context, '请填写单词，最多 180 个字符');
      return;
    }
    final existing = c.view.words.values
        .where(
          (w) => normalized(w.text) == normalized(name) && w.id != widget.id,
        )
        .firstOrNull;
    var key = widget.id;
    if (existing != null) {
      final answer = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('发现同名单词'),
          content: Text('已有释义「${existing.meaning}」。是否属于同一义项？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('返回'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'split'),
              child: const Text('另建义项'),
            ),
            if (widget.id == null)
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'merge'),
                child: const Text('合并并保留历史'),
              ),
          ],
        ),
      );
      if (answer == null) return;
      if (answer == 'merge') {
        key = existing.id;
        final oldMeaning = existing.meaning, newMeaning = str(dict['meaning']);
        if (oldMeaning != '' && newMeaning != '' && oldMeaning != newMeaning) {
          dict['more'] = [
            str(existing.field('more')),
            oldMeaning,
            str(dict['more']),
          ].where((s) => s != '').toSet().join('\n');
        }
        for (final e in existing.dictionary.entries) {
          if (str(dict[e.key]).isEmpty) dict[e.key] = e.value;
        }
        for (final e in existing.personal.entries) {
          if (!personal.containsKey(e.key)) personal[e.key] = e.value;
        }
        for (final e in existing.books.entries) {
          memberships.putIfAbsent(e.key, () => e.value);
        }
      } else {
        if (str(dict['sense']).isEmpty) dict['sense'] = newId();
        key ??= keyOf('$name/${dict['sense']}');
      }
    }
    if (!mounted) return;
    if (newBook.trim().isNotEmpty) {
      final id = keyOf(newBook);
      if (!c.view.books.containsKey(id)) {
        c.change((s) => s.put('book', id, {'name': newBook.trim()}));
      }
      memberships[id] = chapter.trim();
    }
    c.change((s) => s.saveWord(dict, personal, id: key, books: memberships));
    context.pop();
  }

  Widget field(String key, {bool multi = false}) {
    final values = dictionaryFields.containsKey(key) ? dict : personal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: ValueKey(key),
        initialValue: key == 'tags'
            ? strings(values[key]).join('，')
            : str(values[key]),
        minLines: 1,
        maxLines: multi ? 5 : 1,
        onChanged: (v) => values[key] = key == 'tags' ? parts(v) : v.trim(),
        decoration: InputDecoration(
          labelText: fields[key],
          hintText: key == 'tags' ? '逗号分隔' : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext ctx) => Scaffold(
    appBar: AppBar(
      title: Text(widget.id == null ? '添加单词' : '编辑词条'),
      actions: [
        TextButton(onPressed: () => guard(ctx, save), child: const Text('保存')),
      ],
    ),
    body: Content(width: 760, [
      Panel(
        Column(
          children: [
            field('word'),
            field('meaning', multi: true),
            FitGrid(children: [field('pos'), field('phrase')]),
            FitGrid(children: [field('uk'), field('us')]),
            field('example', multi: true),
            field('translation', multi: true),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('完整词典字段'),
              children: [
                for (final k in [
                  'english',
                  'more',
                  'root',
                  'syn',
                  'ant',
                  'source',
                  'sense',
                ])
                  field(k, multi: true),
              ],
            ),
          ],
        ),
      ),
      const Section('词书和章节'),
      Panel(
        Column(
          children: [
            for (final entry in c.view.books.entries) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value['name']),
                value: memberships.containsKey(entry.key),
                onChanged: (v) => setState(() {
                  if (v == true) {
                    memberships[entry.key] = '';
                  } else {
                    memberships.remove(entry.key);
                  }
                }),
              ),
              if (memberships.containsKey(entry.key))
                TextFormField(
                  key: ValueKey(entry.key),
                  initialValue: memberships[entry.key],
                  onChanged: (v) => memberships[entry.key] = v.trim(),
                  decoration: const InputDecoration(labelText: '章节'),
                ),
            ],
            gap8,
            TextFormField(
              decoration: const InputDecoration(labelText: '新词书名称（可选）'),
              onChanged: (v) => newBook = v,
            ),
            gap8,
            TextFormField(
              decoration: const InputDecoration(labelText: '新词书章节（可选）'),
              onChanged: (v) => chapter = v,
            ),
          ],
        ),
      ),
      const Section('个人记录'),
      Panel(
        Column(
          children: [
            field('note', multi: true),
            field('tags'),
            if (str(personal['conflict']).isNotEmpty)
              field('conflict', multi: true),
            Wrap(
              spacing: 8,
              children: [
                for (final k in ['star', 'hard', 'vocab'])
                  FilterChip(
                    label: Text(fields[k]!),
                    selected: personal[k] == true,
                    onSelected: (v) => setState(() => personal[k] = v),
                  ),
              ],
            ),
          ],
        ),
      ),
      gap,
      FilledButton(
        onPressed: () => guard(ctx, save),
        child: const Text('保存词条'),
      ),
    ]),
  );
}
