import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../api/tool_call_api.dart';
import '../state/chat_turn_store.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_display.dart';
import 'card_deck.dart';
import 'lx_markdown.dart';
import 'lx_sweep_text.dart';
import 'message_bubble.dart';
import 'pc_process_panel.dart';

/// PC 端助手回答组视图（对齐 `ChatMessageItem.vue` 助手区 + `MessageActionsBar.vue`）：
/// 1. 过程折叠面板 / 流式阶段直接铺开（无外框，贴近 PC 桌面观感）；
/// 2. 审批/多选交互卡片叠卡（放在过程区外）；
/// 3. 正文 Markdown（流式尾部片段 `0.2 -> 1.0` 渐显，代码块右上悬浮胶囊）；
/// 4. 终态底部操作与状态栏（复制 · 状态点/文案 · 用量 · 用时 · 时间）。
class AssistantTurnView extends StatefulWidget {
  const AssistantTurnView({
    super.key,
    required this.turn,
    required this.sessionId,
    required this.toolCallApi,
    required this.resolveImageUrl,
    required this.onCardDecided,
  });

  final AssistantTurnRenderItem turn;
  final String sessionId;
  final ToolCallApi toolCallApi;
  final String Function(String src) resolveImageUrl;
  final VoidCallback onCardDecided;

  @override
  State<AssistantTurnView> createState() => _AssistantTurnViewState();
}

class _AssistantTurnViewState extends State<AssistantTurnView> {
  bool _copied = false;

  Future<void> _copyBody() async {
    final text = widget.turn.bodyText;
    if (text.trim().isEmpty) return;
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
    final turn = widget.turn;
    final hasBody = turn.bodyText.trim().isNotEmpty || turn.bodyImageUrls.isNotEmpty;
    final resolvedImages = turn.bodyImageUrls.map(widget.resolveImageUrl).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (turn.processSteps.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PcProcessPanel(
                steps: turn.processSteps,
                hasBody: hasBody,
                isOngoing: turn.isRunning,
                isTerminal: turn.isTerminal,
                resolveImageUrl: widget.resolveImageUrl,
              ),
            )
          else if (turn.isRunning && !hasBody)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: LxSweepText(
                '思考中…',
                active: true,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: colors.textMuted,
                ),
              ),
            ),

          for (var i = 0; i < turn.promptDecks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: CardDeck(
                key: ValueKey('${turn.key}:deck:$i'),
                cards: turn.promptDecks[i],
                toolCallApi: widget.toolCallApi,
                sessionId: widget.sessionId,
                resolveImageUrl: widget.resolveImageUrl,
                onDecided: widget.onCardDecided,
              ),
            ),

          if (resolvedImages.isNotEmpty) ...[
            MessageImageGrid(urls: resolvedImages),
            if (turn.bodyText.trim().isNotEmpty) const SizedBox(height: 10),
          ],

          if (turn.bodyText.trim().isNotEmpty)
            LxMarkdownBody(
              data: turn.bodyText,
              resolveImageUrl: widget.resolveImageUrl,
              streaming: turn.bodyStreaming,
            ),

          if (turn.status == 'FAILED' &&
              turn.errorNotice != null &&
              turn.errorNotice!.trim().isNotEmpty &&
              !hasBody)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.dangerSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.dangerBorder),
              ),
              child: Text(
                turn.errorNotice!,
                style: TextStyle(fontSize: 12.5, color: colors.danger),
              ),
            ),

          if (turn.isTerminal)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _PcMessageActionsBar(
                turn: turn,
                copied: _copied,
                onCopy: turn.bodyText.trim().isNotEmpty ? _copyBody : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// PC 端回答底栏（对齐 `MessageActionsBar.vue`）：复制 · 状态点/文案 · 用量 · 用时 · 时间。
class _PcMessageActionsBar extends StatelessWidget {
  const _PcMessageActionsBar({
    required this.turn,
    required this.copied,
    required this.onCopy,
  });

  final AssistantTurnRenderItem turn;
  final bool copied;
  final VoidCallback? onCopy;

  String _formatClock(int? millis, Object? completedAt) {
    DateTime? dt;
    if (completedAt != null) {
      dt = completedAt is num
          ? DateTime.fromMillisecondsSinceEpoch(completedAt.toInt())
          : DateTime.tryParse(completedAt.toString())?.toLocal();
    }
    dt ??= (millis != null && millis > 0)
        ? DateTime.fromMillisecondsSinceEpoch(millis)
        : null;
    if (dt == null) return '';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final meta = turn.turnMeta;
    final statusUpper = turn.status.toUpperCase();
    final isFailed = statusUpper == 'FAILED';
    final isCancelled = statusUpper == 'CANCELLED';

    final statusDotColor = isFailed
        ? colors.danger
        : (isCancelled ? colors.textFaint : colors.textTertiary);
    final statusLabel = isFailed ? '执行失败' : (isCancelled ? '已取消' : '已完成');
    final tokenText = formatTokenCount(meta?.totalTokens);
    final durationText = formatTurnDuration(meta?.elapsedMs);
    final clock = _formatClock(turn.startedAtMillis, meta?.completedAt ?? meta?.startedAt);

    final metaStyle = TextStyle(fontSize: 12, color: colors.textMuted);

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 4,
      children: [
        if (onCopy != null)
          GestureDetector(
            onTap: onCopy,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 13.5,
                    color: copied ? colors.success : colors.textMuted,
                  ),
                  if (copied) ...[
                    const SizedBox(width: 3),
                    Text('已复制', style: TextStyle(fontSize: 11.5, color: colors.success)),
                  ],
                ],
              ),
            ),
          ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: statusDotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              statusLabel,
              style: isFailed ? metaStyle.copyWith(color: colors.danger) : metaStyle,
            ),
          ],
        ),
        if (tokenText.isNotEmpty)
          Text('用量 $tokenText', style: metaStyle),
        if (durationText.isNotEmpty)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule_rounded, size: 12.5, color: colors.textMuted),
              const SizedBox(width: 3),
              Text('用时 $durationText', style: metaStyle),
            ],
          ),
        if (clock.isNotEmpty)
          Text(clock, style: TextStyle(fontSize: 12, color: colors.textFaint)),
      ],
    );
  }
}
