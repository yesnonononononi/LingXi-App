import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/utils/tool_call_card.dart';
import 'package:lingxi_app/utils/tool_display.dart';

void main() {
  group('tool_display', () {
    test('工具渲染名对齐 PC 端短名与 MCP 拆解', () {
      expect(resolveToolRenderName('execute_command'), '执行命令');
      expect(resolveToolRenderName('read_file'), '读取文件');
      expect(resolveToolRenderName('edit_file'), '编辑文件');
      expect(resolveToolRenderName('write_wiki'), '写入项目记忆');
      expect(resolveToolRenderName('mcp_github_get_issue'), 'get_issue');
    });

    test('canExpandToolRow 拦截 read_file 及未终结的编辑工具', () {
      expect(canExpandToolRow('read_file', 'completed'), isFalse);
      expect(canExpandToolRow('edit_file', 'in_progress'), isFalse);
      expect(canExpandToolRow('edit_file', 'completed'), isTrue);
      expect(canExpandToolRow('execute_command', 'in_progress'), isTrue);
    });

    test('deriveProcessViews 保证整组最多一段 sweep，且 live 展示最新一步', () {
      final steps = <ProcessTimelineStep>[
        const ThoughtProcessStep(id: 'thinking:1', text: '先看一下仓库目录', streaming: false),
        const ToolProcessStep(
          id: 'tool:c1',
          toolCall: ToolCallVO(
            id: 'c1',
            toolName: 'execute_command',
            status: 'completed',
            rawInput: {
              'args': {'command': 'git status', 'description': '查看仓库状态'},
            },
          ),
        ),
        const TextProcessStep(id: 'text:1', text: '准备读取文件', streaming: false),
        const ThoughtProcessStep(id: 'thinking:2', text: '正在检查 package.json 内容', streaming: true),
      ];

      final parts = buildProcessParts(steps);
      expect(parts.length, 3);
      expect((parts[0] as ProcessSegment).closed, isTrue);
      expect(parts[1], isA<ProcessTextPart>());
      expect((parts[2] as ProcessSegment).closed, isFalse);

      final views = deriveProcessViews(parts, ongoing: true);
      final seg1 = (views[0] as ProcessDerivedSegment).view;
      final seg2 = (views[2] as ProcessDerivedSegment).view;

      expect(seg1.mode, ProcessSegmentMode.summary);
      expect(seg1.sweep, isFalse);
      expect(seg1.headline.title, '执行命令');

      expect(seg2.mode, ProcessSegmentMode.live);
      expect(seg2.sweep, isTrue);
      expect(seg2.headline.title, '思考');
      expect(seg2.headline.previewKind, ProcessPreviewKind.text);
      expect(seg2.headline.preview, '正在检查 package.json 内容');

      // 结束后全部收口为 summary 且无任何扫光。
      final doneViews = deriveProcessViews(parts, ongoing: false);
      expect(
        doneViews.whereType<ProcessDerivedSegment>().every(
          (s) => s.view.mode == ProcessSegmentMode.summary && !s.view.sweep,
        ),
        isTrue,
      );
    });

    test('耗时与 token 计数格式化', () {
      expect(formatTurnDuration(null), '');
      expect(formatTurnDuration(450), '450ms');
      expect(formatTurnDuration(4250), '4.3s');
      expect(formatTurnDuration(75000), '1m 15s');
      expect(formatTokenCount(850), '850');
      expect(formatTokenCount(1540), '1.5k');
    });
  });
}
