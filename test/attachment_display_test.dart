import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/utils/attachment_display.dart';

/// 附件分流判据：图片走草稿图片通道，其余走会话附件通道。
void main() {
  test('图片后缀（含大写与 jpeg）走图片通道，文档与无后缀走附件通道', () {
    expect(isImageFileName('photo.jpg'), isTrue);
    expect(isImageFileName('scan.JPEG'), isTrue);
    expect(isImageFileName('a.png'), isTrue);
    expect(isImageFileName('a.webp'), isTrue);
    expect(isImageFileName('报告.pdf'), isFalse);
    expect(isImageFileName('a.docx'), isFalse);
    expect(isImageFileName('Makefile'), isFalse);
    expect(fileExtension('archive.tar.gz'), 'gz');
  });

  test('文件卡片元信息按 格式 · 体积 拼接，未知体积只留格式', () {
    expect(attachmentMetaText(name: 'spec.pdf', sizeBytes: 1638), 'PDF · 1.6 KB');
    expect(attachmentMetaText(name: 'notes.md'), 'MD');
    expect(attachmentMetaText(name: 'unknown'), 'FILE');
    expect(formatAttachmentSize(0), '');
    expect(formatAttachmentSize(2 * 1024 * 1024), '2.00 MB');
  });
}
