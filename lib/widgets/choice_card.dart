import 'package:material_ui/material_ui.dart';
import '../api/agent_api.dart';
import '../api/http_client.dart';
import '../api/tool_call_api.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_call_card.dart';
import 'lx_markdown.dart';

/// 选择项问答卡片。
///
/// 遵守「后一次操作优先」：选中预设选项清空手输，开始手输取消选项；
/// 卡片版本变更时清掉本地残留输入。
class ChoiceCard extends StatefulWidget {
  const ChoiceCard({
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
  State<ChoiceCard> createState() => _ChoiceCardState();
}

class _ChoiceCardState extends State<ChoiceCard> {
  final TextEditingController _freeController = TextEditingController();
  int _selectedIndex = -1;
  bool _submitting = false;
  bool _expanded = false;

  bool get _canAnswer => canDecide(widget.card, 'ANSWER');
  bool get _foldable => !_canAnswer;
  bool get _collapsed => _foldable && !_expanded;
  List<String> get _options => widget.card.options ?? const [];

  String get _answerText {
    if (_selectedIndex >= 0 && _selectedIndex < _options.length) {
      return _options[_selectedIndex];
    }
    return _freeController.text.trim();
  }

  @override
  void didUpdateWidget(covariant ChoiceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.card.version != widget.card.version ||
        oldWidget.card.toolCallId != widget.card.toolCallId) {
      _selectedIndex = -1;
      _freeController.clear();
    }
  }

  @override
  void dispose() {
    _freeController.dispose();
    super.dispose();
  }

  void _pickOption(int index) {
    setState(() {
      _selectedIndex = index;
      _freeController.clear();
    });
  }

  void _onFreeTextChanged(String value) {
    setState(() {
      if (value.trim().isNotEmpty && _selectedIndex >= 0) {
        _selectedIndex = -1;
      }
    });
  }

  Future<void> _submit() async {
    final text = _answerText;
    if (text.isEmpty || _submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.toolCallApi.submitDecision(
        ToolCallDecisionCommand(
          conversationId: widget.card.conversationId ?? widget.sessionId,
          toolCallId: widget.card.toolCallId,
          commandId: newCommandId(),
          expectedVersion: int.tryParse(widget.card.version ?? ''),
          action: DecisionAction.answer,
          text: text,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已提交答复')),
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
      ApprovalDisplayState.answered => ('已作答', colors.success, colors.successSoft),
      ApprovalDisplayState.approved => ('已提交', colors.success, colors.successSoft),
      ApprovalDisplayState.rejected => ('已取消', colors.danger, colors.dangerSoft),
      ApprovalDisplayState.unknown => ('状态未知', colors.textMuted, colors.surfaceSunken),
      null => ('待作答', colors.warning, colors.warningSoft),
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
                  '提问',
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
              card.content.isNotEmpty ? card.content : '请选择',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted),
            ),
            if (card.answer?.isNotEmpty ?? false) ...[
              const SizedBox(height: 3),
              Text(
                card.answer!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
              ),
            ],
          ] else ...[
            const SizedBox(height: 10),
            if (card.content.isNotEmpty)
              LxMarkdownBody(
                data: card.content,
                baseFontSize: 14,
                resolveImageUrl: widget.resolveImageUrl,
              )
            else
              Text(
                '请选择',
                style: TextStyle(fontSize: 14, color: colors.textPrimary),
              ),
            if (_canAnswer && _options.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (var i = 0; i < _options.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GestureDetector(
                    onTap: () => _pickOption(i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: _selectedIndex == i ? colors.infoSoft : colors.canvasSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _selectedIndex == i ? colors.accent : colors.borderSubtle,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}.',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.accent,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _options[i],
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
            if (_canAnswer) ...[
              const SizedBox(height: 4),
              TextField(
                controller: _freeController,
                minLines: 1,
                maxLines: 4,
                onChanged: _onFreeTextChanged,
                style: TextStyle(fontSize: 13.5, color: colors.textPrimary),
                decoration: InputDecoration(
                  hintText: _options.isNotEmpty ? '也可以直接输入答复（会替换上面所选）' : '请输入答复',
                  hintStyle: TextStyle(fontSize: 13, color: colors.fieldPlaceholder),
                  filled: true,
                  fillColor: colors.surfaceSunken,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.fieldBorderFocus),
                  ),
                ),
              ),
            ],
            if (card.answer?.isNotEmpty ?? false) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.surfaceSunken,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('已作答', style: TextStyle(fontSize: 11.5, color: colors.textMuted)),
                    const SizedBox(height: 3),
                    Text(
                      card.answer!,
                      style: TextStyle(fontSize: 13.5, color: colors.textPrimary),
                    ),
                  ],
                ),
              ),
            ],
            if (_canAnswer) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: (_submitting || _answerText.isEmpty) ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.textOnAccent,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    minimumSize: const Size(0, 34),
                  ),
                  child: Text(
                    _submitting ? '提交中…' : '提交答复',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
