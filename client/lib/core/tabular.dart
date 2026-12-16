import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'model.dart';

/// 只读取表格数据，不执行公式、宏或外部链接。表头可在说明行之后。
class Tabular {
  static List<List<String>> parse(String name, List<int> bytes) {
    if (bytes.length > 32 * 1024 * 1024) {
      throw const FormatException('文件超过 32 MiB，请分批导入');
    }
    final ext = name.split('.').last.toLowerCase();
    if (ext == 'xlsx') return _sheet(bytes);
    final text = utf8.decode(bytes).replaceFirst('\ufeff', '');
    if (ext == 'json') {
      final decoded = jsonDecode(text);
      final rows = (decoded is List ? decoded : decoded['words']) as List;
      final fields = rows.expand((r) => (r as Map).keys.cast<String>()).toSet();
      return [
        fields.toList(),
        for (final r in rows)
          [
            for (final k in fields)
              r[k] is List ? (r[k] as List).join('|') : str(r[k]),
          ],
      ];
    }
    if (ext != 'csv' && ext != 'txt' && ext != 'tsv') {
      throw const FormatException('支持 XLSX、CSV、TXT 或 JSON');
    }
    return _delimited(text, ext == 'csv' ? ',' : '\t');
  }

  static List<List<String>> _delimited(String text, String sep) {
    final rows = <List<String>>[];
    var row = <String>[];
    var field = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '"' && (quoted || field.isEmpty)) {
        if (quoted && i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (!quoted && (c == sep || c == '\n' || c == '\r')) {
        row.add(field.toString());
        field = StringBuffer();
        if (c != sep) {
          rows.add(row);
          row = [];
          if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        }
      } else {
        field.write(c);
      }
    }
    if (quoted) throw const FormatException('双引号未闭合');
    if (field.isNotEmpty || row.isNotEmpty) {
      rows.add([...row, field.toString()]);
    }
    return rows;
  }

  static List<List<String>> _sheet(List<int> bytes) {
    final zip = ZipDecoder().decodeBytes(bytes);
    if (zip.files.length > 1000 ||
        zip.files.fold<int>(0, (s, f) => s + f.size) > 96 * 1024 * 1024) {
      throw const FormatException('工作簿过大');
    }
    XmlDocument? doc(String name) {
      final file = zip.findFile(name);
      if (file == null) return null;
      final text = utf8.decode(file.content);
      if (text.contains('<!DOCTYPE')) {
        throw const FormatException('不接受带外部声明的工作簿');
      }
      return XmlDocument.parse(text);
    }

    final shared =
        doc('xl/sharedStrings.xml')
            ?.findAllElements('si', namespaceUri: '*')
            .map(
              (si) => si
                  .findAllElements('t', namespaceUri: '*')
                  .map((e) => e.innerText)
                  .join(),
            )
            .toList() ??
        [];
    final sheets = zip.files
        .where((f) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name))
        .toList();
    if (sheets.isEmpty) throw const FormatException('没有找到工作表');
    final sheet = doc(
      zip.findFile('xl/worksheets/sheet1.xml')?.name ?? sheets.first.name,
    )!;
    final result = <List<String>>[];
    for (final row in sheet.findAllElements('row', namespaceUri: '*')) {
      final values = <String>[];
      for (final cell in row.findElements('c', namespaceUri: '*')) {
        final ref = cell.getAttribute('r') ?? '';
        int col = 0;
        for (final code in ref.codeUnits) {
          if (code < 65 || code > 90) break;
          col = col * 26 + code - 64;
        }
        if (col == 0) col = values.length + 1;
        if (col > 256) continue;
        final type = cell.getAttribute('t');
        var value =
            cell.findElements('v', namespaceUri: '*').firstOrNull?.innerText ??
            '';
        if (type == 's') value = shared[int.parse(value)];
        if (type == 'inlineStr') {
          value = cell
              .findAllElements('t', namespaceUri: '*')
              .map((e) => e.innerText)
              .join();
        }
        if (type == 'e') value = '';
        while (values.length < col) {
          values.add('');
        }
        values[col - 1] = value;
      }
      final n = number(row.getAttribute('r'), result.length + 1);
      if (n > 50000) throw const FormatException('请拆分为不超过 5 万行的表格');
      while (result.length + 1 < n) {
        result.add([]);
      }
      result.add(values);
    }
    return result;
  }

  static Uint8List encode(List<List<String>> rows, String ext) {
    if (ext == 'xlsx') return _xlsx(rows);
    if (ext == 'json') {
      final data = [
        for (final row in rows.skip(1))
          {
            for (int i = 0; i < rows.first.length; i++)
              rows.first[i]: i < row.length ? row[i] : '',
          },
      ];
      return utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
    }
    String quote(String value) {
      // 禁止 Excel 将可编辑词条当成公式执行。
      final safe = RegExp(r'^[\s]*[=+\-@]').hasMatch(value) ? "'$value" : value;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final sep = ext == 'csv' ? ',' : '\t';
    return utf8.encode(
      '\ufeff${rows.map((row) => row.map(quote).join(sep)).join('\r\n')}',
    );
  }

  static Uint8List _xlsx(List<List<String>> rows) {
    final zip = Archive();
    void add(String name, String xml) => zip.addFile(
      ArchiveFile.string(
        name,
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>$xml',
      ),
    );
    const base = 'http://schemas.openxmlformats.org';
    const rel = '$base/officeDocument/2006/relationships';
    const main = '$base/spreadsheetml/2006/main';
    add(
      '[Content_Types].xml',
      '<Types xmlns="$base/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
    );
    add(
      '_rels/.rels',
      '<Relationships xmlns="$base/package/2006/relationships"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    );
    add(
      'xl/workbook.xml',
      '<workbook xmlns="$main" xmlns:r="$rel"><sheets><sheet name="词汇库" sheetId="1" r:id="rId1"/></sheets></workbook>',
    );
    add(
      'xl/_rels/workbook.xml.rels',
      '<Relationships xmlns="$base/package/2006/relationships"><Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    );
    final b = StringBuffer(
      '<worksheet xmlns="$main"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" xSplit="1" topLeftCell="B2" state="frozen"/></sheetView></sheetViews><cols><col min="1" max="100" width="24" customWidth="1"/></cols><sheetData>',
    );
    for (final (i, row) in rows.indexed) {
      b.write('<row r="${i + 1}">');
      for (final (j, s) in row.indexed) {
        if (s.isEmpty) continue;
        var x = j + 1;
        var col = '';
        while (x > 0) {
          col = String.fromCharCode(65 + (x - 1) % 26) + col;
          x = (x - 1) ~/ 26;
        }
        final content = const HtmlEscape(HtmlEscapeMode.element)
            .convert(s.replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]'), ''));
        b.write(
          '<c r="$col${i + 1}" t="inlineStr"><is><t xml:space="preserve">$content</t></is></c>',
        );
      }
      b.write('</row>');
    }
    add('xl/worksheets/sheet1.xml', '$b</sheetData></worksheet>');
    return Uint8List.fromList(ZipEncoder().encode(zip));
  }
}
