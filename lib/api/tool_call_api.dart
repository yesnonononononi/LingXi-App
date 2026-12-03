import '../utils/tool_call_card.dart';
import 'http_client.dart';

enum DecisionAction {
  approve('APPROVE'),
  reject('REJECT'),
  answer('ANSWER');

  const DecisionAction(this.wire);

  final String wire;
}

class ToolCallDecisionCommand {
  const ToolCallDecisionCommand({
    this.conversationId,
    required this.toolCallId,
    required this.commandId,
    this.expectedVersion,
    required this.action,
    this.text,
  });

  final String? conversationId;
  final String toolCallId;
  final String commandId;
  final int? expectedVersion;
  final DecisionAction action;
  final String? text;

  Map<String, dynamic> toJson() => {
        if (conversationId != null) 'conversationId': conversationId,
        'toolCallId': toolCallId,
        'commandId': commandId,
        if (expectedVersion != null) 'expectedVersion': expectedVersion,
        'action': action.wire,
        if (text != null) 'text': text,
      };
}

/// 工具调用卡片决策接口（走 v2 JSON 回执）。
class ToolCallApi {
  ToolCallApi(this._http);

  final LxHttpClient _http;

  Future<ToolCallVO?> submitDecision(ToolCallDecisionCommand command) {
    return _http.request<ToolCallVO?>(
      '/tool-call/decisions',
      method: 'POST',
      data: command.toJson(),
      decoder: (raw) {
        if (raw is Map && raw['toolCall'] is Map) {
          return ToolCallVO.fromJson(Map<String, dynamic>.from(raw['toolCall'] as Map));
        }
        return null;
      },
    );
  }
}
