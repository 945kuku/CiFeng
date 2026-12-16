part of 'pages.dart';

class StatsPage extends StatefulWidget {
  final FlowController c;
  const StatsPage(this.c, {super.key});
  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  int span = 7;
  @override
  Widget build(BuildContext ctx) {
    final c = widget.c, v = c.view, a = c.insights, t = colors(ctx);
    final dates = List.generate(span, (i) => c.cal.plus(a.date, i + 1 - span));
    final days = dates.map(a.on);
    final total = days.fold(0, (s, d) => s + d.elapsed);
    final attempts = days.fold(0, (s, d) => s + d.attempts);
    final samples = days.fold(0, (s, d) => s + d.samples);
    final recall = days.fold(0, (s, d) => s + d.recall);
    final frequent =
        v.words.values.where((w) => v.states[w.id]!.forgotten > 0).toList()
          ..sort(
            (a, b) =>
                v.states[b.id]!.forgotten.compareTo(v.states[a.id]!.forgotten),
          );
    final metrics = {
      '有效用时': durationText(total),
      '正式评价': '$attempts 次',
      '练习': '${days.fold(0, (s, d) => s + d.practices)} 次',
      '新词': '${days.fold(0, (s, d) => s + d.fresh.length)} 个',
      '复习词次': '${days.fold(0, (s, d) => s + d.review.length)} 个',
      '平均回忆': samples > 0
          ? '${(recall / samples / 1000).toStringAsFixed(1)} 秒'
          : '暂无数据',
      '每分钟评价': total > 0 && attempts > 0
          ? (attempts * 60000 / total).toStringAsFixed(2)
          : '暂无数据',
    };
    return Content(width: 1040, [
      Row(
        children: [
          Expanded(child: Text('近 $span 天', style: heading(ctx))),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 7, label: Text('7 天')),
              ButtonSegment(value: 30, label: Text('30 天')),
            ],
            selected: {span},
            onSelectionChanged: (s) => setState(() => span = s.first),
          ),
        ],
      ),
      gap,
      Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FitGrid(
              columns: MediaQuery.sizeOf(ctx).width < 600 ? 2 : 4,
              children: [
                for (final e in metrics.entries)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.key, style: dim(ctx)),
                      gap8,
                      Text(e.value, style: heading(ctx).copyWith(fontSize: 19)),
                    ],
                  ),
              ],
            ),
            gap,
            Text(
              '回忆样本 $samples 次，排除引导新词和直接标为认识的词。单位时间学习量以全部有效学习分钟为分母。',
              style: dim(ctx),
            ),
          ],
        ),
      ),
      const Section('正式评价趋势'),
      Panel(_Bars({for (final d in dates) d: a.on(d).attempts})),
      const Section('保持表现 · 首次独立自评'),
      Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in a.retention.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.key == 1 ? '次日' : '${item.key} 天后'),
                subtitle: Text(
                  '答对 ${item.value.values.where((ok) => ok).length} / 样本 ${item.value.length}',
                ),
                trailing: Text(
                  item.value.isEmpty
                      ? '暂无数据'
                      : '${(item.value.values.where((ok) => ok).length * 100 / item.value.length).toStringAsFixed(1)}%',
                ),
              ),
            Text(
              '按首次学习后的指定自然日取该词首次独立正式回忆，2–4 为自评答对。分母为该日有样本的词数，跨全部历史。当天重复和练习不参与。客观正确率暂无数据。',
              style: dim(ctx),
            ),
          ],
        ),
      ),
      const Section('预计复习量'),
      Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '未来 7 天 ${a.forecast(7)} 个     30 天 ${a.forecast(30)} 个',
              style: heading(ctx).copyWith(fontSize: 18),
            ),
            gap8,
            Text(
              '今日排期 ${a.load[a.date] ?? 0} 个，过往逾期 ${a.overdue} 个。图中从明天起，按当前排期预测，未加入尚未发生的复习。',
              style: dim(ctx),
            ),
            gap,
            _Bars({
              for (int i = 1; i <= span; i++)
                c.cal.plus(a.date, i): a.load[c.cal.plus(a.date, i)] ?? 0,
            }),
          ],
        ),
      ),
      const Section('学习日历 · 近 12 周'),
      Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < 6; i++)
              Row(
                children: [
                  for (int j = 0; j < 14; j++)
                    Expanded(
                      child: Builder(
                        builder: (ctx) {
                          final date = c.cal.plus(a.date, -83 + i * 14 + j);
                          final d = a.on(date);
                          return Tooltip(
                            message:
                                '$date   ${durationText(d.elapsed)}   ${d.attempts} 次正式评价',
                            triggerMode: TooltipTriggerMode.tap,
                            child: Container(
                              margin: const EdgeInsets.all(2),
                              height: 22,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(4),
                                color: d.active
                                    ? t.primary.withValues(
                                        alpha: min(
                                          1,
                                          .22 + d.elapsed / 1800000,
                                        ),
                                      )
                                    : t.outlineVariant,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            gap8,
            Text('左上最早，右下为今天。颜色越深，有效学习时间越长。点击查看日期和用量。', style: dim(ctx)),
          ],
        ),
      ),
      const Section('最近熟练度'),
      Panel(
        Column(
          children: [
            for (int i = 0; i <= 4; i++)
              _Meter(
                ratingLabels[i],
                v.states.values.where((p) => p.rating == i).length,
                v.words.length,
              ),
          ],
        ),
      ),
      const Section('词书进度'),
      Panel(
        Column(
          children: [
            if (v.books.isEmpty) const Text('暂无词书'),
            for (final e in v.books.entries)
              Builder(
                builder: (_) {
                  final ids = v.words.keys.where(
                    (id) => v.words[id]!.books.containsKey(e.key),
                  );
                  return _Meter(
                    e.value['name'],
                    ids.where((id) => v.states[id]!.studied).length,
                    ids.length,
                  );
                },
              ),
          ],
        ),
      ),
      const Section('易忘词 · 历史前十'),
      Panel(
        Column(
          children: [
            if (frequent.isEmpty) const Text('暂无数据'),
            for (final w in frequent.take(10))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(w.text),
                subtitle: Text(w.meaning),
                trailing: Text('遗忘 ${v.states[w.id]!.forgotten} 次'),
                onTap: () => ctx.push('/word', extra: w.id),
              ),
          ],
        ),
      ),
    ]);
  }
}

class _Meter extends StatelessWidget {
  final String label;
  final int value, total;
  const _Meter(this.label, this.value, this.total);
  @override
  Widget build(BuildContext ctx) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        space,
        Expanded(
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : value / total,
            borderRadius: BorderRadius.circular(6),
            minHeight: 8,
          ),
        ),
        space,
        Text('$value / $total'),
      ],
    ),
  );
}

class _Bars extends StatelessWidget {
  final Map<String, int> values;
  const _Bars(this.values);
  @override
  Widget build(BuildContext ctx) {
    final peak = values.values.reduce(max);
    if (peak == 0) return const Center(child: Text('暂无数据'));
    return Column(
      children: [
        SizedBox(
          height: 120,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final e in values.entries)
                Expanded(
                  child: Tooltip(
                    message: '${e.key}   ${e.value}',
                    triggerMode: TooltipTriggerMode.tap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Container(
                        height: 3 + 113 * e.value / peak,
                        decoration: BoxDecoration(
                          color: e.value == 0
                              ? colors(ctx).outlineVariant
                              : colors(ctx).primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        gap8,
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(values.keys.first.substring(5)),
            Text('峰值 $peak'),
            Text(values.keys.last.substring(5)),
          ],
        ),
      ],
    );
  }
}
