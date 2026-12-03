import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import '../theme/lx_theme.dart';
import 'image_lightbox.dart';

/// PC 端 `markdown.css` 排版还原组件：块级原生渲染 + 代码块工具栏 + 横向表格 + 链接外跳。
class LxMarkdownBody extends StatelessWidget {
  const LxMarkdownBody({
    super.key,
    required this.data,
    this.resolveImageUrl,
    this.baseFontSize = 14,
    this.baseLineHeight = 1.72,
    this.baseColor,
    this.selectable = true,
  });

  final String data;
  final String Function(String src)? resolveImageUrl;
  final double baseFontSize;
  final double baseLineHeight;
  final Color? baseColor;
  final bool selectable;

  static final _gfmDoc = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );

  @override
  Widget build(BuildContext context) {
    final trimmed = data.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();

    final nodes = _gfmDoc.parse(data);
    final colors = context.lx;
    final textColor = baseColor ?? colors.textPrimarySoft;
    final bodyStyle = TextStyle(
      fontSize: baseFontSize,
      height: baseLineHeight,
      color: textColor,
    );

    final blocks = <Widget>[];
    for (var i = 0; i < nodes.length; i++) {
      final widget = _buildBlock(context, nodes[i], bodyStyle, isFirst: i == 0);
      if (widget != null) blocks.add(widget);
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    );
    return selectable ? SelectionArea(child: column) : column;
  }

  Widget? _buildBlock(
    BuildContext context,
    md.Node node,
    TextStyle bodyStyle, {
    required bool isFirst,
  }) {
    final colors = context.lx;

    if (node is md.Text) {
      final content = node.text;
      if (content.trim().isEmpty) return null;
      return Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : 8),
        child: _RichInlineText(
          nodes: [node],
          baseStyle: bodyStyle,
          resolveImageUrl: resolveImageUrl,
        ),
      );
    }

    if (node is! md.Element) return null;

    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final factor = switch (node.tag) {
          'h1' => 12.0 / 7.0, // 24px
          'h2' => 10.0 / 7.0, // 20px
          'h3' => 1.2, // 16.8px
          'h4' => 38.0 / 35.0, // 15.2px
          _ => 1.0,
        };
        final headingStyle = bodyStyle.copyWith(
          fontSize: baseFontSize * factor,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        );
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 18, bottom: 4),
          child: _RichInlineText(
            nodes: node.children ?? const [],
            baseStyle: headingStyle,
            resolveImageUrl: resolveImageUrl,
          ),
        );

      case 'p':
        final children = node.children ?? const <md.Node>[];
        // 单独一张图片成段落时直接以独立卡片形态渲染，避免嵌入文本行高裁剪。
        if (children.length == 1 && children.first is md.Element) {
          final only = children.first as md.Element;
          if (only.tag == 'img') {
            return Padding(
              padding: EdgeInsets.only(top: isFirst ? 0 : 10, bottom: 4),
              child: _buildBlockImage(context, only),
            );
          }
        }
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 10, bottom: 2),
          child: _RichInlineText(
            nodes: children,
            baseStyle: bodyStyle,
            resolveImageUrl: resolveImageUrl,
          ),
        );

      case 'pre':
        final codeElem = _findChildElement(node, 'code');
        final className = codeElem?.attributes['class'] ?? '';
        final lang = className.startsWith('language-')
            ? className.substring('language-'.length)
            : '';
        final codeText = (codeElem?.textContent ?? node.textContent).replaceFirst(RegExp(r'\n$'), '');
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 12, bottom: 4),
          child: _CodeBlockCard(code: codeText, language: lang),
        );

      case 'blockquote':
        final innerNodes = node.children ?? const <md.Node>[];
        final innerStyle = bodyStyle.copyWith(color: colors.textSecondary);
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 12, bottom: 4),
          child: Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: colors.borderStrong, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < innerNodes.length; i++)
                  ?_buildBlock(context, innerNodes[i], innerStyle, isFirst: i == 0),
              ],
            ),
          ),
        );

      case 'ul':
      case 'ol':
        final ordered = node.tag == 'ol';
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        final items = (node.children ?? const <md.Node>[])
            .whereType<md.Element>()
            .where((e) => e.tag == 'li')
            .toList();
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 6, bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < items.length; i++)
                _buildListItem(
                  context,
                  items[i],
                  bodyStyle,
                  marker: ordered ? '${start + i}.' : '•',
                  topPadding: i == 0 ? 0 : 4,
                ),
            ],
          ),
        );

      case 'table':
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 12, bottom: 4),
          child: _MarkdownTableWidget(
            table: node,
            baseStyle: bodyStyle.copyWith(fontSize: baseFontSize * 33 / 35),
            resolveImageUrl: resolveImageUrl,
          ),
        );

      case 'hr':
        return Padding(
          padding: EdgeInsets.symmetric(vertical: isFirst ? 8 : 14),
          child: Divider(height: 1, thickness: 1, color: colors.borderSubtle),
        );

      case 'img':
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 10, bottom: 4),
          child: _buildBlockImage(context, node),
        );

      default:
        final children = node.children ?? const <md.Node>[];
        if (children.isEmpty) return null;
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 8),
          child: _RichInlineText(
            nodes: children,
            baseStyle: bodyStyle,
            resolveImageUrl: resolveImageUrl,
          ),
        );
    }
  }

  Widget _buildListItem(
    BuildContext context,
    md.Element li,
    TextStyle bodyStyle, {
    required String marker,
    required double topPadding,
  }) {
    final children = li.children ?? const <md.Node>[];
    final hasBlockChild = children.any(
      (c) =>
          c is md.Element &&
          const {'p', 'ul', 'ol', 'pre', 'blockquote', 'table'}.contains(c.tag),
    );

    final content = hasBlockChild
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++)
                ?_buildBlock(context, children[i], bodyStyle, isFirst: i == 0),
            ],
          )
        : _RichInlineText(
            nodes: children,
            baseStyle: bodyStyle,
            resolveImageUrl: resolveImageUrl,
          );

    return Padding(
      padding: EdgeInsets.only(top: topPadding, left: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            child: Text(
              marker,
              style: bodyStyle.copyWith(color: context.lx.textMuted),
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _buildBlockImage(BuildContext context, md.Element img) {
    final rawSrc = img.attributes['src'] ?? '';
    if (rawSrc.isEmpty) return const SizedBox.shrink();
    final url = resolveImageUrl?.call(rawSrc) ?? rawSrc;
    final colors = context.lx;

    return GestureDetector(
      onTap: () => showImageLightbox(context, urls: [url]),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(maxHeight: 240),
          decoration: BoxDecoration(
            color: colors.surfaceSunken,
            border: Border.all(color: colors.borderSubtle),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                img.attributes['alt']?.isNotEmpty == true
                    ? img.attributes['alt']!
                    : '图片加载失败',
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
            ),
          ),
        ),
      ),
    );
  }

  md.Element? _findChildElement(md.Element parent, String tag) {
    for (final child in parent.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == tag) return child;
    }
    return null;
  }
}

/// 围栏代码块卡片：还原桌面端 `.content-block` + 右上角语言标签/复制胶囊。
class _CodeBlockCard extends StatefulWidget {
  const _CodeBlockCard({
    required this.code,
    required this.language,
  });

  final String code;
  final String language;

  @override
  State<_CodeBlockCard> createState() => _CodeBlockCardState();
}

class _CodeBlockCardState extends State<_CodeBlockCard> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Container(
      decoration: BoxDecoration(
        color: colors.codeBlockBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.codeBlockBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: colors.codeToolbarBg,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.language.isNotEmpty ? widget.language.toLowerCase() : 'code',
                  style: TextStyle(
                    fontFamily: lxMonoFontFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: colors.codeLangInk,
                  ),
                ),
                GestureDetector(
                  onTap: _copy,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 13,
                          color: _copied ? colors.success : colors.codeToolbarInk,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? '已复制' : '复制',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: _copied ? colors.success : colors.codeToolbarInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Text(
              widget.code,
              style: TextStyle(
                fontFamily: lxMonoFontFamily,
                fontSize: 13.0,
                height: 1.55,
                color: colors.codeText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// GFM 表格：横向滚动 + 细边框 + 表头区分底色。
class _MarkdownTableWidget extends StatelessWidget {
  const _MarkdownTableWidget({
    required this.table,
    required this.baseStyle,
    this.resolveImageUrl,
  });

  final md.Element table;
  final TextStyle baseStyle;
  final String Function(String src)? resolveImageUrl;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final rows = <_TableRowData>[];

    for (final section in table.children ?? const <md.Node>[]) {
      if (section is! md.Element) continue;
      final isHeader = section.tag == 'thead';
      for (final row in section.children ?? const <md.Node>[]) {
        if (row is! md.Element || row.tag != 'tr') continue;
        final cells = (row.children ?? const <md.Node>[])
            .whereType<md.Element>()
            .where((c) => c.tag == 'th' || c.tag == 'td')
            .toList();
        if (cells.isNotEmpty) {
          rows.add(_TableRowData(isHeader: isHeader, cells: cells));
        }
      }
    }

    if (rows.isEmpty) return const SizedBox.shrink();
    final colCount = rows.fold<int>(0, (m, r) => r.cells.length > m ? r.cells.length : m);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: colors.borderSubtle, width: 1),
        children: [
          for (final row in rows)
            TableRow(
              decoration: row.isHeader ? BoxDecoration(color: colors.surfaceSunken) : null,
              children: [
                for (var c = 0; c < colCount; c++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: c < row.cells.length
                        ? _RichInlineText(
                            nodes: row.cells[c].children ?? const [],
                            baseStyle: row.isHeader
                                ? baseStyle.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: colors.textSecondary,
                                  )
                                : baseStyle,
                            resolveImageUrl: resolveImageUrl,
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TableRowData {
  const _TableRowData({required this.isHeader, required this.cells});

  final bool isHeader;
  final List<md.Element> cells;
}

/// 行内富文本渲染器，统一管理链接 [TapGestureRecognizer] 生命周期。
class _RichInlineText extends StatefulWidget {
  const _RichInlineText({
    required this.nodes,
    required this.baseStyle,
    this.resolveImageUrl,
  });

  final List<md.Node> nodes;
  final TextStyle baseStyle;
  final String Function(String src)? resolveImageUrl;

  @override
  State<_RichInlineText> createState() => _RichInlineTextState();
}

class _RichInlineTextState extends State<_RichInlineText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  Future<void> _openSafeUrl(String rawHref) async {
    final uri = Uri.tryParse(rawHref.trim());
    if (uri == null) return;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https' && scheme != 'mailto') return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  InlineSpan _buildSpan(md.Node node, TextStyle currentStyle, LxColors colors) {
    if (node is md.Text) {
      return TextSpan(text: node.text, style: currentStyle);
    }
    if (node is! md.Element) {
      return const TextSpan(text: '');
    }

    switch (node.tag) {
      case 'strong':
        return TextSpan(
          style: currentStyle.copyWith(fontWeight: FontWeight.w600),
          children: _buildChildren(node.children, currentStyle.copyWith(fontWeight: FontWeight.w600), colors),
        );
      case 'em':
        return TextSpan(
          style: currentStyle.copyWith(fontStyle: FontStyle.italic),
          children: _buildChildren(node.children, currentStyle.copyWith(fontStyle: FontStyle.italic), colors),
        );
      case 'del':
        return TextSpan(
          style: currentStyle.copyWith(decoration: TextDecoration.lineThrough),
          children: _buildChildren(
            node.children,
            currentStyle.copyWith(decoration: TextDecoration.lineThrough),
            colors,
          ),
        );
      case 'code':
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: colors.inlineCodeBg,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Text(
              node.textContent,
              style: currentStyle.copyWith(
                fontFamily: lxMonoFontFamily,
                fontSize: (currentStyle.fontSize ?? 14) * 0.875,
                height: 1.3,
                color: colors.textPrimarySoft,
              ),
            ),
          ),
        );
      case 'a':
        final href = node.attributes['href'] ?? '';
        final recognizer = TapGestureRecognizer()..onTap = () => _openSafeUrl(href);
        _recognizers.add(recognizer);
        final linkStyle = currentStyle.copyWith(
          color: colors.accent,
          decoration: TextDecoration.underline,
          decorationColor: colors.accent,
        );
        final children = node.children ?? const <md.Node>[];
        if (children.isEmpty) {
          return TextSpan(text: href, style: linkStyle, recognizer: recognizer);
        }
        return TextSpan(
          style: linkStyle,
          recognizer: recognizer,
          children: _buildChildren(children, linkStyle, colors, overrideRecognizer: recognizer),
        );
      case 'br':
        return const TextSpan(text: '\n');
      case 'input':
        final checked = node.attributes['checked'] != null;
        return TextSpan(text: checked ? '☑ ' : '☐ ', style: currentStyle);
      case 'img':
        final rawSrc = node.attributes['src'] ?? '';
        if (rawSrc.isEmpty) return const TextSpan(text: '');
        final url = widget.resolveImageUrl?.call(rawSrc) ?? rawSrc;
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: () => showImageLightbox(context, urls: [url]),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(
                url,
                height: 120,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Text(
                  node.attributes['alt'] ?? '[图片]',
                  style: currentStyle.copyWith(color: colors.textMuted),
                ),
              ),
            ),
          ),
        );
      default:
        return TextSpan(
          children: _buildChildren(node.children, currentStyle, colors),
        );
    }
  }

  List<InlineSpan> _buildChildren(
    List<md.Node>? nodes,
    TextStyle style,
    LxColors colors, {
    TapGestureRecognizer? overrideRecognizer,
  }) {
    if (nodes == null || nodes.isEmpty) return const [];
    return [
      for (final child in nodes)
        if (overrideRecognizer != null && child is md.Text)
          TextSpan(text: child.text, style: style, recognizer: overrideRecognizer)
        else
          _buildSpan(child, style, colors),
    ];
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final colors = context.lx;
    return Text.rich(
      TextSpan(
        style: widget.baseStyle,
        children: _buildChildren(widget.nodes, widget.baseStyle, colors),
      ),
    );
  }
}
