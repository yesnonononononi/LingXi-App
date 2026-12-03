import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import '../theme/lx_theme.dart';
import 'image_lightbox.dart';

/// PC 端 `markdown.css` + `stream-animation.css` 排版还原组件：
/// - 块级原生渲染 + 代码块右上角悬浮胶囊（语言 + 复制）；
/// - 横向表格与外链安全打开；
/// - 流式输出时仅对新增尾部片段做 480ms `0.2 -> 1.0` 渐显（`codex-text-arrival`），已定型前缀零闪烁。
class LxMarkdownBody extends StatefulWidget {
  const LxMarkdownBody({
    super.key,
    required this.data,
    this.resolveImageUrl,
    this.baseFontSize = 14,
    this.baseLineHeight = 1.72,
    this.baseColor,
    this.selectable = true,
    this.streaming = false,
  });

  final String data;
  final String Function(String src)? resolveImageUrl;
  final double baseFontSize;
  final double baseLineHeight;
  final Color? baseColor;
  final bool selectable;
  final bool streaming;

  @override
  State<LxMarkdownBody> createState() => _LxMarkdownBodyState();
}

class _LxMarkdownBodyState extends State<LxMarkdownBody> with SingleTickerProviderStateMixin {
  static final _gfmDoc = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  );

  late final AnimationController _arrivalController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
    value: 1.0,
  );
  late final Animation<double> _arrivalCurve = CurvedAnimation(
    parent: _arrivalController,
    curve: Curves.easeOut,
  );

  int _lastLength = 0;
  int _arrivalFromOffset = 0;

  @override
  void initState() {
    super.initState();
    _lastLength = widget.data.length;
    _arrivalFromOffset = widget.data.length;
  }

  @override
  void didUpdateWidget(LxMarkdownBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextLen = widget.data.length;
    if (widget.streaming && nextLen > _lastLength) {
      // 仅对本次新增尾部做淡入；已显现部分保持 1.0 不透明。
      _arrivalFromOffset = _lastLength;
      _arrivalController.forward(from: 0);
    } else if (!widget.streaming) {
      _arrivalFromOffset = nextLen;
      _arrivalController.value = 1.0;
    }
    _lastLength = nextLen;
  }

  @override
  void dispose() {
    _arrivalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.data.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();

    final nodes = _gfmDoc.parse(widget.data);
    final colors = context.lx;
    final textColor = widget.baseColor ?? colors.textPrimarySoft;
    final bodyStyle = TextStyle(
      fontSize: widget.baseFontSize,
      height: widget.baseLineHeight,
      color: textColor,
    );

    final cursor = _OffsetCursor(
      totalChars: widget.data.length,
      arrivalFromOffset: widget.streaming ? _arrivalFromOffset : widget.data.length,
      arrivalAnimation: _arrivalCurve,
    );

    final blocks = <Widget>[];
    for (var i = 0; i < nodes.length; i++) {
      final w = _buildBlock(context, nodes[i], bodyStyle, cursor, isFirst: i == 0);
      if (w != null) blocks.add(w);
    }

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    );
    return widget.selectable ? SelectionArea(child: column) : column;
  }

  Widget? _buildBlock(
    BuildContext context,
    md.Node node,
    TextStyle bodyStyle,
    _OffsetCursor cursor, {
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
          cursor: cursor,
          resolveImageUrl: widget.resolveImageUrl,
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
          'h1' => 12.0 / 7.0,
          'h2' => 10.0 / 7.0,
          'h3' => 1.2,
          'h4' => 38.0 / 35.0,
          _ => 1.0,
        };
        final headingStyle = bodyStyle.copyWith(
          fontSize: widget.baseFontSize * factor,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        );
        return Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 18, bottom: 4),
          child: _RichInlineText(
            nodes: node.children ?? const [],
            baseStyle: headingStyle,
            cursor: cursor,
            resolveImageUrl: widget.resolveImageUrl,
          ),
        );

      case 'p':
        final children = node.children ?? const <md.Node>[];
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
            cursor: cursor,
            resolveImageUrl: widget.resolveImageUrl,
          ),
        );

      case 'pre':
        final codeElem = _findChildElement(node, 'code');
        final className = codeElem?.attributes['class'] ?? '';
        final lang = className.startsWith('language-')
            ? className.substring('language-'.length)
            : '';
        final codeText = (codeElem?.textContent ?? node.textContent).replaceFirst(RegExp(r'\n$'), '');
        cursor.advance(codeText.length + 6);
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
                  ?_buildBlock(context, innerNodes[i], innerStyle, cursor, isFirst: i == 0),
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
                  cursor,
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
            baseStyle: bodyStyle.copyWith(fontSize: widget.baseFontSize * 33 / 35),
            cursor: cursor,
            resolveImageUrl: widget.resolveImageUrl,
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
            cursor: cursor,
            resolveImageUrl: widget.resolveImageUrl,
          ),
        );
    }
  }

  Widget _buildListItem(
    BuildContext context,
    md.Element li,
    TextStyle bodyStyle,
    _OffsetCursor cursor, {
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
                ?_buildBlock(context, children[i], bodyStyle, cursor, isFirst: i == 0),
            ],
          )
        : _RichInlineText(
            nodes: children,
            baseStyle: bodyStyle,
            cursor: cursor,
            resolveImageUrl: widget.resolveImageUrl,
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
    final url = widget.resolveImageUrl?.call(rawSrc) ?? rawSrc;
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

class _OffsetCursor {
  _OffsetCursor({
    required this.totalChars,
    required this.arrivalFromOffset,
    required this.arrivalAnimation,
  });

  final int totalChars;
  final int arrivalFromOffset;
  final Animation<double> arrivalAnimation;
  int offset = 0;

  int advance(int length) {
    final start = offset;
    offset += length;
    return start;
  }
}

/// 围栏代码块卡片：对齐 PC `markdown.css .content-block + .block-toolbar--code`（无顶部通栏，右上角悬浮胶囊）。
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
      child: Stack(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 30, 14, 14),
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
          Positioned(
            top: 6,
            right: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: colors.codeToolbarBg.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.language.isNotEmpty) ...[
                    Text(
                      widget.language.toLowerCase(),
                      style: TextStyle(
                        fontFamily: lxMonoFontFamily,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: colors.codeLangInk,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  GestureDetector(
                    onTap: _copy,
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 12.5,
                          color: _copied ? colors.success : colors.codeToolbarInk,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          _copied ? '已复制' : '复制',
                          style: TextStyle(
                            fontSize: 11,
                            color: _copied ? colors.success : colors.codeToolbarInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
    required this.cursor,
    this.resolveImageUrl,
  });

  final md.Element table;
  final TextStyle baseStyle;
  final _OffsetCursor cursor;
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
                            cursor: cursor,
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

/// 行内富文本渲染器，统一管理链接生命周期与新增尾部分片渐显。
class _RichInlineText extends StatefulWidget {
  const _RichInlineText({
    required this.nodes,
    required this.baseStyle,
    required this.cursor,
    this.resolveImageUrl,
  });

  final List<md.Node> nodes;
  final TextStyle baseStyle;
  final _OffsetCursor cursor;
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

  InlineSpan _buildTextWithArrival(
    String text,
    TextStyle style,
    int spanStart,
    double arrivalAlpha,
    TapGestureRecognizer? recognizer,
  ) {
    final arrivalFrom = widget.cursor.arrivalFromOffset;
    if (text.isEmpty || arrivalAlpha >= 0.999 || spanStart + text.length <= arrivalFrom) {
      return TextSpan(text: text, style: style, recognizer: recognizer);
    }

    final splitIdx = (arrivalFrom - spanStart).clamp(0, text.length);
    final baseColor = style.color ?? Colors.white;
    final fadedStyle = style.copyWith(
      color: baseColor.withValues(alpha: baseColor.a * arrivalAlpha),
    );
    if (splitIdx == 0) {
      return TextSpan(text: text, style: fadedStyle, recognizer: recognizer);
    }
    return TextSpan(
      children: [
        TextSpan(text: text.substring(0, splitIdx), style: style, recognizer: recognizer),
        TextSpan(text: text.substring(splitIdx), style: fadedStyle, recognizer: recognizer),
      ],
    );
  }

  InlineSpan _buildSpan(
    md.Node node,
    TextStyle currentStyle,
    LxColors colors,
    double arrivalAlpha, {
    required _OffsetTracker tracker,
  }) {
    if (node is md.Text) {
      final start = tracker.take(node.text.length);
      return _buildTextWithArrival(node.text, currentStyle, start, arrivalAlpha, null);
    }
    if (node is! md.Element) {
      return const TextSpan(text: '');
    }

    switch (node.tag) {
      case 'strong':
        final next = currentStyle.copyWith(fontWeight: FontWeight.w600);
        return TextSpan(
          style: next,
          children: _buildChildren(node.children, next, colors, arrivalAlpha, tracker: tracker),
        );
      case 'em':
        final next = currentStyle.copyWith(fontStyle: FontStyle.italic);
        return TextSpan(
          style: next,
          children: _buildChildren(node.children, next, colors, arrivalAlpha, tracker: tracker),
        );
      case 'del':
        final next = currentStyle.copyWith(decoration: TextDecoration.lineThrough);
        return TextSpan(
          style: next,
          children: _buildChildren(node.children, next, colors, arrivalAlpha, tracker: tracker),
        );
      case 'code':
        tracker.take(node.textContent.length);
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
          final start = tracker.take(href.length);
          return _buildTextWithArrival(href, linkStyle, start, arrivalAlpha, recognizer);
        }
        return TextSpan(
          style: linkStyle,
          recognizer: recognizer,
          children: _buildChildren(
            children,
            linkStyle,
            colors,
            arrivalAlpha,
            tracker: tracker,
            overrideRecognizer: recognizer,
          ),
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
          children: _buildChildren(node.children, currentStyle, colors, arrivalAlpha, tracker: tracker),
        );
    }
  }

  List<InlineSpan> _buildChildren(
    List<md.Node>? nodes,
    TextStyle style,
    LxColors colors,
    double arrivalAlpha, {
    required _OffsetTracker tracker,
    TapGestureRecognizer? overrideRecognizer,
  }) {
    if (nodes == null || nodes.isEmpty) return const [];
    return [
      for (final child in nodes)
        if (overrideRecognizer != null && child is md.Text)
          _buildTextWithArrival(
            child.text,
            style,
            tracker.take(child.text.length),
            arrivalAlpha,
            overrideRecognizer,
          )
        else
          _buildSpan(child, style, colors, arrivalAlpha, tracker: tracker),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final blockStart = widget.cursor.offset;
    final tracker = _OffsetTracker(blockStart);
    final hasPendingArrival = widget.cursor.arrivalFromOffset < widget.cursor.totalChars;

    if (!hasPendingArrival || widget.cursor.arrivalAnimation.value >= 0.999) {
      _disposeRecognizers();
      final tree = TextSpan(
        style: widget.baseStyle,
        children: _buildChildren(widget.nodes, widget.baseStyle, colors, 1.0, tracker: tracker),
      );
      widget.cursor.offset = tracker.pos;
      return Text.rich(tree);
    }

    // 预先计算字符跨度后在 AnimatedBuilder 内动态刷新尾段透明度，避免重复游标位移。
    final previewTracker = _OffsetTracker(blockStart);
    _disposeRecognizers();
    _buildChildren(widget.nodes, widget.baseStyle, colors, 1.0, tracker: previewTracker);
    widget.cursor.offset = previewTracker.pos;

    return AnimatedBuilder(
      animation: widget.cursor.arrivalAnimation,
      builder: (context, _) {
        _disposeRecognizers();
        final t = widget.cursor.arrivalAnimation.value;
        final alpha = 0.2 + 0.8 * t;
        final localTracker = _OffsetTracker(blockStart);
        return Text.rich(
          TextSpan(
            style: widget.baseStyle,
            children: _buildChildren(
              widget.nodes,
              widget.baseStyle,
              colors,
              alpha,
              tracker: localTracker,
            ),
          ),
        );
      },
    );
  }
}

class _OffsetTracker {
  _OffsetTracker(this.pos);
  int pos;

  int take(int len) {
    final start = pos;
    pos += len;
    return start;
  }
}
