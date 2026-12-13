import 'http_client.dart';

/// 消息 / 待发送队列附件展示契约（对应后端 `MessageAttachmentVO`）。
///
/// 图片与文档/文本同列一张表：气泡靠 [isImage] 决定渲染缩略图还是文件卡片。
class MessageAttachmentVO {
  const MessageAttachmentVO({
    required this.id,
    required this.name,
    this.extension = '',
    this.kind = '',
    this.mime = '',
    this.sizeBytes = 0,
    this.pageCount,
  });

  final String id;
  final String name;

  /// 规范化小写扩展名（不含点号）。
  final String extension;

  /// 附件大类：`image` / `document` / `text`。
  final String kind;
  final String mime;
  final int sizeBytes;

  /// 总页数，仅分页文档（如 PDF）有值。
  final int? pageCount;

  bool get isImage => kind == 'image';

  factory MessageAttachmentVO.fromJson(Map<String, dynamic> json) {
    return MessageAttachmentVO(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      extension: json['extension']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      mime: json['mime']?.toString() ?? '',
      sizeBytes: json['sizeBytes'] is num ? (json['sizeBytes'] as num).toInt() : 0,
      pageCount: json['pageCount'] is num ? (json['pageCount'] as num).toInt() : null,
    );
  }

  /// 批量解析；非列表或空值返回空列表。
  static List<MessageAttachmentVO> fromList(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) MessageAttachmentVO.fromJson(Map<String, dynamic>.from(item)),
    ];
  }
}

/// 会话文档/文本附件（对应后端 `SessionAttachmentVO`）。/// 会话文档/文本附件（对应后端 `SessionAttachmentVO`）。
///
/// 图片走草稿图片通道，本类只承载文档与纯文本。
class SessionAttachmentVO {
  const SessionAttachmentVO({
    required this.id,
    required this.name,
    required this.kind,
    required this.mime,
    this.sizeBytes = 0,
  });

  final String id;
  final String name;

  /// 附件大类：`document` / `text`。
  final String kind;
  final String mime;
  final int sizeBytes;

  /// 展示用扩展名（小写、不含点号），用于卡片上的格式标签。
  String get extension {
    final dot = name.lastIndexOf('.');
    return dot >= 0 && dot < name.length - 1 ? name.substring(dot + 1).toLowerCase() : '';
  }

  factory SessionAttachmentVO.fromJson(Map<String, dynamic> json) {
    return SessionAttachmentVO(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      mime: json['mime']?.toString() ?? '',
      sizeBytes: json['size'] is num ? (json['size'] as num).toInt() : 0,
    );
  }
}

/// 会话文档/文本附件接口：先上传落盘拿标识，发送时只回传标识。
class AttachmentApi {
  AttachmentApi(this._http);

  final LxHttpClient _http;

  Future<SessionAttachmentVO> upload(
    String sessionId,
    String filePath, {
    String? fileName,
    String? contentType,
  }) {
    return _http.uploadFile<SessionAttachmentVO>(
      '/session/${Uri.encodeComponent(sessionId)}/attachments',
      filePath,
      'file',
      fileName: fileName,
      contentType: contentType,
      decoder: (raw) => SessionAttachmentVO.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  /// 附件字节地址（带访问令牌，可直接交给浏览器或系统程序打开）。
  String attachmentUrl(String sessionId, String attachmentId) {
    return _http.absoluteUrl(
      '/session/${Uri.encodeComponent(sessionId)}/attachments/${Uri.encodeComponent(attachmentId)}',
      withToken: true,
    );
  }
}
