import 'package:material_ui/material_ui.dart';
import '../api/agent_api.dart';
import '../api/http_client.dart';
import '../api/tool_call_api.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_call_card.dart';
import 'lx_markdown.dart';

/// 审批卡片（PLAN / COMMAND / FILE_WRITE / UNAVAILABLE）。
///
/// 待决卡片常展开，已决卡片默认折叠为单行摘要，点击头部可展开回看。
class ApprovalCard extends StatefulWidget {
  const ApprovalCard({
    super.key,
    required this.card,
    required this.toolCallApi,
    this.sessionId,
    this.resolveImageUrl,
    required this.onDecided,
  });

  final PromptCard card;
  final ToolCallApi toolCallApi;
  final String? sessionId;
  final String Function(String src)? resolveImageUrl;
  final VoidCallback onDecided;

  @override
  State<ApprovalCard> createState() => _ApprovalCardState();
}

class _ApprovalCardState extends State<ApprovalCard> {
  bool _submitting = false;
  bool _expanded = false;

  bool get _canApprove => canDecide(widget.card, 'APPROVE');
  bool get _canReject => canDecide(widget.card, 'REJECT');
  bool get _foldable => !_canApprove && !_canReject;
  bool get _collapsed => _foldable && !_expanded;

  Future<void> _decide(DecisionAction action) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.toolCallApi.submitDecision(
        ToolCallDecisionCommand(
          conversationId: widget.card.conversationId ?? widget.sessionId,
          toolCallId: widget.card.toolCallId,
          commandId: newCommandId(),
          expectedVersion: int.tryParse(widget.card.version ?? ''),
          action: action,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(action == DecisionAction.approve ? '已批准' : '已拒绝')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(describeError(error))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
      widget.onDecided();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final card = widget.card;
    final state = resolveApprovalState(normalizeOutcome(card.outcome), card.pending);

    final (stateText, stateColor, stateBg) = switch (state) {
      ApprovalDisplayState.approved => ('已批准', colors.success, colors.successSoft),
      ApprovalDisplayState.rejected => ('已拒绝', colors.danger, colors.dangerSoft),
      ApprovalDisplayState.answered => ('已作答', colors.success, colors.successSoft),
      ApprovalDisplayState.unknown => ('状态未知', colors.textMuted, colors.surfaceSunken),
      null => ('待处理', colors.warning, colors.warningSoft),
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: _foldable ? () => setState(() => _expanded = !_expanded) : null,
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Text(
                  card.kind.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.accent,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: stateBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    stateText,
                    style: TextStyle(fontSize: 11.5, color: stateColor),
                  ),
                ),
                if (_foldable) ...[
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                    size: 16,
                    color: colors.textMuted,
                  ),
                ],
              ],
            ),
          ),
          if (_collapsed) ...[
            const SizedBox(height: 6),
            Text(
              card.title.isNotEmpty
                  ? card.title
                  : (card.intention ?? card.path ?? card.command ?? '（无标题）'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted),
            ),
          ] else ...[
            const SizedBox(height: 10),
            if (card.title.isNotEmpty) ...[
              Text(
                card.title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (card.kind == CardKind.command && (card.command?.isNotEmpty ?? false))
              _CodeSummaryBox(meta: card.workDir, body: card.command!)
            else if (card.kind == CardKind.fileWrite && (card.path?.isNotEmpty ?? false))
              _CodeSummaryBox(body: card.path!)
            else if (card.kind == CardKind.plan && card.content.isNotEmpty)
              LxMarkdownBody(
                data: card.content,
                baseFontSize: 13.5,
                resolveImageUrl: widget.resolveImageUrl,
              ),
            if (card.intention?.isNotEmpty ?? false) ...[
              const SizedBox(height: 8),
              Text(
                card.intention!,
                style: TextStyle(fontSize: 12.5, color: colors.textMuted),
              ),
            ],
            if (card.unavailable) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  card.unavailableReason ?? '该卡片当前不可用',
                  style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                ),
              ),
            ] else if (_canApprove || _canReject) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (_canReject)
                    OutlinedButton(
                      onPressed: _submitting ? null : () => _decide(DecisionAction.reject),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textSecondary,
                        side: BorderSide(color: colors.borderDefault),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        minimumSize: const Size(0, 34),
                      ),
                      child: const Text('拒绝', style: TextStyle(fontSize: 13)),
                    ),
                  if (_canReject && _canApprove) const SizedBox(width: 10),
                  if (_canApprove)
                    FilledButton(
                      onPressed: _submitting ? null : () => _decide(DecisionAction.approve),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.accent,
                        foregroundColor: colors.textOnAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        minimumSize: const Size(0, 34),
                      ),
                      child: Text(
                        _submitting ? '提交中…' : '批准',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                      ),
                    ),
                ],
              ),
            ] else if (card.pending) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '这张卡片没有可执行的动作，可能存在数据残留',
                  style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _CodeSummaryBox extends StatelessWidget {
  const _CodeSummaryBox({this.meta, required this.body});

  final String? meta;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (meta != null && meta!.isNotEmpty) ...[
            Text(
              meta!,
              style: TextStyle(fontSize: 11.5, color: colors.textMuted),
            ),
            const SizedBox(height: 4),
          ],
          SelectionArea(
            child: Text(
              body,
              style: TextStyle(
                fontFamily: lxMonoFontFamily,
                fontSize: 12.5,
                height: 1.45,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
