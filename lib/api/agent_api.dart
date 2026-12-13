import 'dart:math';
import 'http_client.dart';
import 'options_api.dart';

class ChatAcceptanceVO {
  const ChatAcceptanceVO({
    this.accepted = false,
    this.pending = false,
    this.pendingId,
    this.sessionId,
  });

  final bool accepted;
  final bool pending;
  final String? pendingId;
  final String? sessionId;

  factory ChatAcceptanceVO.fromJson(Map<String, dynamic>? json) {
    return ChatAcceptanceVO(
      accepted: json?['accepted'] == true,
      pending: json?['pending'] == true,
      pendingId: json?['pendingId']?.toString(),
      sessionId: json?['sessionId']?.toString(),
    );
  }
}

/// 生成请求幂等键（commandId）。
String newCommandId() {
  final ts = DateTime.now().millisecondsSinceEpoch;
  final rand = Random().nextInt(0x7fffffff).toRadixString(36);
  return '$ts-$rand';
}

/// 指令下发与运行态控制接口。
class AgentApi {
  AgentApi(this._http);

  final LxHttpClient _http;

  Future<ChatAcceptanceVO> acceptCommand({
    required String sessionId,
    required String input,
    String? commandId,
    String? workspaceId,
    String? modelId,
    SubmitMode mode = SubmitMode.auto,
    List<String> draftImageIds = const [],
    List<String> attachmentIds = const [],
  }) {
    final fields = <FormFieldEntry>[
      FormFieldEntry('input', input),
      FormFieldEntry('sessionId', sessionId),
      FormFieldEntry('commandId', commandId ?? newCommandId()),
      if (workspaceId != null && workspaceId.isNotEmpty)
        FormFieldEntry('workspaceId', workspaceId),
      if (modelId != null && modelId.isNotEmpty)
        FormFieldEntry('modelId', modelId),
      if (mode != SubmitMode.auto)
        FormFieldEntry('mode', mode.wire),
      for (final imageId in draftImageIds)
        FormFieldEntry('draftImageIds', imageId),
      for (final attachmentId in attachmentIds)
        FormFieldEntry('attachmentIds', attachmentId),
    ];

    return _http.request<ChatAcceptanceVO>(
      '/a/completion/commands',
      method: 'POST',
      formFields: fields,
      decoder: (raw) => ChatAcceptanceVO.fromJson(
        raw is Map ? Map<String, dynamic>.from(raw) : null,
      ),
    );
  }

  Future<void> stopSession(String sessionId) {
    return _http.request<void>(
      '/a/completion/${Uri.encodeComponent(sessionId)}/stop',
      method: 'POST',
      decoder: (_) {},
    );
  }

  Future<void> suspendSession(String sessionId) {
    return _http.request<void>(
      '/a/completion/${Uri.encodeComponent(sessionId)}/suspend',
      method: 'POST',
      decoder: (_) {},
    );
  }

  Future<String> resumeSession(String sessionId) {
    return _http.request<String>(
      '/a/completion/${Uri.encodeComponent(sessionId)}/resume',
      method: 'POST',
      timeout: const Duration(seconds: 60),
      decoder: (raw) => raw?.toString() ?? '',
    );
  }
}
