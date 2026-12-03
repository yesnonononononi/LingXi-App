import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/utils/tool_diff.dart';

void main() {
  group('parseFileDiff', () {
    test('edit_file 解析行级 diff、起始行号与增删统计', () {
      final diff = parseFileDiff(
        toolName: 'edit_file',
        rawInput: {
          'args': {
            'oldText': 'line1\noldLine\nline3\n',
            'newText': 'line1\nnewLineA\nnewLineB\nline3\n',
          },
        },
        rawOutput: {'output': '{"plusLines":2,"minusLines":1}'},
        metaData: {
          '_meta': {
            'fileEdit': {'oldStartLine': 10, 'newStartLine': 10},
          },
        },
      );

      expect(diff, isNotNull);
      expect(diff!.oversize, isFalse);
      expect(diff.plusLines, 2);
      expect(diff.minusLines, 1);
      expect(diff.lines.any((l) => l.kind == DiffLineKind.del && l.lineNumber == 11 && l.text == 'oldLine'), isTrue);
      expect(diff.lines.any((l) => l.kind == DiffLineKind.add && l.lineNumber == 11 && l.text == 'newLineA'), isTrue);
      expect(diff.lines.any((l) => l.kind == DiffLineKind.add && l.lineNumber == 12 && l.text == 'newLineB'), isTrue);
    });

    test('DELETE 与 INSERT_BEFORE 按 type 裁边', () {
      final del = parseFileDiff(
        toolName: 'edit_file',
        rawInput: {
          'args': {'type': 'DELETE', 'oldText': 'gone', 'newText': 'shouldIgnore'},
        },
        rawOutput: null,
        metaData: null,
      );
      expect(del, isNotNull);
      expect(del!.lines.every((l) => l.kind == DiffLineKind.del), isTrue);

      final ins = parseFileDiff(
        toolName: 'edit_file',
        rawInput: {
          'args': {'type': 'INSERT_BEFORE', 'oldText': 'shouldIgnore', 'newText': 'added'},
        },
        rawOutput: null,
        metaData: null,
      );
      expect(ins, isNotNull);
      expect(ins!.lines.every((l) => l.kind == DiffLineKind.add), isTrue);
    });

    test('超过 400 行标记为 oversize', () {
      final bigContent = List.generate(405, (i) => 'line $i').join('\n');
      final diff = parseFileDiff(
        toolName: 'write_file',
        rawInput: {'args': {'content': bigContent}},
        rawOutput: {'output': '{"plusLines":405,"minusLines":0}'},
        metaData: null,
      );
      expect(diff, isNotNull);
      expect(diff!.oversize, isTrue);
      expect(diff.lines, isEmpty);
      expect(diff.plusLines, 405);
    });
  });
}
