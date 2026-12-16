import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;

import '../controller.dart';
import '../core/model.dart';
import '../core/store.dart';
import '../core/insights.dart';
import '../core/sync.dart';
import '../core/transfer.dart';
import '../core/reading.dart';

import 'package:flutter/gestures.dart';

import '../platform.dart';
part 'shell.dart';
part 'library.dart';
part 'review.dart';
part 'filters.dart';
part 'profile.dart';
part 'feedback.dart';
part 'reading.dart';

const ink = Color(0xff123f3b),
    pine = Color(0xff00675e),
    mint = Color(0xffa8eed4),
    amber = Color(0xffffce84);
const gap = SizedBox(height: 16),
    gap8 = SizedBox(height: 8),
    space = SizedBox(width: 10);
ColorScheme colors(BuildContext ctx) => Theme.of(ctx).colorScheme;
TextStyle heading(BuildContext ctx) =>
    Theme.of(ctx).textTheme.titleLarge!
        .copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.4);
TextStyle dim(BuildContext ctx) =>
    TextStyle(color: colors(ctx).onSurfaceVariant, fontSize: 13, height: 1.55);
ThemeData wordTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: pine, brightness: brightness)
      .copyWith(
        primary: dark ? mint : pine,
        onPrimary: dark ? ink : Colors.white,
        surface: dark ? const Color(0xff182422) : Colors.white,
        onSurface: dark ? const Color(0xffeff8f4) : const Color(0xff172e2b),
        onSurfaceVariant: dark
            ? const Color(0xffb5c7c3)
            : const Color(0xff566c69),
        outlineVariant: dark
            ? const Color(0xff344542)
            : const Color(0xffe1e8e5),
        primaryContainer: dark
            ? const Color(0xff224c44)
            : const Color(0xffdff3ec),
        onPrimaryContainer: dark ? mint : ink,
      );
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamilyFallback: const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'Noto Sans CJK SC',
      'Arial',
    ],
    scaffoldBackgroundColor: dark
        ? const Color(0xff101a19)
        : const Color(0xfff4f7f5),
    appBarTheme: AppBarTheme(
      centerTitle: false,
      scrolledUnderElevation: 0,
      backgroundColor: scheme.surface,
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      height: 69,
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: rounded,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(46, 46),
        shape: rounded,
        side: BorderSide(color: scheme.outline),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
  );
}

void message(BuildContext ctx, String text) {
  final m = ScaffoldMessenger.maybeOf(ctx);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(
    SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      showCloseIcon: true,
    ),
  );
}

Future<void> guard(BuildContext ctx, FutureOr<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (ctx.mounted) message(ctx, friendlyError(e));
  }
}

Future<bool> ask(
  BuildContext ctx,
  String title,
  String text, {
  String yes = '确认',
}) async =>
    await showDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;
Future<String?> input(
  BuildContext ctx,
  String label, {
  String initial = '',
  int lines = 1,
  String? tip,
}) async {
  var result = initial;
  return showDialog<String>(
    context: ctx,
    builder: (c) => AlertDialog(
      title: Text(label),
      content: SizedBox(
        width: 420,
        child: TextFormField(
          autofocus: true,
          initialValue: initial,
          minLines: lines,
          maxLines: lines + 2,
          onChanged: (v) => result = v,
          decoration: InputDecoration(hintText: tip),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(c, result.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

Future<void> speak(BuildContext ctx, FlowController c, String text) =>
    guard(ctx, () => Device.say(text, c.prefs));

Widget selectField<T>(
  String label,
  T value,
  Map<T, String> items,
  ValueChanged<T> onChanged,
) {
  return DropdownButtonFormField<T>(
    key: ValueKey('$label-$value'),
    isExpanded: true,
    initialValue: items.containsKey(value) ? value : null,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final item in items.entries)
        DropdownMenuItem(
          value: item.key,
          child: Text(item.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );
}

Map<String, String> options(Iterable<String> items) => {
  for (final s in items) s: s,
};

class Panel extends StatelessWidget {
  final Widget child;
  final double padding;
  const Panel(this.child, {super.key, this.padding = 20});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: colors(context).surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: colors(context).outlineVariant),
    ),
    padding: EdgeInsets.all(padding),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class Section extends StatelessWidget {
  final String title;
  final Widget? action;
  const Section(this.title, {super.key, this.action});
  @override
  Widget build(BuildContext ctx) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: heading(ctx).copyWith(fontSize: 18)),
        ),
        ?action,
      ],
    ),
  );
}

class FitGrid extends StatelessWidget {
  final List<Widget> children;
  final int columns;
  final double spacing;
  const FitGrid({
    required this.children,
    super.key,
    this.columns = 2,
    this.spacing = 12,
  });
  @override
  Widget build(BuildContext ctx) => LayoutBuilder(
    builder: (ctx, b) {
      final w = (b.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final child in children) SizedBox(width: w, child: child),
        ],
      );
    },
  );
}

class Blank extends StatelessWidget {
  final String text;
  final Widget? action;
  final IconData icon;
  const Blank(
    this.text, {
    super.key,
    this.action,
    this.icon = Icons.inbox_outlined,
  });
  @override
  Widget build(BuildContext ctx) => Panel(
    Column(
      children: [
        gap,
        Icon(icon, color: colors(ctx).primary, size: 40),
        gap,
        Text(text, textAlign: TextAlign.center),
        if (action != null) ...[gap, action!],
        gap,
      ],
    ),
  );
}

class Content extends StatelessWidget {
  final List<Widget> children;
  final double width;
  const Content(this.children, {super.key, this.width = 900});
  @override
  Widget build(BuildContext ctx) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          MediaQuery.sizeOf(ctx).width < 600 ? 16 : 28,
          20,
          MediaQuery.sizeOf(ctx).width < 600 ? 16 : 28,
          64,
        ),
        children: children,
      ),
    ),
  );
}

class LabeledIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  const LabeledIcon(this.icon, {super.key, this.color});
  @override
  Widget build(BuildContext ctx) {
    final tint = color ?? colors(ctx).primary;
    return Container(
      width: 43,
      height: 43,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(icon, color: tint, size: 23),
    );
  }
}
