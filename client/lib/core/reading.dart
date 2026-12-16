import 'model.dart';

const themes = ['连续修仙故事', '游戏开发', '计算机英语', '日常对话', '考研阅读'];
const levels = ['基础 A2', '进阶 B1', '考研 B2', '挑战 C1'];
String makePrompt(
  String theme,
  String level,
  List<Word> words,
  String previous,
) {
  final target = words.map((w) => w.text).join(', ');
  return '''请写一篇主题为「$theme」的英文短文，难度 $level，适合中国英语学习者。英文自然连贯，尽量使用下列目标词，允许合理变形，不必为了覆盖率生硬堆词。${theme == themes.first ? '请保留人物设定、推进情节，并在结尾留下下一章的线索。' : ''}
${previous.trim().isEmpty ? '' : '前情或情境要求：${previous.trim()}\n'}目标词：$target
请严格依次返回以下内容，每个标题单独占一行。
## English
先给纯英文正文。
## 中文翻译
给出自然、完整的中文译文。
## 重点搭配
列出文中的重点搭配和中文解释。
## 理解题
用英文提 5 道理解题，答案和解析统一放在题目之后。
## 实际覆盖
列出真正用到的目标词及其文中形式，另列未使用的词。''';
}

Json splitArticle(String text) {
  final split = RegExp(
    r'^\s*(?:#+\s*)?(?:中文翻译|译文|Translation)\s*[:：]?\s*$',
    caseSensitive: false,
    multiLine: true,
  ).firstMatch(text);
  final body = split == null ? text : text.substring(0, split.start);
  return {
    'body': body
        .replaceFirst(RegExp(r'^\s*#+\s*English\s*', caseSensitive: false), '')
        .trim(),
    'translation': split == null ? '' : text.substring(split.end).trim(),
  };
}

String plainWord(String word) => normalized(word).replaceAll('’', "'");
List<String> forms(String token) {
  final key = plainWord(token);
  final options = <String>[key];
  if (key.length >= 4) {
    if (key.endsWith('ies')) {
      options.add('${key.substring(0, key.length - 3)}y');
    }
    for (final suffix in ['s', 'es', 'ed', 'ing']) {
      if (key.endsWith(suffix) && key.length > suffix.length + 1) {
        final prefix = key.substring(0, key.length - suffix.length);
        options.addAll([prefix, '${prefix}e']);
        if (prefix.length >= 2 &&
            prefix[prefix.length - 1] == prefix[prefix.length - 2]) {
          options.add(prefix.substring(0, prefix.length - 1));
        }
      }
    }
  }
  return options;
}

/// 可选文章来源的边界。默认流程只走本地提示词与手动粘贴，没有网络实现或密钥依赖。
/// 若接入其他实现，应先由用户确认待发送的提示词，只返回可供用户编辑的原文。
abstract interface class ArticleGenerator {
  Future<String> generate(String confirmedPrompt);
}
