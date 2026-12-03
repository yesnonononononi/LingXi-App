import 'package:material_ui/material_ui.dart';
import '../api/tool_call_api.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_call_card.dart';
import 'approval_card.dart';
import 'choice_card.dart';

/// 同类待决卡片叠卡视图：每次展示一张，`‹ 1 / N ›` 翻页。
class CardDeck extends StatefulWidget {
  const CardDeck({
    super.key,
    required this.cards,
    required this.toolCallApi,
    this.sessionId,
    this.resolveImageUrl,
    required this.onDecided,
  });

  final List<PromptCard> cards;
  final ToolCallApi toolCallApi;
  final String? sessionId;
  final String Function(String src)? resolveImageUrl;
  final VoidCallback onDecided;

  @override
  State<CardDeck> createState() => _CardDeckState();
}

class _CardDeckState extends State<CardDeck> {
  int _activeIndex = 0;

  @override
  void didUpdateWidget(covariant CardDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldKey = oldWidget.cards.map((c) => c.toolCallId).join(',');
    final newKey = widget.cards.map((c) => c.toolCallId).join(',');
    if (oldKey != newKey) {
      _activeIndex = 0;
    }
  }

  void _go(int offset) {
    final next = _activeIndex + offset;
    if (next < 0 || next >= widget.cards.length) return;
    setState(() => _activeIndex = next);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cards.isEmpty) return const SizedBox.shrink();
    final colors = context.lx;
    final safeIndex = _activeIndex.clamp(0, widget.cards.length - 1);
    final active = widget.cards[safeIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.cards.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  onPressed: safeIndex > 0 ? () => _go(-1) : null,
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: safeIndex > 0 ? colors.accent : colors.textFaint,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text(
                  '${safeIndex + 1} / ${widget.cards.length}',
                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                ),
                IconButton(
                  onPressed: safeIndex < widget.cards.length - 1 ? () => _go(1) : null,
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: safeIndex < widget.cards.length - 1 ? colors.accent : colors.textFaint,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        if (active.kind == CardKind.choice)
          ChoiceCard(
            key: ValueKey(active.toolCallId),
            card: active,
            toolCallApi: widget.toolCallApi,
            sessionId: widget.sessionId,
            resolveImageUrl: widget.resolveImageUrl,
            onDecided: widget.onDecided,
          )
        else
          ApprovalCard(
            key: ValueKey(active.toolCallId),
            card: active,
            toolCallApi: widget.toolCallApi,
            sessionId: widget.sessionId,
            resolveImageUrl: widget.resolveImageUrl,
            onDecided: widget.onDecided,
          ),
      ],
    );
  }
}
