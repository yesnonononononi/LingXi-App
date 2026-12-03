import '../utils/tool_call_card.dart';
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
      thinking: json['thinking']?.toString(),
      toolCallId: json['toolCallId']?.toString(),
      toolCall: rawToolCall is Map
          ? ToolCallVO.fromJson(Map<String, dynamic>.from(rawToolCall))
          : null,
      createTime: json['createTime'],
    );
  }
}

class SessionMessagePageVO {
  const SessionMessagePageVO({
    required this.records,
    this.nextCursor,
    required this.hasMore,
  });

  final List<SessionMessageVO> records;
  final String? nextCursor;
  final bool hasMore;

  factory SessionMessagePageVO.fromJson(Map<String, dynamic>? json) {
    final list = (json?['records'] as List? ?? [])
        .whereType<Map>()
        .map((item) => SessionMessageVO.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    return SessionMessagePageVO(
      records: list,
      nextCursor: json?['nextCursor']?.toString(),
      hasMore: json?['hasMore'] == true,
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
