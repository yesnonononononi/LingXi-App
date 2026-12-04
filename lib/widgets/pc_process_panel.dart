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
          onEnd: () {
            if (mounted && _wholeExpanded && _userWholeExpanded == true) {
              Scrollable.ensureVisible(
                context,
                alignment: 1.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              );
            }
          },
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
  final ScrollController _detailsScrollController = ScrollController();
  bool _expanded = false;
  bool _followingDetails = true;
  bool _showAwaitModel = false;
  Timer? _awaitTimer;
  String _lastDetailsSig = '';

  @override
  void initState() {
    super.initState();
    _lastDetailsSig = _detailsSignature(widget.view);
    _syncAwaitTimer();
  }

  @override
  void didUpdateWidget(_PcProcessSegmentRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.awaitModel != widget.awaitModel) {
      _syncAwaitTimer();
    }
    final nextSig = _detailsSignature(widget.view);
    if (_expanded && widget.isOngoing && _followingDetails && nextSig != _lastDetailsSig) {
      _scrollDetailsToBottom();
    }
    _lastDetailsSig = nextSig;
  }

  String _detailsSignature(ProcessSegmentView view) {
    final items = view.segment.items;
    if (items.isEmpty) return '0';
    final last = items.last;
    return switch (last) {
      ThoughtProcessStep() => '${items.length}:t:${last.text.length}:${last.streaming}',
      ToolProcessStep() =>
        '${items.length}:c:${last.toolCall.status}:${last.toolCall.rawOutput?.length ?? 0}',
      TextProcessStep() => '${items.length}:x:${last.text.length}:${last.streaming}',
    };
  }

  void _scrollDetailsToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _expanded && _followingDetails && _detailsScrollController.hasClients) {
        _detailsScrollController.jumpTo(_detailsScrollController.position.maxScrollExtent);
      }
    });
  }

  void _ensureVisibleAtBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_expanded) return;
      Scrollable.ensureVisible(
        context,
        alignment: 1.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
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
    _detailsScrollController.dispose();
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
          onTap: () {
            final next = !_expanded;
            setState(() {
              _expanded = next;
              if (next) _followingDetails = true;
            });
            if (next) {
              _scrollDetailsToBottom();
              _ensureVisibleAtBottom();
            }
          },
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
                          ? LayoutBuilder(
                              builder: (context, constraints) {
                                return SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  reverse: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                                    child: Text(
                                      headline.preview,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(fontSize: 12.5, color: colors.textFaint),
                                    ),
                                  ),
                                );
                              },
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
          onEnd: () {
            if (!mounted || !_expanded) return;
            if (_followingDetails) {
              _scrollDetailsToBottom();
            }
            _ensureVisibleAtBottom();
          },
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
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification is ScrollUpdateNotification &&
                            notification.dragDetails != null) {
                          final m = notification.metrics;
                          _followingDetails = (m.maxScrollExtent - m.pixels) <= 24;
                        }
                        return false;
                      },
                      child: SingleChildScrollView(
                        controller: _detailsScrollController,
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
                                    onUserToggle: () => _followingDetails = false,
                                  ),
                                ToolProcessStep() => _PcToolRow(
                                    key: ValueKey(view.segment.items[i].id),
                                    toolCall: (view.segment.items[i] as ToolProcessStep).toolCall,
                                    onUserToggle: () => _followingDetails = false,
                                  ),
                                TextProcessStep() => const SizedBox.shrink(),
                              },
                            ],
                          ],
                        ),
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
    this.onUserToggle,
  });

  final ThoughtProcessStep step;
  final bool isOngoing;
  final VoidCallback? onUserToggle;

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
    if (_expanded && widget.step.streaming) {
      _scheduleJumpToBottom();
    }
  }

  void _scheduleJumpToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _expanded && _following && _scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  void didUpdateWidget(_PcThoughtStep oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_expanded &&
        widget.step.streaming &&
        _following &&
        (widget.step.text != oldWidget.step.text || !oldWidget.step.streaming)) {
      _scheduleJumpToBottom();
    }
  }

  @override
  void dispose() {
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
          onTap: () {
            final next = !_expanded;
            setState(() {
              _userExpanded = next;
              if (next) _following = true;
            });
            widget.onUserToggle?.call();
            if (next && widget.step.streaming) {
              _scheduleJumpToBottom();
            }
          },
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
                  '深度思考',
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
              child: Stack(
                children: [
                  NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification is ScrollUpdateNotification &&
                          notification.dragDetails != null) {
                        final m = notification.metrics;
                        final atBottom = (m.maxScrollExtent - m.pixels) <= 24;
                        if (atBottom != _following) {
                          setState(() => _following = atBottom);
                        }
                      }
                      return false;
                    },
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
                  if (widget.step.streaming && !_following)
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: GestureDetector(
                        onTap: () {
                          setState(() => _following = true);
                          _scheduleJumpToBottom();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: colors.borderDefault),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.14),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Text(
                            '↓ 回到底部',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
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
    this.onUserToggle,
  });

  final ToolCallVO toolCall;
  final VoidCallback? onUserToggle;

  @override
  State<_PcToolRow> createState() => _PcToolRowState();
}

class _PcToolRowState extends State<_PcToolRow> {
  static const int _maxBodyChars = 8000;
  final GlobalKey<TooltipState> _headerTooltipKey = GlobalKey<TooltipState>();
  final GlobalKey<TooltipState> _detailTooltipKey = GlobalKey<TooltipState>();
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

    final isCommandTool = tc.toolName == 'execute_command';
    final cmdResult = isCommandTool
        ? parseCommandResult(
            rawOutput: tc.rawOutput,
            metaData: tc.metaData,
            unavailableReason: tc.unavailableReason,
            maxChars: _maxBodyChars,
          )
        : null;

    final fullTarget = cleanDisplayPath(meta.target);
    final isPathTool = isFilePathTool(tc.toolName) && fullTarget.isNotEmpty;
    final displayTarget = isPathTool ? extractLastSegment(fullTarget) : fullTarget;

    final inputText = isCommandTool ? '' : _clamp(_stringify(tc.rawInput));
    final outputText = isCommandTool ? '' : _clamp(_stringify(tc.rawOutput));
    final errorText = isCommandTool ? '' : _stringify(tc.unavailableReason);
    final copyPayload = isCommandTool ? (cmdResult?.stdout ?? '') : outputText;

    final iconColor = failed
        ? colors.danger
        : (colors.isDark ? colors.textPrimarySoft : colors.textMuted);

    final dotColor = switch (st) {
      'completed' => colors.success,
      'in_progress' || 'pending' => colors.warning,
      'failed' || 'rejected' || 'timed_out' || 'cancelled' => colors.danger,
      _ => colors.textFaint,
    };

    final detailLabel = isCommandTool
        ? (meta.command.isNotEmpty ? meta.command : meta.intention)
        : (isPathTool
            ? displayTarget
            : (meta.intention.isNotEmpty ? meta.intention : renderName));

    Widget headerTargetText = Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.isDark ? colors.borderSubtle : colors.borderDefault,
            width: 1,
          ),
        ),
      ),
      child: Text(
        displayTarget,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: lxMonoFontFamily,
          fontSize: 12.5,
          color: colors.textSecondary,
        ),
      ),
    );
    if (isPathTool) {
      headerTargetText = Tooltip(
        key: _headerTooltipKey,
        message: fullTarget,
        showDuration: const Duration(seconds: 3),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _headerTooltipKey.currentState?.ensureTooltipVisible(),
          child: headerTargetText,
        ),
      );
    }

    Widget detailTitleWidget = Text(
      cleanDisplayPath(detailLabel),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: lxMonoFontFamily,
        fontSize: 12,
        color: colors.isDark ? colors.textSecondary : colors.textPrimarySoft,
      ),
    );
    if (isPathTool) {
      detailTitleWidget = Tooltip(
        key: _detailTooltipKey,
        message: fullTarget,
        showDuration: const Duration(seconds: 3),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _detailTooltipKey.currentState?.ensureTooltipVisible(),
          child: detailTitleWidget,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: expandable
              ? () {
                  final next = !_expanded;
                  setState(() => _expanded = next);
                  widget.onUserToggle?.call();
                  if (next) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || !_expanded) return;
                      Scrollable.ensureVisible(
                        context,
                        alignment: 1.0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
                      );
                    });
                  }
                }
              : null,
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
                      child: headerTargetText,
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
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: detailTitleWidget,
                        ),
                      ),
                      if (copyPayload.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _copyOutput(copyPayload),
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
                    child: cmdResult != null
                        ? _CommandResultBody(result: cmdResult)
                        : ToolDetailBody(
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

/// 终端工具纯结果视图（对齐 PC `CommandOutputResult.vue`：隐藏入参/外层 JSON，仅显示退出码/截断/输出）。
class _CommandResultBody extends StatelessWidget {
  const _CommandResultBody({required this.result});

  final CommandResultView result;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (result.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectionArea(
                child: Text(
                  result.error,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: lxMonoFontFamily,
                    fontSize: 12,
                    color: colors.danger,
                  ),
                ),
              ),
            ),
          ),
        if (result.isBackground) ...[
          SelectableText(
            '已转入后台执行 · 任务 ID ${result.taskId}',
            style: TextStyle(
              fontFamily: lxMonoFontFamily,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          if (result.backgroundMessage.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              result.backgroundMessage,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted),
            ),
          ],
        ] else ...[
          if (result.exitCode != null || result.truncated)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  if (result.exitCode != null)
                    Text(
                      '退出码 ${result.exitCode}',
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: result.exitCode == 0 ? colors.textMuted : colors.danger,
                      ),
                    ),
                  if (result.exitCode != null && result.truncated) const SizedBox(width: 8),
                  if (result.truncated)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: colors.warning.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      child: Text(
                        '截断',
                        style: TextStyle(
                          fontSize: 11,
                          color: colors.warning,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (result.stdout.isNotEmpty)
            Flexible(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return SingleChildScrollView(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minWidth: constraints.maxWidth),
                          child: SelectionArea(
                            child: Text(
                              result.stdout,
                              softWrap: false,
                              style: TextStyle(
                                fontFamily: lxMonoFontFamily,
                                fontSize: 12,
                                height: 1.48,
                                color: colors.textPrimarySoft,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            )
          else if (result.error.isEmpty)
            Text(
              '(暂无输出)',
              style: TextStyle(
                fontFamily: lxMonoFontFamily,
                fontSize: 12,
                color: colors.textFaint,
              ),
            ),
        ],
      ],
    );
  }
}
