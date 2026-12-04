import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_call_card.dart';
import '../utils/tool_diff.dart';
import '../utils/tool_meta.dart';

/// PC 风格工具调用折叠行：状态圆点 + 标题 + diff 统计 + 意图副行 + 展开详情。
class ToolCallRow extends StatefulWidget {
  const ToolCallRow({
    super.key,
    required this.toolCall,
  });

  final ToolCallVO toolCall;

  @override
  State<ToolCallRow> createState() => _ToolCallRowState();
}

class _ToolCallRowState extends State<ToolCallRow> {
  static const int _maxBodyChars = 8000;
  bool _expanded = false;

  String _stringify(Object? value) {
    if (value == null) return '';
    if (value is String) return value;
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return value.toString();
    }
  }

  String _clamp(String raw) {
    if (raw.length <= _maxBodyChars) return raw;
    return '${raw.substring(0, _maxBodyChars)}\n…（已截断）';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final tc = widget.toolCall;
    final title = (tc.title?.isNotEmpty == true)
        ? tc.title!
        : ((tc.toolName?.isNotEmpty == true) ? tc.toolName! : '工具调用');

    final dotColor = switch ((tc.status ?? '').toLowerCase()) {
      'completed' => colors.success,
      'in_progress' => colors.accent,
      'pending' => colors.warning,
      'failed' || 'rejected' || 'timed_out' || 'cancelled' => colors.danger,
      _ => colors.textMuted,
    };

    final meta = resolveToolMeta(tc.rawInput);
    final diff = parseFileDiff(
      toolName: tc.toolName,
      rawInput: tc.rawInput,
      rawOutput: tc.rawOutput,
      metaData: tc.metaData,
    );

    final plusLines = diff?.plusLines ?? 0;
    final minusLines = diff?.minusLines ?? 0;
    final hasStat = diff != null && (plusLines > 0 || minusLines > 0);

    final inputText = _clamp(_stringify(tc.rawInput));
    final outputText = _clamp(_stringify(tc.rawOutput));
    final errorText = _stringify(tc.unavailableReason);
    final hasDetail = diff != null || inputText.isNotEmpty || outputText.isNotEmpty || errorText.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: hasDetail ? () => setState(() => _expanded = !_expanded) : null,
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasStat) ...[
                  const SizedBox(width: 6),
                  if (plusLines > 0)
                    Text(
                      '+$plusLines',
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11,
                        color: colors.diffAddInk,
                      ),
                    ),
                  if (plusLines > 0 && minusLines > 0) const SizedBox(width: 4),
                  if (minusLines > 0)
                    Text(
                      '-$minusLines',
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11,
                        color: colors.diffDelInk,
                      ),
                    ),
                ],
                if (hasDetail) ...[
                  const SizedBox(width: 8),
                  Text(
                    _expanded ? '收起' : '展开',
                    style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                  ),
                ],
              ],
            ),
          ),
          if (meta.intention.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 15),
              child: Text(
                meta.intention,
                style: TextStyle(fontSize: 12, height: 1.45, color: colors.textMuted),
                maxLines: _expanded ? null : 2,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
            ),
          ],
          if (_expanded && hasDetail) ...[
            const SizedBox(height: 8),
            Divider(height: 1, thickness: 1, color: colors.borderSubtle),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ToolDetailBody(
                diff: diff,
                inputText: inputText,
                outputText: outputText,
                errorText: errorText,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 复用的工具详情内容区：展示行级 diff、入参、输出与错误信息。
class ToolDetailBody extends StatelessWidget {
  const ToolDetailBody({
    super.key,
    required this.diff,
    required this.inputText,
    required this.outputText,
    required this.errorText,
  });

  final FileDiff? diff;
  final String inputText;
  final String outputText;
  final String errorText;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (diff != null) ...[
            Text('改动', style: TextStyle(fontSize: 11, color: colors.textMuted)),
            const SizedBox(height: 4),
            if (diff!.oversize)
              Text(
                '改动过大，已省略逐行内容',
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              )
            else
              _DiffBlock(lines: diff!.lines),
            const SizedBox(height: 8),
          ],
          if (inputText.isNotEmpty) _DetailSection(label: '入参', body: inputText),
          if (outputText.isNotEmpty) _DetailSection(label: '输出', body: outputText),
          if (errorText.isNotEmpty)
            _DetailSection(label: '错误', body: errorText, isError: true),
        ],
      ),
    );
  }
}

class _DiffBlock extends StatelessWidget {
  const _DiffBlock({required this.lines});

  final List<DiffLine> lines;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Container(
      decoration: BoxDecoration(
        color: colors.codeBlockBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final line in lines)
                      Container(
                        color: switch (line.kind) {
                          DiffLineKind.add => colors.diffAddBg,
                          DiffLineKind.del => colors.diffDelBg,
                          DiffLineKind.context => Colors.transparent,
                        },
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 30,
                              child: Text(
                                line.lineNumber?.toString() ?? '',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontFamily: lxMonoFontFamily,
                                  fontSize: 11,
                                  height: 1.5,
                                  color: colors.textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 12,
                              child: Text(
                                switch (line.kind) {
                                  DiffLineKind.add => '+',
                                  DiffLineKind.del => '-',
                                  DiffLineKind.context => ' ',
                                },
                                style: TextStyle(
                                  fontFamily: lxMonoFontFamily,
                                  fontSize: 11,
                                  height: 1.5,
                                  color: switch (line.kind) {
                                    DiffLineKind.add => colors.diffAddInk,
                                    DiffLineKind.del => colors.diffDelInk,
                                    DiffLineKind.context => colors.textMuted,
                                  },
                                ),
                              ),
                            ),
                            Text(
                              line.text,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: lxMonoFontFamily,
                                fontSize: 11.5,
                                height: 1.5,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({
    required this.label,
    required this.body,
    this.isError = false,
  });

  final String label;
  final String body;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: colors.textMuted)),
          const SizedBox(height: 3),
          LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: constraints.maxWidth),
                  child: SelectionArea(
                    child: Text(
                      body,
                      softWrap: false,
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11.5,
                        height: 1.45,
                        color: isError ? colors.danger : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
