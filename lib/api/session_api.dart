import '../utils/tool_call_card.dart';
import 'attachment_api.dart';
import 'http_client.dart';

class SessionVO {
  const SessionVO({
    required this.id,
    this.name,
    this.runStatus,
    this.lastOutcome,
    this.updateTime,
    this.createTime,
    this.messageCount,
    this.isPinned = false,
    this.isDraft = false,
    this.workspaceId,
  });

  final String id;
  final String? name;
  final String? runStatus;
  final String? lastOutcome;
  final Object? updateTime;
  final Object? createTime;
  final int? messageCount;
  final bool isPinned;
  final bool isDraft;
  final String? workspaceId;

  SessionVO copyWith({
    String? name,
    String? runStatus,
    String? lastOutcome,
    Object? updateTime,
    bool? isPinned,
    bool? isDraft,
    String? workspaceId,
  }) {
    return SessionVO(
      id: id,
      name: name ?? this.name,
      runStatus: runStatus ?? this.runStatus,
      lastOutcome: lastOutcome ?? this.lastOutcome,
      updateTime: updateTime ?? this.updateTime,
      createTime: createTime,
      messageCount: messageCount,
      isPinned: isPinned ?? this.isPinned,
      isDraft: isDraft ?? this.isDraft,
      workspaceId: workspaceId ?? this.workspaceId,
    );
  }

  factory SessionVO.fromJson(Map<String, dynamic> json) {
    return SessionVO(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString(),
      runStatus: json['runStatus']?.toString(),
      lastOutcome: json['lastOutcome']?.toString(),
      updateTime: json['updateTime'],
      createTime: json['createTime'],
      messageCount: json['messageCount'] is num ? (json['messageCount'] as num).toInt() : null,
      isPinned: json['isPinned'] == true,
      isDraft: json['isDraft'] == true,
      workspaceId: json['workspaceId']?.toString(),
    );
  }
}

class SessionPage {
  const SessionPage({required this.records, required this.total});

  final List<SessionVO> records;
  final int total;

  factory SessionPage.fromJson(Map<String, dynamic>? json) {
    final list = (json?['records'] as List? ?? [])
        .whereType<Map>()
        .map((item) => SessionVO.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    final total = json?['total'] is num ? (json!['total'] as num).toInt() : list.length;
    return SessionPage(records: list, total: total);
  }
}

class SessionMessageVO {
  const SessionMessageVO({
    this.id,
    this.sessionId,
    this.turnId,
    this.type,
    this.text,
    this.imageUrls = const [],
    this.attachments = const [],
    this.thinking,
    this.toolCallId,
    this.toolCall,
    this.createTime,
    this.isStreaming = false,
  });

  final String? id;
  final String? sessionId;
  final String? turnId;
  final String? type;
  final String? text;
  final List<String> imageUrls;
  /// 本条消息附带的图片与文件附件（后端统一附件契约）。
  final List<MessageAttachmentVO> attachments;
  final String? thinking;
  final String? toolCallId;
  final ToolCallVO? toolCall;
  final Object? createTime;
  final bool isStreaming;

  factory SessionMessageVO.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['imageUrls'];
    final urls = rawUrls is List
        ? rawUrls.map((e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList()
        : const <String>[];
    final rawToolCall = json['toolCall'];
    return SessionMessageVO(
      id: json['id']?.toString(),
      sessionId: json['sessionId']?.toString(),
      turnId: json['turnId']?.toString(),
      type: json['type']?.toString(),
      text: json['text']?.toString(),
      imageUrls: urls,
      attachments: MessageAttachmentVO.fromList(json['attachments']),
      thinking: json['thinking']?.toString(),
      toolCallId: json['toolCallId']?.toString(),
      toolCall: rawToolCall is Map
          ? ToolCallVO.fromJson(Map<String, dynamic>.from(rawToolCall))
          : null,
      createTime: json['createTime'],
    );
  }
}

class ChatBlockVO {
  const ChatBlockVO({
    required this.blockId,
    required this.type,
    this.responseId,
    required this.order,
    required this.status,
    this.text,
    this.isBody,
    this.imageUrls = const [],
    this.toolCallId,
    this.toolName,
    this.arguments,
    this.output,
    this.version,
    this.plusLines,
    this.minusLines,
    this.oldStartLine,
    this.oldEndLine,
    this.newStartLine,
    this.newEndLine,
    this.fileRecordId,
    this.executionId,
    this.exitCode,
    this.truncated,
  });

  final String blockId;
  final String type;
  final String? responseId;
  final int order;
  final String status;
  final String? text;
  final bool? isBody;
  final List<String> imageUrls;
  final String? toolCallId;
  final String? toolName;
  final String? arguments;
  final String? output;
  final String? version;
  final int? plusLines;
  final int? minusLines;
  final int? oldStartLine;
  final int? oldEndLine;
  final int? newStartLine;
  final int? newEndLine;
  final String? fileRecordId;
  final String? executionId;
  final int? exitCode;
  final bool? truncated;

  factory ChatBlockVO.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['imageUrls'];
    final urls = rawUrls is List
        ? rawUrls.map((e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList()
        : const <String>[];
    int? asInt(Object? v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
    return ChatBlockVO(
      blockId: json['blockId']?.toString() ?? '',
      type: json['type']?.toString() ?? 'TEXT',
      responseId: json['responseId']?.toString(),
      order: asInt(json['order']) ?? 0,
      status: json['status']?.toString() ?? 'COMPLETE',
      text: json['text']?.toString(),
      isBody: json['isBody'] is bool ? json['isBody'] as bool : null,
      imageUrls: urls,
      toolCallId: json['toolCallId']?.toString(),
      toolName: json['toolName']?.toString(),
      arguments: json['arguments']?.toString(),
      output: json['output']?.toString(),
      version: json['version']?.toString(),
      plusLines: asInt(json['plusLines']),
      minusLines: asInt(json['minusLines']),
      oldStartLine: asInt(json['oldStartLine']),
      oldEndLine: asInt(json['oldEndLine']),
      newStartLine: asInt(json['newStartLine']),
      newEndLine: asInt(json['newEndLine']),
      fileRecordId: json['fileRecordId']?.toString(),
      executionId: json['executionId']?.toString(),
      exitCode: asInt(json['exitCode']),
      truncated: json['truncated'] is bool ? json['truncated'] as bool : null,
    );
  }
}

class ResumeSupplementVO {
  const ResumeSupplementVO({
    required this.messageId,
    required this.text,
    this.createdAt,
  });

  final String messageId;
  final String text;
  final Object? createdAt;

  factory ResumeSupplementVO.fromJson(Map<String, dynamic> json) {
    return ResumeSupplementVO(
      messageId: json['messageId']?.toString() ?? '',
      text: json['text']?.toString() ?? '',
      createdAt: json['createdAt'],
    );
  }
}

class TurnViewVO {
  const TurnViewVO({
    required this.sessionId,
    required this.turnId,
    required this.status,
    required this.viewVersion,
    this.userMessage,
    this.userMessageId,
    this.userImageUrls = const [],
    this.userAttachments = const [],
    this.resumeSupplements = const [],
    this.blocks = const [],
    this.submitMode,
  });

  final String sessionId;
  final String turnId;
  final String status;
  final String viewVersion;
  final String? userMessage;
  final String? userMessageId;
  final List<String> userImageUrls;
  final List<MessageAttachmentVO> userAttachments;
  final List<ResumeSupplementVO> resumeSupplements;
  final List<ChatBlockVO> blocks;
  final String? submitMode;

  factory TurnViewVO.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['userImageUrls'];
    final urls = rawUrls is List
        ? rawUrls.map((e) => e?.toString() ?? '').where((e) => e.isNotEmpty).toList()
        : const <String>[];
    final rawSupps = json['resumeSupplements'];
    final supps = rawSupps is List
        ? rawSupps
            .whereType<Map>()
            .map((e) => ResumeSupplementVO.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <ResumeSupplementVO>[];
    final rawBlocks = json['blocks'];
    final parsedBlocks = rawBlocks is List
        ? rawBlocks
            .whereType<Map>()
            .map((e) => ChatBlockVO.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const <ChatBlockVO>[];
    return TurnViewVO(
      sessionId: json['sessionId']?.toString() ?? '',
      turnId: json['turnId']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      viewVersion: json['viewVersion']?.toString() ?? '0',
      userMessage: json['userMessage']?.toString(),
      userMessageId: json['userMessageId']?.toString(),
      userImageUrls: urls,
      userAttachments: MessageAttachmentVO.fromList(json['userAttachments']),
      resumeSupplements: supps,
      blocks: parsedBlocks,
      submitMode: json['submitMode']?.toString(),
    );
  }
}

class ChatTurnVO {
  const ChatTurnVO({
    required this.turnId,
    this.status,
    this.modelName,
    this.modelProvider,
    this.inputTokens,
    this.outputTokens,
    this.totalTokens,
    this.elapsedMs,
    this.startedAt,
    this.completedAt,
    this.errorReason,
  });

  final String turnId;
  final String? status;
  final String? modelName;
  final String? modelProvider;
  final int? inputTokens;
  final int? outputTokens;
  final int? totalTokens;
  final int? elapsedMs;
  final Object? startedAt;
  final Object? completedAt;
  final String? errorReason;

  factory ChatTurnVO.fromJson(Map<String, dynamic> json) {
    int? asInt(Object? v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
    return ChatTurnVO(
      turnId: json['turnId']?.toString() ?? '',
      status: json['status']?.toString(),
      modelName: json['modelName']?.toString(),
      modelProvider: json['modelProvider']?.toString(),
      inputTokens: asInt(json['inputTokens']),
      outputTokens: asInt(json['outputTokens']),
      totalTokens: asInt(json['totalTokens']),
      elapsedMs: asInt(json['elapsedMs']),
      startedAt: json['startedAt'],
      completedAt: json['completedAt'],
      errorReason: json['errorReason']?.toString(),
    );
  }
}

class SessionMessagePageVO {
  const SessionMessagePageVO({
    required this.records,
    this.nextCursor,
    required this.hasMore,
    this.turns = const {},
    this.turnViews = const {},
  });

  final List<SessionMessageVO> records;
  final String? nextCursor;
  final bool hasMore;
  final Map<String, ChatTurnVO> turns;
  final Map<String, TurnViewVO> turnViews;

  factory SessionMessagePageVO.fromJson(Map<String, dynamic>? json) {
    final list = (json?['records'] as List? ?? [])
        .whereType<Map>()
        .map((item) => SessionMessageVO.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    final rawTurns = json?['turns'];
    final parsedTurns = <String, ChatTurnVO>{};
    if (rawTurns is Map) {
      rawTurns.forEach((key, value) {
        if (value is Map) {
          parsedTurns[key.toString()] = ChatTurnVO.fromJson(Map<String, dynamic>.from(value));
        }
      });
    }
    final rawTurnViews = json?['turnViews'];
    final parsedViews = <String, TurnViewVO>{};
    if (rawTurnViews is Map) {
      rawTurnViews.forEach((key, value) {
        if (value is Map) {
          parsedViews[key.toString()] = TurnViewVO.fromJson(Map<String, dynamic>.from(value));
        }
      });
    }
    return SessionMessagePageVO(
      records: list,
      nextCursor: json?['nextCursor']?.toString(),
      hasMore: json?['hasMore'] == true,
      turns: parsedTurns,
      turnViews: parsedViews,
    );
  }
}

/// 会话与消息历史接口。
class SessionApi {
  SessionApi(this._http);

  final LxHttpClient _http;

  Future<SessionPage> listSessions({int page = 1, int pageSize = 30}) {
    return _http.request<SessionPage>(
      '/session/list?page=$page&pageSize=$pageSize',
      decoder: (raw) => SessionPage.fromJson(raw is Map ? Map<String, dynamic>.from(raw) : null),
    );
  }

  Future<SessionVO> createSession({String? name, String? workspaceId}) {
    return _http.request<SessionVO>(
      '/session/create',
      method: 'POST',
      data: {
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        if (workspaceId != null && workspaceId.isNotEmpty) 'workspaceId': workspaceId,
      },
      decoder: (raw) => SessionVO.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<void> deleteSession(String id) {
    return _http.request<void>(
      '/session/del?id=${Uri.encodeQueryComponent(id)}',
      decoder: (_) {},
    );
  }

  Future<SessionVO> setSessionPinned(String id, bool pinned) {
    return _http.request<SessionVO>(
      '/session/${Uri.encodeComponent(id)}/pin?pinned=$pinned',
      method: 'POST',
      decoder: (raw) => SessionVO.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  Future<SessionVO?> findSession(String id) {
    return _http.request<SessionVO?>(
      '/session/${Uri.encodeComponent(id)}',
      decoder: (raw) => raw is Map ? SessionVO.fromJson(Map<String, dynamic>.from(raw)) : null,
    );
  }

  Future<SessionMessagePageVO> listMessages(
    String sessionId, {
    String? cursor,
    int size = 40,
  }) {
    final trimmedCursor = cursor?.trim() ?? '';
    final cursorParam = trimmedCursor.isNotEmpty
        ? '&cursor=${Uri.encodeQueryComponent(trimmedCursor)}'
        : '';
    return _http.request<SessionMessagePageVO>(
      '/session/${Uri.encodeComponent(sessionId)}/messages?size=$size$cursorParam',
      decoder: (raw) => SessionMessagePageVO.fromJson(
        raw is Map ? Map<String, dynamic>.from(raw) : null,
      ),
    );
  }
}
