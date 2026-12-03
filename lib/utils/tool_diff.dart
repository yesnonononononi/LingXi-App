import 'dart:convert';
import 'dart:math';

enum DiffLineKind { add, del, context }

class DiffLine {
  const DiffLine({
    required this.kind,
    this.lineNumber,
    required this.text,
  });

  final DiffLineKind kind;
  final int? lineNumber;
  final String text;
}

class FileDiff {
  const FileDiff({
    required this.lines,
    this.plusLines,
    this.minusLines,
    required this.oversize,
  });

  final List<DiffLine> lines;
  final int? plusLines;
  final int? minusLines;
  final bool oversize;
}

/// 逐行渲染上限：超过该行数只看增删统计，避免手机端构建过多行节点。
const int maxRenderedDiffLines = 400;

Map<String, dynamic> _toArgs(Object? rawInput) {
  if (rawInput is! Map) return const {};
  final args = rawInput['args'];
  return args is Map ? Map<String, dynamic>.from(args) : const {};
}

({int? plusLines, int? minusLines}) _readLineStats(Map<String, dynamic>? rawOutput) {
  if (rawOutput == null) return (plusLines: null, minusLines: null);
  final output = rawOutput['output'];
  if (output is! String || !output.trimLeft().startsWith('{')) {
    return (plusLines: null, minusLines: null);
  }
  try {
    final parsed = jsonDecode(output);
    if (parsed is! Map) return (plusLines: null, minusLines: null);
    int? stat(Object? value) =>
        value is int && value >= 0 ? value : null;
    return (
      plusLines: stat(parsed['plusLines']),
      minusLines: stat(parsed['minusLines']),
    );
  } catch (_) {
    return (plusLines: null, minusLines: null);
  }
}

int? _readStartLine(Object? metaData, String key) {
  if (metaData is! Map) return null;
  final meta = metaData['_meta'];
  if (meta is! Map) return null;
  final fileEdit = meta['fileEdit'];
  if (fileEdit is! Map) return null;
  final value = fileEdit[key];
  return value is num && value > 0 ? value.toInt() : null;
}

List<String> _splitLines(String text) {
  if (text.isEmpty) return const [];
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  if (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return lines;
}

({String oldText, String newText})? _editSides(Map<String, dynamic> args) {
  final type = args['type'] is String ? args['type'] as String : '';
  final oldText = args['oldText'] is String ? args['oldText'] as String : '';
  final newText = args['newText'] is String ? args['newText'] as String : '';

  final ({String oldText, String newText}) sides;
  if (type == 'DELETE') {
    sides = (oldText: oldText, newText: '');
  } else if (type == 'INSERT_BEFORE' || type == 'INSERT_AFTER') {
    sides = (oldText: '', newText: newText);
  } else {
    sides = (oldText: oldText, newText: newText);
  }
  return (sides.oldText.isNotEmpty || sides.newText.isNotEmpty) ? sides : null;
}

/// 解析 `edit_file` / `write_file` 的行级 diff（含行号与增删统计）。
FileDiff? parseFileDiff({
  required String? toolName,
  required Object? rawInput,
  required Map<String, dynamic>? rawOutput,
  required Object? metaData,
}) {
  if (toolName != 'edit_file' && toolName != 'write_file') return null;
  final args = _toArgs(rawInput);
  final stats = _readLineStats(rawOutput);

  final ({String oldText, String newText})? sides;
  if (toolName == 'write_file') {
    final content = args['content'] is String ? args['content'] as String : '';
    sides = content.isNotEmpty ? (oldText: '', newText: content) : null;
  } else {
    sides = _editSides(args);
  }
  if (sides == null) return null;

  final oldLines = _splitLines(sides.oldText);
  final newLines = _splitLines(sides.newText);
  if (oldLines.length + newLines.length > maxRenderedDiffLines) {
    return FileDiff(
      lines: const [],
      plusLines: stats.plusLines,
      minusLines: stats.minusLines,
      oversize: true,
    );
  }

  var oldCursor = _readStartLine(metaData, 'oldStartLine');
  var newCursor = _readStartLine(metaData, 'newStartLine');

  final lines = <DiffLine>[];
  for (final op in _computeLineDiff(oldLines, newLines)) {
    switch (op.kind) {
      case DiffLineKind.del:
        lines.add(DiffLine(kind: DiffLineKind.del, lineNumber: oldCursor, text: op.text));
        if (oldCursor != null) oldCursor += 1;
      case DiffLineKind.add:
        lines.add(DiffLine(kind: DiffLineKind.add, lineNumber: newCursor, text: op.text));
        if (newCursor != null) newCursor += 1;
      case DiffLineKind.context:
        lines.add(DiffLine(kind: DiffLineKind.context, lineNumber: newCursor, text: op.text));
        if (newCursor != null) newCursor += 1;
        if (oldCursor != null) oldCursor += 1;
    }
  }

  return FileDiff(
    lines: lines,
    plusLines: stats.plusLines,
    minusLines: stats.minusLines,
    oversize: false,
  );
}

List<({DiffLineKind kind, String text})> _computeLineDiff(
  List<String> oldLines,
  List<String> newLines,
) {
  final n = oldLines.length;
  final m = newLines.length;
  final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));

  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      if (oldLines[i] == newLines[j]) {
        dp[i][j] = dp[i + 1][j + 1] + 1;
      } else {
        dp[i][j] = max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
  }

  final ops = <({DiffLineKind kind, String text})>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (oldLines[i] == newLines[j]) {
      ops.add((kind: DiffLineKind.context, text: newLines[j]));
      i += 1;
      j += 1;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      ops.add((kind: DiffLineKind.del, text: oldLines[i]));
      i += 1;
    } else {
      ops.add((kind: DiffLineKind.add, text: newLines[j]));
      j += 1;
    }
  }
  while (i < n) {
    ops.add((kind: DiffLineKind.del, text: oldLines[i]));
    i += 1;
  }
  while (j < m) {
    ops.add((kind: DiffLineKind.add, text: newLines[j]));
    j += 1;
  }
  return ops;
}
