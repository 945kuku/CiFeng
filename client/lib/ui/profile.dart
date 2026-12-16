part of 'pages.dart';

Future<void> restoreBackup(
  BuildContext ctx,
  FlowController c,
  InputFile file,
) async {
  final items = c.store.inspectBackup(file.bytes);
  final choice = await showDialog<String>(
    context: ctx,
    builder: (ctx) => AlertDialog(
      title: const Text('恢复备份'),
      content: Text('已校验 ${items.length} 条操作。合并会按编号去重。替换会移除访客当前数据，请先另存备份。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        if (c.guest)
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'replace'),
            child: const Text('替换访客库'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, 'merge'),
          child: const Text('合并恢复'),
        ),
      ],
    ),
  );
  if (choice == null || !ctx.mounted) return;
  if (choice == 'replace' &&
      !await ask(ctx, '确认替换访客库？', '此操作无法自动撤销。', yes: '替换')) {
    return;
  }
  c.change((s) => s.restore(items, replace: choice == 'replace'));
  if (ctx.mounted) message(ctx, '备份已恢复，当前 ${c.view.words.length} 个词');
}

class ProfilePage extends StatelessWidget {
  final FlowController c;
  const ProfilePage(this.c, {super.key});
  Future<void> plan(BuildContext ctx) async {
    final prefs = c.prefs;
    final values = <String, int>{};
    const labels = {
      'goal': '新词目标（个）',
      'reviewMin': '快速复习（分钟）',
      'newMin': '学习新词（分钟）',
      'readMin': '语境阅读（分钟）',
      'testMin': '主动回忆（分钟）',
    };
    for (final k in labels.keys) {
      values[k] = prefs[k];
    }
    final ok = await showDialog<bool>(
      context: ctx,
      builder: (context) => StatefulBuilder(
        builder: (ctx, set) {
          final total = values.entries
              .where((e) => e.key != 'goal')
              .fold<int>(0, (s, e) => s + e.value);
          return AlertDialog(
            title: Text('每天 $total 分钟'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in labels.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextFormField(
                        initialValue: '${values[item.key]}',
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: item.value),
                        onChanged: (v) =>
                            set(() => values[item.key] = number(v, -1)),
                      ),
                    ),
                  gap8,
                  const Text('每项可设为 0，表示不限制该环节时长或不设新词目标。'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: values.values.any((n) => n < 0 || n > 999)
                    ? null
                    : () => Navigator.pop(ctx, true),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    if (ok == true) c.change((s) => s.preferences(values));
  }

  void set(String key, dynamic value) =>
      c.change((s) => s.preferences({key: value}));
  @override
  Widget build(BuildContext ctx) {
    final p = c.prefs;
    final steps = strings(p['steps']);
    final total = [
      'reviewMin',
      'newMin',
      'readMin',
      'testMin',
    ].fold<int>(0, (n, k) => n + number(p[k]));
    final days = (p['days'] as List).join('，');
    final books = {
      '': '所有词书',
      for (final entry in c.view.books.entries)
        entry.key: str(entry.value['name']),
    };
    return Content([
      Panel(
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const LabeledIcon(Icons.person_outline),
          title: Text(c.username),
          subtitle: Text('${c.status} · ${c.store.pending} 条待传'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => ctx.push('/account'),
        ),
      ),
      const Section('学习偏好'),
      Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('每天 $total 分钟 · ${p['goal']} 个新词'),
              subtitle: Text(
                '复习 ${p['reviewMin']}   新词 ${p['newMin']}   阅读 ${p['readMin']}   回忆 ${p['testMin']} 分钟',
              ),
              trailing: const Icon(Icons.tune),
              onTap: () => plan(ctx),
            ),
            gap,
            selectField(
              '快速学习范围',
              books.containsKey(p['book']) ? str(p['book']) : '',
              books,
              (b) => set('book', b),
            ),
            gap,
            selectField('主题', str(p['theme']), const {
              'system': '跟随系统',
              'light': '浅色',
              'dark': '深色',
            }, (t) => set('theme', t)),
            gap,
            selectField(
              '学习日时区',
              str(p['zone']),
              options({
                defaultZone,
                'Asia/Tokyo',
                'Asia/Hong_Kong',
                'Europe/London',
                'America/New_York',
                'America/Los_Angeles',
                'UTC',
                ...tz.timeZoneDatabase.locations.keys.toList()..sort(),
              }),
              (z) => set('zone', z),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('开启学习手势'),
              subtitle: const Text('右滑揭晓，左滑跳过'),
              value: p['gestures'],
              onChanged: (x) => set('gestures', x),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('新词一次展示'),
              value: p['single'],
              onChanged: (x) => set('single', x),
            ),
            if (p['single'] == false) ...[
              Text('分步学习 · 最后遮义回忆', style: dim(ctx)),
              Wrap(
                spacing: 8,
                children: [
                  for (final k in stepLabels.keys.where((s) => s != 'recall'))
                    FilterChip(
                      label: Text(stepLabels[k]!),
                      selected: steps.contains(k),
                      onSelected: (selected) => set('steps', [
                        for (final key in stepLabels.keys)
                          if (key == 'recall' ||
                              (k == key ? selected : steps.contains(key)))
                            key,
                      ]),
                    ),
                ],
              ),
            ],
            gap,
            selectField('英语发音', str(p['voice']), const {
              'en-US': '美式英语',
              'en-GB': '英式英语',
            }, (v) => set('voice', v)),
              if (Device.supportsVoicePack)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('导入离线语音包'),
                  subtitle: const Text('选择 .wfvoice 文件替换旧包。美音优先使用本机录音，英音缺失时也可用。此设备各账号共用，不同步。'),
                  onTap: () => guard(ctx, () async {
                    final count = await Device.installVoice();
                    if (count != null && ctx.mounted) {
                      message(ctx, '已导入 $count 段语音，请点下方喇叭试听');
                    }
                  }),
                  trailing: IconButton(
                    tooltip: '移除本机语音包',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => guard(ctx, () async {
                      if (await ask(ctx, '移除语音包？', '只移除本机离线语音，不会删除词库或学习记录。')) {
                        await Device.clearVoice();
                        if (ctx.mounted) message(ctx, '已移除语音包');
                      }
                    }),
                  ),
                ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('新词自动发音'),
              value: p['autoSound'],
              onChanged: (x) => set('autoSound', x),
            ),
            Row(
              children: [
                Text('语速 ${(p['rate'] as num).toStringAsFixed(1)}×'),
                Expanded(
                  child: Slider(
                    value: (p['rate'] as num).toDouble(),
                    min: .5,
                    max: 1.5,
                    divisions: 10,
                    onChanged: (v) => set('rate', v),
                  ),
                ),
                IconButton(
                  tooltip: '试听',
                  onPressed: () => speak(ctx, c, 'Welcome to CiFeng.'),
                  icon: const Icon(Icons.volume_up_outlined),
                ),
              ],
            ),
          ],
        ),
      ),
      const Section('复习排期'),
      Panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            selectField('调度算法', str(p['algo']), const {
              'fixed': '固定间隔',
              'fsrs': 'FSRS',
            }, (a) => set('algo', a)),
            if (p['algo'] == 'fixed')
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('阶段日（第 1 天为当天）'),
                subtitle: Text(days),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () async {
                  final raw = await input(
                    ctx,
                    '各阶段的第几天',
                    initial: days,
                    tip: '逗号分隔，第一项为 1',
                  );
                  if (raw == null) return;
                  final list = raw
                      .split(RegExp(r'[,，\s]+'))
                      .map((s) => number(s))
                      .toList();
                  if (list.length < 2 ||
                      list.length > 40 ||
                      list.first != 1 ||
                      list.last > 3650 ||
                      List.generate(
                        list.length - 1,
                        (i) => list[i] >= list[i + 1],
                      ).any((x) => x)) {
                    if (ctx.mounted) {
                      message(ctx, '请填写 2–40 个严格递增的整数，首项 1，最大 3650');
                    }
                    return;
                  }
                  set('days', list);
                },
              )
            else ...[
              gap,
              Text('目标保持率 ${((p['retention'] as num) * 100).round()}%'),
              Slider(
                value: (p['retention'] as num).toDouble(),
                min: .7,
                max: .97,
                divisions: 27,
                onChanged: (x) => set('retention', x),
              ),
            ],
            Text('从下一次正式评价起生效，保留原排期和历史参数。保持率是调度目标。', style: dim(ctx)),
          ],
        ),
      ),
      const Section('本地数据'),
      Panel(
        Column(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.save_alt),
              title: const Text('完整备份'),
              subtitle: const Text('当前身份的词库、设置、历史、文章和会话，不含登录凭据'),
              onTap: () => guard(ctx, () async {
                if (!await ask(
                  ctx,
                  '保存本地备份？',
                  '文件含个人数据，以明文保存，请存放在可信位置。',
                  yes: '选择位置',
                )) {
                  return;
                }
                final saved = await Device.save(
                  '词逢-${c.insights.date}.wfb',
                  c.store.backup(),
                );
                if (saved && ctx.mounted) message(ctx, '备份已保存');
              }),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restore),
              title: const Text('恢复备份'),
              onTap: () => guard(ctx, () async {
                final file = await Device.open();
                if (file != null && ctx.mounted) {
                  await restoreBackup(ctx, c, file);
                }
              }),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: const Text('保存词表模板'),
              onTap: () => exportDialog(ctx, c, template: true),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline),
              title: const Text('词逢 1.0.2 · 开源许可'),
              onTap: () => showLicensePage(
                context: ctx,
                applicationName: '词逢',
                applicationIcon: brandIcon(48),
                applicationVersion: '1.0.2',
              ),
            ),
          ],
        ),
      ),
    ]);
  }
}

class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key});
  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  late final FlowController c;
  late String address;
  final certificate = TextEditingController();
  String get pem => certificate.text.trim();
  String get fingerprint {
    try {
      return publicFingerprint(pem);
    } on FormatException catch (e) {
      return e.message;
    }
  }

  Future<void> loadCertificate() async {
    final file = await Device.open();
    if (file == null || !mounted) return;
    if (file.bytes.length > 32768) {
      throw const FormatException('请选择小于 32 KiB 的 PEM 证书');
    }
    final text = utf8.decode(file.bytes).trim();
    if (publicFingerprint(text).isEmpty) throw const FormatException('文件为空');
    setState(() {
      certificate.text = text;
      status = '';
    });
  }

  final pass = TextEditingController();
  String user = '', status = '';
  bool busy = false, register = false;
  @override
  void initState() {
    super.initState();
    c = ref.read(appProvider);
    address = c.address;
    certificate.text = c.certificate;
  }

  @override
  void dispose() {
    certificate.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> act(String mode) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = '';
    });
    Api? api;
    try {
      api = Api(address.trim(), pem);
      if (mode == 'ping') {
        await api.ping();
        c.connection(address.trim(), pem);
        status = '连接成功 · 同步协议 1';
      } else {
        if (pass.text.length < 10 || user.trim().length < 3) {
          throw const FormatException('用户名至少 3 个字符，密码至少 10 位');
        }
        await c.login(api, user, pass.text, register);
        if (mounted) pass.clear();
        status = '';
      }
    } catch (e) {
      status = friendlyError(e);
    } finally {
      api?.close();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> migrate() async {
    final guest = Store(c.db);
    final extra = guest.view.all.values
        .where((op) => !c.view.all.containsKey(op.id))
        .toList();
    final overlap = guest.view.words.keys
        .where(c.view.words.containsKey)
        .length;
    if (extra.isEmpty) {
      message(context, '没有新的访客记录');
      return;
    }
    if (await ask(
      context,
      '合并访客数据到 ${c.username}？',
      '访客库有 ${guest.view.words.length} 个词、${guest.view.grades.length} 次评价和 ${guest.view.articles.length} 篇文章。重合词条 $overlap 个，将合并 ${extra.length} 条操作。相同字段按时间和编号决定生效版本，访客原件保留。确认后会上传到你配置的服务器。',
      yes: '确认合并',
    )) {
      c.change((s) => s.add(extra));
      await c.sync();
    }
  }

  @override
  Widget build(BuildContext ctx) {
    ref.watch(appProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('账号与同步')),
      body: Content(width: 680, [
        Panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.username, style: heading(ctx)),
              gap8,
              Text(
                c.guest
                    ? '访客数据仅保存在本机。登录后可选是否迁移。'
                    : '${c.status} · 待传 ${c.store.pending} 条\n上次成功    ${c.cal.stamp(c.store.success)}',
              ),
              if (c.failure != null) ...[
                gap8,
                Text(c.failure!, style: TextStyle(color: colors(ctx).error)),
              ],
              if (!c.guest) ...[
                gap,
                SelectableText(c.address),
                gap,
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: c.syncing ? null : c.sync,
                      icon: const Icon(Icons.sync),
                      label: Text(c.syncing ? '同步中' : '立即同步'),
                    ),
                    OutlinedButton(
                      onPressed: c.syncing ? null : migrate,
                      child: const Text('预览访客迁移'),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (await ask(
                          ctx,
                          '退出当前账号？',
                          '本地记录将隔离保留。退出后可切换账号，未传记录下次登录会继续同步。',
                          yes: '退出',
                        )) {
                          await c.logout();
                          if (mounted) setState(() => register = false);
                        }
                      },
                      child: const Text('退出 / 切换账号'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (c.guest) ...[
          const Section('连接自己的服务器'),
          Panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: address,
                  onChanged: (v) => address = v,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: 'https://192.168.1.10:8443',
                  ),
                  keyboardType: TextInputType.url,
                ),
                gap8,
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('局域网证书（PEM）'),
                  subtitle: Text(pem.isEmpty ? '默认使用系统信任链' : '使用指定的证书'),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => guard(ctx, loadCertificate),
                          icon: const Icon(Icons.file_open_outlined),
                          label: const Text('选择 PEM 文件'),
                        ),
                        if (pem.isNotEmpty)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(certificate.clear),
                            child: const Text('清除证书'),
                          ),
                      ],
                    ),
                    if (pem.isNotEmpty) ...[
                      gap8,
                      SelectableText(
                        '请与电脑核对 SHA-256\n$fingerprint',
                        style: dim(ctx),
                      ),
                      gap8,
                    ],
                    TextFormField(
                      controller: certificate,
                      onChanged: (_) => setState(() {}),
                      minLines: 4,
                      maxLines: 8,
                      decoration: const InputDecoration(
                        hintText: '仅粘贴可信电脑生成的公开证书，不要粘贴私钥',
                      ),
                    ),
                  ],
                ),
                gap8,
                OutlinedButton.icon(
                  onPressed: busy ? null : () => act('ping'),
                  icon: const Icon(Icons.wifi_tethering),
                  label: const Text('测试并保存连接'),
                ),
                gap,
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('登录')),
                    ButtonSegment(value: true, label: Text('注册')),
                  ],
                  selected: {register},
                  onSelectionChanged: (v) => setState(() => register = v.first),
                ),
                gap,
                TextFormField(
                  onChanged: (v) => user = v,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    hintText: '3–32 位字母、数字、下划线或短横线',
                  ),
                ),
                gap,
                TextField(
                  controller: pass,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '密码（至少 10 位）'),
                ),
                gap,
                FilledButton(
                  onPressed: busy ? null : () => act('auth'),
                  child: Text(register ? '注册并登录' : '登录'),
                ),
                if (busy) ...[gap, const LinearProgressIndicator()],
                if (status.isNotEmpty) ...[gap, SelectableText(status)],
              ],
            ),
          ),
        ],
      ]),
    );
  }
}
