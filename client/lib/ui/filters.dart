part of 'pages.dart';

class FilterPage extends ConsumerStatefulWidget {
  final Json? initial;
  const FilterPage({super.key, this.initial});
  @override
  ConsumerState<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends ConsumerState<FilterPage> {
  late Json q = {...defaultFilter, ...?widget.initial};
  bool practice = true;
  String amount = '';
  int generation = 0;
  void put(String k, dynamic v) => setState(() => q[k] = v);
  Widget pick(String key, String label, Map<String, String> opts) =>
      selectField(label, str(q[key]), opts, (x) => put(key, x));
  Widget threshold(String key, String label) => TextFormField(
    key: ValueKey('$generation-$key'),
    keyboardType: TextInputType.number,
    initialValue: str(q[key]),
    decoration: InputDecoration(labelText: label),
    onChanged: (v) => put(key, max(0, number(v))),
  );
  Future<void> date(String key) async {
    final result = await showDatePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      initialDate: DateTime.tryParse(q[key]) ?? DateTime.now(),
    );
    if (result != null) put(key, ymd(result));
  }

  @override
  Widget build(BuildContext ctx) {
    final c = ref.watch(appProvider), v = c.view;
    final matches = selectWords(v, q, c.store.now());
    final count = amount.isEmpty ? matches.length : number(amount);
    final valid = count > 0 && count <= matches.length && count <= 3000;
    final names = {
      for (final b in v.books.entries) b.key: str(b.value['name']),
    };
    final hand = strings(q['ids']);
    final books = {'': '所有词书', ...names};
    final chapters = v.words.values
        .expand((w) => w.books.values)
        .where((s) => s != '')
        .toSet();
    final tags = v.words.values.expand((w) => w.tags).toSet();
    return Scaffold(
      appBar: AppBar(
        title: const Text('自由刷词'),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              q = {...defaultFilter};
              generation++;
              amount = '';
            }),
            child: const Text('重置'),
          ),
          TextButton(
            onPressed: () async {
              final name = await input(ctx, '保存筛选方案');
              if (name == null || name.isEmpty) return;
              c.change(
                (s) => s.put('filter', keyOf(name), {
                  'name': name,
                  'query': {...q},
                }),
              );
            },
            child: const Text('保存方案'),
          ),
        ],
      ),
      body: Content(width: 820, [
        if (v.filters.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (final f in v.filters.entries)
                InputChip(
                  label: Text(f.value['name']),
                  onPressed: () => setState(() {
                    q = {...defaultFilter, ...f.value['query'] as Json};
                    generation++;
                  }),
                  onDeleted: () => c.change((s) => s.remove('filter', f.key)),
                ),
            ],
          ),
        Panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('匹配 ${matches.length} 个词', style: heading(ctx)),
              gap8,
              Text(
                matches.take(8).map((id) => v.words[id]!.text).join('   '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: dim(ctx),
              ),
              if (hand.isNotEmpty || c.chosen.isNotEmpty)
                FilterChip(
                  label: Text(
                    '仅手选 ${hand.isEmpty ? c.chosen.length : hand.length} 词',
                  ),
                  selected: hand.isNotEmpty,
                  onSelected: (b) =>
                      put('ids', b ? c.chosen.toList() : <String>[]),
                ),
              gap,
              FitGrid(
                children: [
                  pick('basis', '日期含义', options(['首次学习', '最近复习'])),
                  pick('range', '日期范围', options(dateRanges)),
                  if (q['range'] == '自定义') ...[
                    OutlinedButton(
                      onPressed: () => date('start'),
                      child: Text(q['start'] == '' ? '开始日期' : q['start']),
                    ),
                    OutlinedButton(
                      onPressed: () => date('end'),
                      child: Text(q['end'] == '' ? '结束日期' : q['end']),
                    ),
                  ],
                  pick('book', '词书', books),
                  pick('chapter', '章节', {'': '所有章节', ...options(chapters)}),
                  pick('tag', '标签', {'': '全部标签', ...options(tags)}),
                  pick(
                    'state',
                    '状态',
                    options(['全部', '已学', '未学', '已学未排期', '已暂停', '已掌握']),
                  ),
                  selectField('最近熟练度', number(q['rating']), {
                    0: '不限',
                    for (int i = 1; i <= 4; i++) i: ratingLabels[i],
                  }, (x) => put('rating', x)),
                  pick('sort', '排序', options(sorts)),
                  threshold('forgot', '遗忘次数 ≥'),
                  threshold('count', '正式评价次数 ≥'),
                ],
              ),
              gap8,
              Wrap(
                spacing: 10,
                children: [
                  for (final e in {'due': '仅到期', 'star': '仅收藏'}.entries)
                    FilterChip(
                      label: Text(e.value),
                      selected: q[e.key],
                      onSelected: (v) => put(e.key, v),
                    ),
                ],
              ),
              gap8,
              TextFormField(
                key: ValueKey(generation),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: '数量（留空选全部）',
                  hintText: '最多 ${min(3000, matches.length)}',
                  errorText: !valid && amount != '' ? '请填写范围内的正整数' : null,
                ),
                onChanged: (s) => setState(() => amount = s),
              ),
              gap,
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('练习模式')),
                  ButtonSegment(value: false, label: Text('正式复习')),
                ],
                selected: {practice},
                onSelectionChanged: (v) => setState(() => practice = v.first),
              ),
              gap8,
              Text(
                practice ? '只记录练习历史和用时，不改变熟练度与下次到期。' : '四档自评将写入正式历史，并更新下次到期。',
                style: dim(ctx),
              ),
            ],
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: FilledButton(
            onPressed: valid
                ? () {
                    final ids = selectWords(
                      v,
                      q,
                      c.store.now(),
                      shuffle: true,
                    ).take(count).toList();
                    begin(ctx, c, ids, '自由刷词', 'review', practice: practice);
                  }
                : null,
            child: Text(
              '${practice ? '练习' : '正式复习'} $count / ${matches.length} 词',
            ),
          ),
        ),
      ),
    );
  }
}

class QuizPage extends ConsumerWidget {
  const QuizPage({super.key});
  @override
  Widget build(BuildContext ctx, WidgetRef ref) {
    final c = ref.watch(appProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('主动回忆')),
      body: Content(width: 680, [
        Text('打乱词序，英译中自评', style: heading(ctx)),
        gap8,
        Text('先独立回忆，再揭晓并评价。本次只记练习，不会改变排期。自选词请先在词库勾选。', style: dim(ctx)),
        gap,
        for (final group in groups) ...[
          Builder(
            builder: (ctx) {
              final list = c.insights.group(group, c.chosen.toList());
              return Panel(
                padding: 6,
                ListTile(
                  leading: const LabeledIcon(Icons.shuffle_rounded),
                  title: Text(group),
                  subtitle: Text('${list.length} 个词'),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: list.isNotEmpty,
                  onTap: () => begin(
                    ctx,
                    c,
                    list..shuffle(),
                    '主动回忆',
                    'test',
                    practice: true,
                  ),
                ),
              );
            },
          ),
          gap8,
        ],
      ]),
    );
  }
}
