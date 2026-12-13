import 'package:material_ui/material_ui.dart';
import '../api/options_api.dart';
import '../state/session_options.dart';
import '../theme/lx_theme.dart';
import '../utils/attachment_display.dart';
import 'image_lightbox.dart';

/// 输入区已上传的附件引用。
///
/// 图片走草稿图片通道（可回填到草稿），文档与纯文本走会话附件通道，
/// 两条通道的标识在发送时分别作为 `draftImageIds` 与 `attachmentIds` 回传。
class ComposerAttachment {
  const ComposerAttachment({
    required this.id,
    required this.kind,
    required this.name,
    this.sizeBytes = 0,
    this.previewUrl,
  });

  final String id;

  /// 附件大类：`image` / `document` / `text`。
  final String kind;
  final String name;
  final int sizeBytes;

  /// 仅图片：草稿图片的服务端地址。
  final String? previewUrl;

  bool get isImage => kind == 'image';
}

/// 还原 PC 端 `ChatInputArea.vue` 的输入卡片：
/// 浮起圆角卡片（`fieldBg` + 聚焦描边）、顶部附件/模式/技能条、自适应多行输入、
/// 底部双侧工具栏（`+` 菜单 / 思考档位 / 访问权限 · 模型选择器 / PC 圆形发送停止按钮）。
class LxComposer extends StatefulWidget {
  const LxComposer({
    super.key,
    required this.controller,
    required this.options,
    required this.attachments,
    required this.running,
    required this.suspended,
    required this.sending,
    required this.stopping,
    required this.resuming,
    required this.workspaceName,
    required this.onSend,
    required this.onStop,
    required this.onResume,
    required this.onPickImage,
    required this.onPickFiles,
    required this.onRemoveAttachment,
    required this.onOpenAttachment,
    required this.onSwitchWorkspace,
    required this.onOptionError,
  });

  final TextEditingController controller;
  final SessionOptionsController options;
  final List<ComposerAttachment> attachments;
  final bool running;
  final bool suspended;
  final bool sending;
  final bool stopping;
  final bool resuming;
  final String workspaceName;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onResume;
  final VoidCallback onPickImage;
  final VoidCallback onPickFiles;
  final ValueChanged<String> onRemoveAttachment;
  final ValueChanged<ComposerAttachment> onOpenAttachment;
  final ValueChanged<String> onSwitchWorkspace;
  final ValueChanged<Object> onOptionError;

  @override
  State<LxComposer> createState() => _LxComposerState();
}

class _LxComposerState extends State<LxComposer> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;
  bool _hasText = false;

  int get _imageCount => widget.attachments.where((a) => a.isImage).length;
  int get _fileCount => widget.attachments.length - _imageCount;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.trim().isNotEmpty;
    _focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() => _focused = _focusNode.hasFocus);
  }

  void _onTextChanged() {
    final next = widget.controller.text.trim().isNotEmpty;
    if (next != _hasText && mounted) setState(() => _hasText = next);
  }

  Future<void> _runOption(Future<void> Function() task) async {
    try {
      await task();
    } catch (error) {
      widget.onOptionError(error);
    }
  }

  void _openPlusMenu() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        final colors = sheetCtx.lx;
        final opts = widget.options;
        final enabledMcps = opts.mcps.where((m) => m.status == 1).length;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                _PlusMenuItem(
                  icon: Icons.add_photo_alternate_outlined,
                  title: '上传图片附件',
                  subtitle: '已选 $_imageCount / $maxImageAttachments 张',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onPickImage();
                  },
                ),
                _PlusMenuItem(
                  icon: Icons.attach_file_rounded,
                  title: '上传文件附件',
                  subtitle: '已选 $_fileCount / $maxDocumentAttachments 个',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onPickFiles();
                  },
                ),
                _PlusMenuItem(
                  icon: Icons.tune_rounded,
                  title: '发送模式',
                  subtitle: opts.mode.label,
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _openModeSheet();
                  },
                ),
                _PlusMenuItem(
                  icon: Icons.auto_awesome_outlined,
                  title: '技能（Skill）',
                  subtitle: opts.skillName.isNotEmpty ? opts.skillName : '不使用',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _openSkillSheet();
                  },
                ),
                _PlusMenuItem(
                  icon: Icons.extension_outlined,
                  title: 'MCP 服务',
                  subtitle: '已启用 $enabledMcps / ${opts.mcps.length}',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _openMcpSheet();
                  },
                ),
                _PlusMenuItem(
                  icon: Icons.folder_outlined,
                  title: '切换工作区',
                  subtitle: widget.workspaceName.isNotEmpty ? widget.workspaceName : '未绑定',
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _openWorkspaceSheet();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openModeSheet() {
    _showChoiceSheet<SubmitMode>(
      title: '本次发送模式',
      current: widget.options.mode,
      items: [
        for (final m in SubmitMode.values)
          _SheetOption(value: m, label: m.label, detail: m.detail),
      ],
      onSelect: (m) => widget.options.setSubmitMode(m),
    );
  }

  void _openPermissionSheet() {
    _showChoiceSheet<PermissionMode>(
      title: '权限档位（电脑端设置）',
      current: widget.options.permissionMode,
      items: [
        for (final p in PermissionMode.values)
          _SheetOption(value: p, label: p.label, detail: p.detail),
      ],
      onSelect: (p) => _runOption(() => widget.options.selectPermission(p)),
    );
  }

  void _openEffortSheet() {
    final available = widget.options.effortOptions;
    _showChoiceSheet<ReasoningEffort>(
      title: '思考等级（电脑端设置）',
      current: widget.options.reasoningEffort,
      emptyText: '当前模型不支持调整思考等级',
      items: [
        for (final e in available) _SheetOption(value: e, label: e.label),
      ],
      onSelect: (e) => _runOption(() => widget.options.selectEffort(e)),
    );
  }

  void _openModelSheet() {
    _showChoiceSheet<String>(
      title: '模型（电脑端设置）',
      current: widget.options.modelId,
      emptyText: '电脑端还没有配置模型',
      items: [
        for (final m in widget.options.models)
          _SheetOption(
            value: m.id,
            label: m.modelName ?? m.id,
            detail: m.providerName,
          ),
      ],
      onSelect: (id) => _runOption(() => widget.options.selectModel(id)),
    );
  }

  void _openSkillSheet() {
    _showChoiceSheet<String>(
      title: '使用技能',
      current: widget.options.skillName,
      emptyText: '电脑端没有可用技能',
      items: [
        const _SheetOption(value: '', label: '不使用技能', detail: '按普通提问发送'),
        for (final s in widget.options.skills)
          _SheetOption(value: s.name, label: s.name, detail: s.description),
      ],
      onSelect: (name) => widget.options.setSkillName(name),
    );
  }

  void _openWorkspaceSheet() {
    _showChoiceSheet<String>(
      title: '工作区（切换会进入该工作区的会话）',
      current: '',
      emptyText: '电脑端还没有添加工作区',
      items: [
        for (final w in widget.options.workspaces)
          _SheetOption(value: w.id, label: w.name ?? w.id, detail: w.workDir),
      ],
      onSelect: widget.onSwitchWorkspace,
    );
  }

  void _openMcpSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: widget.options,
          builder: (_, _) {
            final colors = sheetCtx.lx;
            final mcps = widget.options.mcps;
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.65,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                      child: Text(
                        'MCP 服务（点击切换启停）',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Divider(height: 1, color: colors.borderSubtle),
                    if (mcps.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            '电脑端没有配置 MCP 服务',
                            style: TextStyle(fontSize: 13, color: colors.textMuted),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: mcps.length,
                          separatorBuilder: (_, _) =>
                              Divider(height: 1, color: colors.borderSubtle),
                          itemBuilder: (_, idx) {
                            final item = mcps[idx];
                            final enabled = item.status == 1;
                            return SwitchListTile(
                              value: enabled,
                              activeThumbColor: colors.accent,
                              title: Text(
                                item.name ?? item.id,
                                style: TextStyle(fontSize: 14, color: colors.textPrimary),
                              ),
                              subtitle: item.description?.isNotEmpty == true
                                  ? Text(
                                      item.description!,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: colors.textMuted),
                                    )
                                  : null,
                              onChanged: (next) => _runOption(
                                () => widget.options.toggleMcp(item.id, next),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showChoiceSheet<T>({
    required String title,
    required T current,
    required List<_SheetOption<T>> items,
    required ValueChanged<T> onSelect,
    String emptyText = '暂无可选项',
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        final colors = sheetCtx.lx;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.65,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.borderSubtle),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        emptyText,
                        style: TextStyle(fontSize: 13, color: colors.textMuted),
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: colors.borderSubtle),
                      itemBuilder: (_, idx) {
                        final opt = items[idx];
                        final selected = opt.value == current;
                        return ListTile(
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            onSelect(opt.value);
                          },
                          title: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                              color: colors.textPrimary,
                            ),
                          ),
                          subtitle: opt.detail?.isNotEmpty == true
                              ? Text(
                                  opt.detail!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: colors.textMuted),
                                )
                              : null,
                          trailing: selected
                              ? Icon(Icons.check_rounded, size: 18, color: colors.accent)
                              : null,
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final opts = widget.options;
    final canSend = !widget.sending && (_hasText || widget.attachments.isNotEmpty);
    final isFullAccess = opts.permissionMode == PermissionMode.fullAccess;
    final imageAttachments = widget.attachments.where((a) => a.isImage).toList();
    final imageUrls = [
      for (final attachment in imageAttachments)
        if ((attachment.previewUrl ?? '').isNotEmpty) attachment.previewUrl!,
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        6,
        12,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: colors.fieldBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: _focused ? colors.fieldBorderFocus : colors.borderDefault,
            width: 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部附件缩略图条 + 非默认模式 / 技能内联徽章
            if (widget.attachments.isNotEmpty ||
                opts.mode != SubmitMode.auto ||
                opts.skillName.isNotEmpty) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (opts.mode != SubmitMode.auto)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _InlineTagChip(
                          label: opts.mode.label,
                          onRemove: () => opts.setSubmitMode(SubmitMode.auto),
                        ),
                      ),
                    if (opts.skillName.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _InlineTagChip(
                          label: 'Skill: ${opts.skillName}',
                          onRemove: () => opts.setSkillName(''),
                        ),
                      ),
                    for (final attachment in widget.attachments)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _AttachmentChip(
                          attachment: attachment,
                          imageUrls: imageUrls,
                          imageIndex: imageAttachments.indexOf(attachment),
                          onOpen: () => widget.onOpenAttachment(attachment),
                          onRemove: () => widget.onRemoveAttachment(attachment.id),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            // 多行自适应输入框
            TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              enabled: !widget.sending,
              minLines: 1,
              maxLines: 5,
              textInputAction: TextInputAction.newline,
              style: TextStyle(fontSize: 14, height: 1.5, color: colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                hintText: '说点什么…',
                hintStyle: TextStyle(fontSize: 14, color: colors.fieldPlaceholder),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              ),
            ),

            const SizedBox(height: 8),

            // 底部双侧工具栏（对齐 PC ChatInputArea.vue）
            Row(
              children: [
                // 左侧工具组：+ 菜单、思考档位、访问档位
                _ToolbarButton(
                  onTap: _openPlusMenu,
                  child: Icon(Icons.add_rounded, size: 18, color: colors.textMuted),
                ),
                const SizedBox(width: 4),
                _ToolbarButton(
                  onTap: _openEffortSheet,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_awesome_outlined, size: 13, color: colors.textMuted),
                      const SizedBox(width: 4),
                      Text(
                        opts.reasoningEffort.label,
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                _ToolbarButton(
                  onTap: _openPermissionSheet,
                  backgroundColor: isFullAccess ? colors.warningSoft : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        opts.permissionMode.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: isFullAccess ? colors.warning : colors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_up_rounded,
                        size: 14,
                        color: isFullAccess ? colors.warning : colors.textMuted,
                      ),
                    ],
                  ),
                ),

                // 右侧工具组：模型选择 + 主行动圆形按钮（发送/停止/继续）
                const SizedBox(width: 6),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _ToolbarButton(
                      onTap: _openModelSheet,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              opts.modelLabel.isNotEmpty ? opts.modelLabel : '默认模型',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 14,
                            color: colors.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),

                // 若当前在运行且输入框为空，主圆钮直接承接「停止」；若挂起且为空承接「继续」；
                // 若用户输入了新消息，则可随时入队发送，同时旁边保留紧凑停止/继续钮。
                if (widget.running && !canSend)
                  _CircleActionButton(
                    onTap: widget.stopping ? null : widget.onStop,
                    backgroundColor: colors.dangerSoft,
                    borderColor: colors.danger,
                    child: widget.stopping
                        ? SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 1.8, color: colors.danger),
                          )
                        : Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: colors.danger,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                  )
                else if (widget.suspended && !canSend)
                  _CircleActionButton(
                    onTap: widget.resuming ? null : widget.onResume,
                    backgroundColor: colors.accent,
                    child: widget.resuming
                        ? SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 1.8,
                              color: colors.textOnAccent,
                            ),
                          )
                        : Icon(Icons.play_arrow_rounded, size: 18, color: colors.textOnAccent),
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.running) ...[
                        _CircleActionButton(
                          onTap: widget.stopping ? null : widget.onStop,
                          backgroundColor: colors.dangerSoft,
                          borderColor: colors.danger,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: colors.danger,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      _CircleActionButton(
                        onTap: canSend ? widget.onSend : null,
                        backgroundColor:
                            canSend ? colors.accent : colors.accent.withValues(alpha: 0.35),
                        child: widget.sending
                            ? SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: colors.textOnAccent,
                                ),
                              )
                            : Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                                color: colors.textOnAccent,
                              ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 附件条上的一格：图片显示缩略图（点开看大图），文档/文本显示文件名卡片（点开用系统程序打开）。
class _AttachmentChip extends StatelessWidget {
  const _AttachmentChip({
    required this.attachment,
    required this.imageUrls,
    required this.imageIndex,
    required this.onOpen,
    required this.onRemove,
  });

  final ComposerAttachment attachment;

  /// 本批图片的完整地址列表：点开后可以左右滑着看。
  final List<String> imageUrls;
  final int imageIndex;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: () {
            if (attachment.isImage && imageUrls.isNotEmpty) {
              showImageLightbox(
                context,
                urls: imageUrls,
                initialIndex: imageIndex.clamp(0, imageUrls.length - 1),
              );
            } else {
              onOpen();
            }
          },
          child: attachment.isImage
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    attachment.previewUrl ?? '',
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 48,
                      height: 48,
                      color: colors.surfaceSunken,
                      child: Icon(Icons.broken_image_outlined, size: 18, color: colors.textMuted),
                    ),
                  ),
                )
              : Container(
                  constraints: const BoxConstraints(maxWidth: 168),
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
                              attachmentMetaText(
                                name: attachment.name,
                                sizeBytes: attachment.sizeBytes,
                              ),
                              style: TextStyle(fontSize: 10, color: colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        Positioned(
          top: -5,
          right: -5,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: colors.surface,
                shape: BoxShape.circle,
                border: Border.all(color: colors.borderDefault),
              ),
              child: Icon(Icons.close, size: 11, color: colors.textPrimary),
            ),
          ),
        ),
      ],
    );
  }
}

class _SheetOption<T> {
  const _SheetOption({required this.value, required this.label, this.detail});

  final T value;
  final String label;
  final String? detail;
}

class _PlusMenuItem extends StatelessWidget {
  const _PlusMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return ListTile(
      onTap: onTap,
      dense: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: Icon(icon, size: 20, color: colors.textSecondary),
      title: Text(title, style: TextStyle(fontSize: 14, color: colors.textPrimary)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.textMuted),
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 18, color: colors.textFaint),
        ],
      ),
    );
  }
}

class _InlineTagChip extends StatelessWidget {
  const _InlineTagChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: Icon(Icons.close_rounded, size: 13, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.onTap,
    required this.child,
    this.backgroundColor,
  });

  final VoidCallback onTap;
  final Widget child;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: backgroundColor ?? Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.onTap,
    required this.backgroundColor,
    required this.child,
    this.borderColor,
  });

  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color? borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: backgroundColor,
          shape: BoxShape.circle,
          border: borderColor != null ? Border.all(color: borderColor!, width: 1.2) : null,
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
  }
}
