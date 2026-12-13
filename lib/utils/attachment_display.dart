/// 与后端 `SessionMessage.MAX_IMAGE_COUNT` / `UploadRules.MAX_DOCUMENT_COUNT` 对齐：
/// 手机端提前拦住，不让用户传到一半才被服务端退回。
const int maxImageAttachments = 9;
const int maxDocumentAttachments = 5;

/// 与后端图片白名单一致：这些后缀走草稿图片通道，其余走会话附件通道。
///
/// 后端才是格式权威（`UploadRules`），这里只回答「该走哪个通道」这一个问题，
/// 不复制文档/文本白名单，避免两处各说各话。
const Set<String> imageAttachmentExtensions = {'png', 'jpg', 'jpeg', 'webp', 'gif'};

/// 后缀（小写、不含点号）；没有后缀返回空串。
String fileExtension(String name) {
  final dot = name.lastIndexOf('.');
  return dot >= 0 && dot < name.length - 1 ? name.substring(dot + 1).trim().toLowerCase() : '';
}

/// 该文件是否按图片上传。
bool isImageFileName(String name) => imageAttachmentExtensions.contains(fileExtension(name));

/// 字节大小展示（B / KB / MB）；非法或未知返回空串。
String formatAttachmentSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}

/// 卡片上的格式标签（`PDF` / `DOCX` / `MD`），无后缀按 `FILE`。
String attachmentExtLabel(String name) {
  final ext = fileExtension(name);
  return ext.isEmpty ? 'FILE' : ext.toUpperCase();
}

/// 文件卡片的元信息副标题（如 `PDF · 1.6 KB`）。
String attachmentMetaText({required String name, int sizeBytes = 0}) {
  final parts = <String>[attachmentExtLabel(name)];
  final size = formatAttachmentSize(sizeBytes);
  if (size.isNotEmpty) parts.add(size);
  return parts.join(' · ');
}
