import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/utils/tool_call_card.dart';

void main() {
  group('tool_call_card', () {
    test('只有 PROMISE 且 status=pending 才判定为可审批', () {
      expect(isApprovableCard(const ToolCallVO(type: 'PROMISE', status: 'pending')), isTrue);
      expect(isApprovableCard(const ToolCallVO(type: 'EXECUTE', status: 'pending')), isFalse);
      expect(isApprovableCard(const ToolCallVO(type: 'PROMISE', status: 'completed')), isFalse);

      final dirty = toPromptCard(const ToolCallVO(
        id: 'tc-1',
        type: 'PROMISE',
        status: 'completed',
        allowedActions: ['APPROVE', 'REJECT'],
        content: {'kind': 'COMMAND', 'command': 'ls'},
      ));
      expect(dirty.pending, isFalse);
      expect(canDecide(dirty, 'APPROVE'), isFalse);
    });

    test('未知 kind 一律降级为 UNAVAILABLE，不回落成 COMMAND', () {
      final card = toPromptCard(const ToolCallVO(
        id: 'tc-2',
        type: 'PROMISE',
        status: 'pending',
        content: {'kind': 'FUTURE_UNKNOWN_KIND'},
      ));
      expect(card.kind, CardKind.unavailable);
      expect(card.unavailable, isTrue);
    });

    test('outcome 大小写归一化含 ANSWERED 独立终态', () {
      expect(resolveApprovalState(normalizeOutcome('answered'), false), ApprovalDisplayState.answered);
      expect(resolveApprovalState(normalizeOutcome('Approved'), false), ApprovalDisplayState.approved);
      expect(resolveApprovalState(normalizeOutcome('SUCCEEDED'), false), ApprovalDisplayState.approved);
      expect(resolveApprovalState(normalizeOutcome('rejected'), false), ApprovalDisplayState.rejected);
      expect(resolveApprovalState(normalizeOutcome(null), true), isNull);
      expect(resolveApprovalState(normalizeOutcome(null), false), ApprovalDisplayState.unknown);
    });
  });
}
