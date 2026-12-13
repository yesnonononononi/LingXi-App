import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api/attachment_api.dart';
import '../api/session_api.dart';
import '../theme/lx_theme.dart';
import '../utils/attachment_display.dart';
import 'image_lightbox.dart';
import 'lx_markdown.dart';

/// PC 风格消息气泡：
/// - 用户消息：右对齐圆角气泡（`userBubbleBg`/`userBubbleInk`），纯文本保持原文不转 Markdown；
/// - AI 消息：左对齐全宽编辑排版，使用 [LxMarkdownBody] 渲染正文。
class MessageBubble extends StatefulWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.resolveImageUrl,
    required this.resolveAttachmentUrl,
  });

  final SessionMessageVO message;
  final String Function(String src) resolveImageUrl;

  /// 附件标识 → 可访问地址（图片预览与文件下载共用）。
  final String Function(String attachmentId) resolveAttachmentUrl;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  bool _copied = false;

  bool get _isUser => widget.message.type == 'USER';

  Future<void> _copyText() async {
    final text = widget.message.text ?? '';
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  String _formatClock(Object? rawTime) {
    if (rawTime == null) return '';
    final dt = rawTime is num
        ? DateTime.fromMillisecondsSinceEpoch(rawTime.toInt())
        : DateTime.tryParse(rawTime.toString())?.toLocal();
    if (dt == null || dt.year < 2000) return '';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final msg = widget.message;
    final resolvedImages = msg.imageUrls.map(widget.resolveImageUrl).toList();
    final fileAttachments = [
      for (final attachment in msg.attachments)
        if (!attachment.isImage) attachment,
    ];
    // 统一附件里的图片优先：发送链路会把草稿图片转成会话附件，
    // 两者都在时再拼 imageUrls 会把同一张图渲两遍。
    final attachmentImages = [
      for (final attachment in msg.attachments)
        if (attachment.isImage && attachment.id.isNotEmpty)
          widget.resolveAttachmentUrl(attachment.id),
    ];
    final images = attachmentImages.isNotEmpty ? attachmentImages : resolvedImages;
    final text = msg.text ?? '';
    final clock = _formatClock(msg.createTime);

    if (_isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.84,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: (images.isNotEmpty || fileAttachments.isNotEmpty) && text.trim().isEmpty
                      ? const EdgeInsets.all(8)
                      : const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.userBubbleBg,
                    borderRadius: BorderRadius.circular(18),
                    border: colors.isDark ? Border.all(color: colors.borderSubtle) : null,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (images.isNotEmpty) ...[
                        MessageImageGrid(urls: images),
                        if (text.trim().isNotEmpty || fileAttachments.isNotEmpty)
                          const SizedBox(height: 8),
                      ],
                      if (fileAttachments.isNotEmpty) ...[
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final attachment in fileAttachments)
                              MessageAttachmentCard(
                                attachment: attachment,
                                url: widget.resolveAttachmentUrl(attachment.id),
                              ),
                          ],
                        ),
                        if (text.trim().isNotEmpty) const SizedBox(height: 8),
                      ],
                      if (text.isNotEmpty)
                        SelectionArea(
                          child: Text(
                            text,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.55,
                              color: colors.userBubbleInk,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (text.isNotEmpty || clock.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5, right: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (clock.isNotEmpty) ...[
                          Text(clock, style: TextStyle(fontSize: 11.5, color: colors.textFaint)),
                          if (text.isNotEmpty) const SizedBox(width: 8),
                        ],
                        if (text.isNotEmpty)
                          _CopyActionButton(copied: _copied, onTap: _copyText),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (images.isNotEmpty) ...[
            MessageImageGrid(urls: images),
            if (text.trim().isNotEmpty) const SizedBox(height: 10),
          ],
          if (text.trim().isNotEmpty)
            LxMarkdownBody(
              data: text,
              resolveImageUrl: widget.resolveImageUrl,
              streaming: msg.isStreaming,
            )
          else if (msg.isStreaming)
            Row(
              children: [
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(width: 8),
                Text('正在生成…', style: TextStyle(fontSize: 12.5, color: colors.textMuted)),
              ],
            ),
          if (text.trim().isNotEmpty && !msg.isStreaming)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _CopyActionButton(copied: _copied, onTap: _copyText),
              ),
            ),
        ],
      ),
    );
  }
}

/// 用户消息里的文件附件卡片：点击用系统浏览器/程序打开。
class MessageAttachmentCard extends StatelessWidget {
  const MessageAttachmentCard({
    super.key,
    required this.attachment,
    required this.url,
  });

  final MessageAttachmentVO attachment;
  final String url;

  Future<void> _open(BuildContext context) async {
    if (url.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!opened) {
        messenger?.showSnackBar(const SnackBar(content: Text('没有可打开该文件的应用')));
      }
    } catch (_) {
      messenger?.showSnackBar(const SnackBar(content: Text('打开附件失败，请重试')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return GestureDetector(
      onTap: () => _open(context),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 210),
        padding: const EdgeInsets.fromLTRB(7, 6, 10, 6),
        decoration: BoxDecoration(
          color: colors.surfaceSunken,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: colors.accentSoft,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(Icons.description_outlined, size: 14, color: colors.accent),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    attachment.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: colors.textPrimary),
                  ),
                  Text(
                    _metaText(),
                    style: TextStyle(fontSize: 10, color: colors.textMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 格式 · 页数 · 体积；未知项直接跳过，不占位。
  String _metaText() {
    final name = attachment.name;
    final parts = <String>[
      attachment.extension.isNotEmpty ? attachment.extension.toUpperCase() : attachmentExtLabel(name),
    ];
    final pages = attachment.pageCount;
    if (pages != null && pages > 0) parts.add('$pages 页');
    final size = formatAttachmentSize(attachment.sizeBytes);
    if (size.isNotEmpty) parts.add(size);
    return parts.join(' · ');
  }
}

class MessageImageGrid extends StatelessWidget {
  const MessageImageGrid({super.key, required this.urls});

  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < urls.length; i++)
          GestureDetector(
            onTap: () => showImageLightbox(context, urls: urls, initialIndex: i),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: urls.length > 1 ? 104 : null,
                height: urls.length > 1 ? 104 : null,
                constraints: urls.length == 1
                    ? const BoxConstraints(maxHeight: 220, maxWidth: 280)
                    : null,
                decoration: BoxDecoration(
                  color: colors.surfaceSunken,
                  border: Border.all(color: colors.borderSubtle),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.network(
                  urls[i],
                  fit: urls.length > 1 ? BoxFit.cover : BoxFit.contain,
                  errorBuilder: (_, _, _) => const SizedBox(
                    width: 88,
                    height: 88,
                    child: Icon(Icons.broken_image_outlined, size: 24),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CopyActionButton extends StatelessWidget {
  const _CopyActionButton({
    required this.copied,
    required this.onTap,
  });

  final bool copied;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 13,
              color: copied ? colors.success : colors.textFaint,
            ),
            if (copied) ...[
              const SizedBox(width: 3),
              Text('已复制', style: TextStyle(fontSize: 11, color: colors.success)),
            ],
          ],
        ),
      ),
    );
  }
}
