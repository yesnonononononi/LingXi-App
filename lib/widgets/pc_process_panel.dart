import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_call_card.dart';
import '../utils/tool_diff.dart';
import '../utils/tool_display.dart';
import '../utils/tool_meta.dart';
import 'lx_markdown.dart';
import 'lx_sweep_text.dart';
import 'tool_call_row.dart';

/// PC 端过程区协调组件（1:1 对齐 `ChatMessageItem.vue` 过程外框 +
/// `ChatProcessSegment.vue` + `ProcessDetails.vue` + `ThoughtStepRenderer.vue` + `ToolCallRenderer.vue`）。
class PcProcessPanel extends StatefulWidget {
  const PcProcessPanel({
    super.key,
    required this.steps,
    required this.hasBody,
    required this.isOngoing,
    required this.isTerminal,
    this.resolveImageUrl,
  });

  final List<ProcessTimelineStep> steps;
  final bool hasBody;
  final bool isOngoing;
  final bool isTerminal;
  final String Function(String src)? resolveImageUrl;

  @override
  State<PcProcessPanel> createState() => _PcProcessPanelState();
}

class _PcProcessPanelState extends State<PcProcessPanel> {
  bool? _userWholeExpanded;

  bool get _showWholeToggle => widget.hasBody || widget.isTerminal;

  bool get _wholeExpanded => !_showWholeToggle || (_userWholeExpanded ?? widget.isOngoing);

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final parts = buildProcessParts(widget.steps);
    final views = deriveProcessViews(parts, ongoing: widget.isOngoing);

    // 判定等待模型空窗落在最后一段 live 且无在跑步骤的段上。
    var awaitSegmentIndex = -1;
    if (widget.isOngoing && !widget.hasBody) {
      for (var i = views.length - 1; i >= 0; i--) {
        final v = views[i];
        if (v is ProcessDerivedSegment) {
          if (v.view.mode == ProcessSegmentMode.live &&
              v.view.runningCount == 0 &&
              v.view.pendingCount == 0) {
            awaitSegmentIndex = i;
          }
          break;
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_showWholeToggle)
          GestureDetector(
            onTap: () => setState(() => _userWholeExpanded = !_wholeExpanded),
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: _wholeExpanded ? 0.25 : 0.0,
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '执行过程',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimarySoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _wholeExpanded
              ? Padding(
                  padding: EdgeInsets.only(top: _showWholeToggle ? 4 : 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < views.length; i++)
                        switch (views[i]) {
                          ProcessDerivedText(:final part) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: LxMarkdownBody(
                                key: ValueKey('ptext:${part.id}'),
                                data: part.step.text,
                                resolveImageUrl: widget.resolveImageUrl,
                                streaming: part.step.streaming && widget.isOngoing,
                              ),
                            ),
                          ProcessDerivedSegment(:final view) => _PcProcessSegmentRow(
                              key: ValueKey(view.segment.id),
                              view: view,
                              awaitModel: i == awaitSegmentIndex,
                              isOngoing: widget.isOngoing,
                            ),
                        },
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// PC 端无边框单行过程段折叠项（`ChatProcessSegment.vue`）。
class _PcProcessSegmentRow extends StatefulWidget {
  const _PcProcessSegmentRow({
    super.key,
    required this.view,
    required this.awaitModel,
    required this.isOngoing,
  });

  final ProcessSegmentView view;
  final bool awaitModel;
  final bool isOngoing;

  @override
  State<_PcProcessSegmentRow> createState() => _PcProcessSegmentRowState();
}

class _PcProcessSegmentRowState extends State<_PcProcessSegmentRow> {
  bool _expanded = false;
  bool _showAwaitModel = false;
  Timer? _awaitTimer;

  @override
  void initState() {
    super.initState();
    _syncAwaitTimer();
  }

  @override
  void didUpdateWidget(_PcProcessSegmentRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.awaitModel != widget.awaitModel) {
      _syncAwaitTimer();
    }
  }

  void _syncAwaitTimer() {
    _awaitTimer?.cancel();
    _awaitTimer = null;
    if (!widget.awaitModel) {
      if (_showAwaitModel) setState(() => _showAwaitModel = false);
      return;
    }
    // 对齐 PC `--lx-await-model-delay: 800ms`，过滤极短步间空窗避免标题闪烁。
    _awaitTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted && widget.awaitModel) {
        setState(() => _showAwaitModel = true);
      }
    });
  }

  @override
  void dispose() {
    _awaitTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final view = widget.view;
    final headline = view.headline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 15,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(width: 6),
                if (_showAwaitModel)
                  Expanded(
                    child: LxSweepText(
                      '正在等待模型响应',
                      active: true,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colors.textSecondary,
                      ),
                    ),
                  )
                else ...[
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.56,
                    ),
                    child: LxSweepText(
                      headline.title,
                      active: view.sweep,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                  if (headline.preview.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: headline.previewKind == ProcessPreviewKind.text
                          ? ClipRect(
                              child: Align(
                                alignment: Alignment.centerRight,
                                widthFactor: 1.0,
                                child: Text(
                                  headline.preview,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.clip,
                                  style: TextStyle(fontSize: 12.5, color: colors.textFaint),
                                ),
                              ),
                            )
                          : Text(
                              headline.preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: colors.textFaint),
                            ),
                    ),
                  ] else
                    const Spacer(),
                  if (headline.status.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      headline.status,
                      style: TextStyle(fontSize: 12, color: colors.warning),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Container(
                  margin: const EdgeInsets.only(top: 2, bottom: 8, left: 6),
                  padding: const EdgeInsets.only(left: 12, right: 2),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: colors.isDark ? colors.borderSubtle : colors.borderDefault,
                        width: 1,
                      ),
                    ),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 380),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < view.segment.items.length; i++) ...[
                            if (i > 0) const SizedBox(height: 6),
                            switch (view.segment.items[i]) {
                              ThoughtProcessStep() => _PcThoughtStep(
                                  key: ValueKey(view.segment.items[i].id),
                                  step: view.segment.items[i] as ThoughtProcessStep,
                                  isOngoing: widget.isOngoing,
                                ),
                              ToolProcessStep() => _PcToolRow(
                                  key: ValueKey(view.segment.items[i].id),
                                  toolCall: (view.segment.items[i] as ToolProcessStep).toolCall,
                                ),
                              TextProcessStep() => const SizedBox.shrink(),
                            },
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// PC 端思考步骤（`ThoughtStepRenderer.vue`）：无底色左 3px 竖线引用 + 流式贴底框。
class _PcThoughtStep extends StatefulWidget {
  const _PcThoughtStep({
    super.key,
    required this.step,
    required this.isOngoing,
  });

  final ThoughtProcessStep step;
  final bool isOngoing;

  @override
  State<_PcThoughtStep> createState() => _PcThoughtStepState();
}

class _PcThoughtStepState extends State<_PcThoughtStep> {
  final ScrollController _scrollController = ScrollController();
  bool? _userExpanded;
  bool _following = true;

  bool get _expanded => _userExpanded ?? (widget.step.streaming && widget.isOngoing);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final atBottom = (pos.maxScrollExtent - pos.pixels) <= 24;
    if (atBottom != _following) {
      setState(() => _following = atBottom);
    }
  }

  @override
  void didUpdateWidget(_PcThoughtStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expanded && widget.step.streaming && _following && widget.step.text != oldWidget.step.text) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final animating = widget.step.streaming && widget.isOngoing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(() => _userExpanded = !_expanded),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 13,
                    color: colors.isDark ? colors.textTertiary : colors.textMuted,
                  ),
                ),
                const SizedBox(width: 6),
                LxSweepText(
                  animating ? '深度思考' : '深度思考',
                  active: animating,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
                const Spacer(),
                Text(
                  '${widget.step.text.trim().length} 字',
                  style: TextStyle(fontSize: 11.5, color: colors.textFaint),
                ),
              ],
            ),
          ),
        ),
        if (_expanded && widget.step.text.trim().isNotEmpty)
          Container(
            margin: const EdgeInsets.only(left: 4, top: 6, bottom: 4),
            padding: const EdgeInsets.only(left: 14, right: 6),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: colors.isDark ? colors.borderStrong : colors.borderDefault,
                  width: 3,
                ),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                controller: _scrollController,
                child: LxMarkdownBody(
                  data: widget.step.text,
                  baseFontSize: 13.5,
                  baseLineHeight: 1.75,
                  baseColor: colors.textMuted,
                  streaming: animating,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// PC 端普通工具行（`ToolCallRenderer.vue`）：
/// 头部单行无底色、箭头列恒定占位、类型图标 + 短名 + 虚线下划线目标/意图 + diff 统计；
/// 仅在点击展开后渲染圆角详情卡。
class _PcToolRow extends StatefulWidget {
  const _PcToolRow({
    super.key,
    required this.toolCall,
  });

  final ToolCallVO toolCall;

  @override
  State<_PcToolRow> createState() => _PcToolRowState();
}

class _PcToolRowState extends State<_PcToolRow> {
  static const int _maxBodyChars = 8000;
  bool _expanded = false;
  bool _copied = false;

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

  IconData _categoryIcon(ToolCategoryKind kind) {
    return switch (kind) {
      ToolCategoryKind.fileSearch => Icons.manage_search_rounded,
      ToolCategoryKind.fileDelete => Icons.delete_outline_rounded,
      ToolCategoryKind.fileWrite => Icons.note_add_outlined,
      ToolCategoryKind.fileEdit => Icons.edit_outlined,
      ToolCategoryKind.fileDoc => Icons.description_outlined,
      ToolCategoryKind.imageRead => Icons.image_outlined,
      ToolCategoryKind.imageGenerate => Icons.auto_awesome_outlined,
      ToolCategoryKind.skill => Icons.extension_outlined,
      ToolCategoryKind.memoryRead => Icons.psychology_outlined,
      ToolCategoryKind.mail => Icons.mail_outline_rounded,
      ToolCategoryKind.checklist => Icons.checklist_rounded,
      ToolCategoryKind.plan => Icons.event_note_outlined,
      ToolCategoryKind.schedule => Icons.schedule_rounded,
      ToolCategoryKind.choice => Icons.help_outline_rounded,
      ToolCategoryKind.subAgent => Icons.person_add_alt_1_outlined,
      ToolCategoryKind.peek => Icons.visibility_outlined,
      ToolCategoryKind.terminate => Icons.stop_circle_outlined,
      ToolCategoryKind.compact => Icons.compress_rounded,
      ToolCategoryKind.command => Icons.terminal_rounded,
      ToolCategoryKind.manageCommand => Icons.hourglass_bottom_rounded,
      ToolCategoryKind.mcpCall => Icons.electrical_services_rounded,
      ToolCategoryKind.other => Icons.build_outlined,
    };
  }

  Future<void> _copyOutput(String text) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final tc = widget.toolCall;
    final st = (tc.status ?? '').toLowerCase();
    final loading = st == 'in_progress';
    final failed = st == 'failed' || st == 'rejected' || st == 'timed_out' || st == 'cancelled';
    final pending = st == 'pending';

    final expandable = canExpandToolRow(tc.toolName, tc.status);
    final renderName = resolveToolRenderName(tc.toolName);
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

    final iconColor = failed
        ? colors.danger
        : (colors.isDark ? colors.textPrimarySoft : colors.textMuted);

    final dotColor = switch (st) {
      'completed' => colors.success,
      'in_progress' || 'pending' => colors.warning,
      'failed' || 'rejected' || 'timed_out' || 'cancelled' => colors.danger,
      _ => colors.textFaint,
    };

    final detailLabel = tc.toolName == 'execute_command'
        ? (meta.command.isNotEmpty ? meta.command : meta.intention)
        : (meta.intention.isNotEmpty ? meta.intention : renderName);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: expandable ? () => setState(() => _expanded = !_expanded) : null,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                // 箭头列恒定占位：读文件不可展开时也保留相同宽，确保图标垂直对齐。
                SizedBox(
                  width: 16,
                  height: 18,
                  child: expandable
                      ? AnimatedRotation(
                          turns: _expanded ? 0.25 : 0.0,
                          duration: const Duration(milliseconds: 160),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 14,
                            color: colors.isDark ? colors.textTertiary : colors.textMuted,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 4),
                SizedBox(
                  width: 16,
                  height: 16,
                  child: Center(
                    child: loading
                        ? SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.7,
                              color: colors.textMuted,
                            ),
                          )
                        : Icon(
                            _categoryIcon(resolveToolCategoryKind(tc.toolName)),
                            size: 14.5,
                            color: pending ? colors.warning : iconColor,
                          ),
                  ),
                ),
                const SizedBox(width: 6),
                if (meta.target.isNotEmpty) ...[
                  Text(
                    renderName.isNotEmpty ? renderName : (tc.toolName ?? '工具'),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: colors.isDark ? FontWeight.w500 : FontWeight.w400,
                      color: colors.isDark ? colors.textPrimarySoft : colors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: colors.isDark ? colors.borderSubtle : colors.borderDefault,
                              width: 1,
                            ),
                          ),
                        ),
                        child: Text(
                          cleanDisplayPath(meta.target),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: lxMonoFontFamily,
                            fontSize: 12.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else
                  Expanded(
                    child: Text(
                      cleanDisplayPath(meta.intention.isNotEmpty ? meta.intention : renderName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: colors.isDark ? colors.textPrimarySoft : colors.textSecondary,
                      ),
                    ),
                  ),
                if (hasStat) ...[
                  const SizedBox(width: 6),
                  if (plusLines > 0)
                    Text(
                      '+$plusLines',
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11.5,
                        color: colors.diffAddInk,
                      ),
                    ),
                  if (plusLines > 0 && minusLines > 0) const SizedBox(width: 4),
                  if (minusLines > 0)
                    Text(
                      '-$minusLines',
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11.5,
                        color: colors.diffDelInk,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        if (expandable && _expanded)
          Container(
            margin: const EdgeInsets.only(top: 6, bottom: 4),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.borderSubtle),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: colors.borderSubtle)),
                  ),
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
                          cleanDisplayPath(detailLabel),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: lxMonoFontFamily,
                            fontSize: 12,
                            color: colors.isDark ? colors.textSecondary : colors.textPrimarySoft,
                          ),
                        ),
                      ),
                      if (outputText.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _copyOutput(outputText),
                          child: Text(
                            _copied ? '已复制' : '复制',
                            style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ToolDetailBody(
                      diff: diff,
                      inputText: inputText,
                      outputText: outputText,
                      errorText: errorText,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
