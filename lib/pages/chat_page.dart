import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api/agent_api.dart';
import '../api/attachment_api.dart';
import '../api/http_client.dart';
import '../api/options_api.dart';
import '../api/sse_client.dart';
import '../services/lingxi_services.dart';
import '../state/chat_turn_store.dart';
import '../state/session_options.dart';
import '../theme/lx_theme.dart';
import '../utils/attachment_display.dart';
import '../widgets/assistant_turn_view.dart';
import '../widgets/card_deck.dart';
import '../widgets/lx_composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/thinking_block.dart';
import '../widgets/tool_call_row.dart';
import 'pair_page.dart';

/// 聊天主页面：
/// - 原生 SSE (`GET /a/completion/{sessionId}/events`) 实时流式推送；
/// - 由 [ChatTurnStore] 统一承接历史 `turnViews` 与实时 `TURN_SNAPSHOT` / `BLOCK_UPSERT` / 流式帧；
/// - `ListView.builder(reverse: true)` 天然保持初始位置在底部；
/// - PC 风格输入卡片、7 项遥控选项、审批/多选叠卡、工具调用折叠与行级 diff。
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.services,
    required this.sessionId,
  });

  final LingXiServices services;
  final String sessionId;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> with WidgetsBindingObserver {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();
  final ChatTurnStore _store = ChatTurnStore();
  late final SessionOptionsController _options;

  SessionSseClient? _sseClient;
  StreamHealthState _streamHealth = StreamHealthState.idle;

  String _sessionName = '';
  String? _workspaceId;

  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasMore = false;
  String? _olderCursor;

  bool _sending = false;
  bool _stopping = false;
  bool _resuming = false;
  bool _showBackToBottom = false;
  bool _followingBottom = true;
  bool _followJumpScheduled = false;

  final List<ComposerAttachment> _attachments = [];

  Timer? _reconcileTimer;
  Timer? _fallbackPollTimer;
  bool _refreshInFlight = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _options = SessionOptionsController(widget.services.optionsApi);
    _scrollController.addListener(_onScroll);
    _initSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconcileTimer?.cancel();
    _fallbackPollTimer?.cancel();
    _sseClient?.close();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _inputController.dispose();
    _options.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_streamHealth != StreamHealthState.ready) {
        _sseClient?.reconnect();
      }
      _refresh();
    }
  }

  @override
  void didChangeMetrics() {
    if (_followingBottom) {
      _scheduleFollowBottom();
    }
  }

  Future<void> _initSession() async {
    if (widget.services.configStore.config == null) {
      _goPair();
      return;
    }

    _startSse();
    await Future.wait([
      _refresh(anchor: true),
      _options.load(),
    ]);
    if (mounted) setState(() => _loading = false);
  }

  void _startSse() {
    _sseClient?.close();
    final client = SessionSseClient(
      configStore: widget.services.configStore,
      sessionId: widget.sessionId,
      tokenRenewer: widget.services.remoteAuth.renewToken,
      onHealthChange: (state) {
        if (!mounted) return;
        setState(() => _streamHealth = state);
        if (state == StreamHealthState.ready) {
          _stopFallbackPolling();
        } else if (state == StreamHealthState.failed || state == StreamHealthState.reconnecting) {
          _startFallbackPolling();
        }
      },
      onResubscribed: () {
        // 断线期间后端不补发事件，重连就绪后立即拉取权威历史对齐。
        _refresh();
      },
      onUnauthorized: () async {
        if (mounted) _goPair(expired: true);
      },
      onEvent: _handleSseEvent,
    );
    _sseClient = client;
    client.start();
  }

  void _startFallbackPolling() {
    if (_fallbackPollTimer != null) return;
    _fallbackPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _refresh();
    });
  }

  void _stopFallbackPolling() {
    _fallbackPollTimer?.cancel();
    _fallbackPollTimer = null;
  }

  void _handleSseEvent(RawSseEvent raw) {
    if (raw.event == 'SESSION_RENAMED') {
      final newName = raw.data?['name']?.toString();
      final eventSid = raw.data?['sessionId']?.toString();
      if (newName != null &&
          newName.isNotEmpty &&
          (eventSid == null || eventSid == widget.sessionId)) {
        setState(() => _sessionName = newName);
      }
      return;
    }

    late SseApplyEffect effect;
    setState(() {
      effect = _store.applySseEvent(raw, widget.sessionId);
    });
    _scheduleFollowBottom();
    if (effect.shouldReconcile) {
      _scheduleReconcile();
    }
    if (effect.errorMessage != null && effect.errorMessage!.isNotEmpty) {
      _showToast(effect.errorMessage!);
    }
  }

  void _scheduleFollowBottom() {
    if (!_followingBottom || _followJumpScheduled) return;
    _followJumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followJumpScheduled = false;
      if (!mounted || !_followingBottom || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (max > 0 && (_scrollController.position.pixels - max).abs() > 1) {
        _scrollController.jumpTo(max);
      }
    });
  }

  void _anchorToBottom({int remainingPasses = 3}) {
    _followingBottom = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_followingBottom || !_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      if (max > 0) {
        _scrollController.jumpTo(max);
      }
      if (remainingPasses > 1) {
        _anchorToBottom(remainingPasses: remainingPasses - 1);
      }
    });
  }

  void _scheduleReconcile() {
    _reconcileTimer?.cancel();
    _reconcileTimer = Timer(const Duration(milliseconds: 90), () {
      _refresh();
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final distFromBottom = pos.maxScrollExtent - pos.pixels;
    if (distFromBottom <= 8) {
      _followingBottom = true;
    }
    final farFromBottom = pos.maxScrollExtent > 0 && distFromBottom > 96;
    if (farFromBottom != _showBackToBottom) {
      setState(() => _showBackToBottom = farFromBottom);
    }
    if (pos.pixels <= 120 && _hasMore && !_loadingOlder) {
      _loadOlder();
    }
  }

  Future<void> _scrollToBottom({bool animated = false}) async {
    _followingBottom = true;
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.maxScrollExtent;
    if (animated) {
      await _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  Future<void> _refresh({bool anchor = false}) async {
    if (_refreshInFlight) return;
    _refreshInFlight = true;
    try {
      final page = await widget.services.sessionApi.listMessages(widget.sessionId, size: 40);
      final session = await widget.services.sessionApi.findSession(widget.sessionId).catchError((_) => null);

      if (!mounted) return;
      setState(() {
        if (anchor && _olderCursor == null && !_hasMore) {
          _olderCursor = page.nextCursor;
          _hasMore = page.hasMore;
        }
        _store.applyMessagePage(page);
        if (session != null) {
          if (session.runStatus != null) _store.setRunStatus(session.runStatus!);
          if (session.name != null) _sessionName = session.name!;
          if (session.workspaceId != null) _workspaceId = session.workspaceId;
        }
      });

      if (anchor) {
        _anchorToBottom();
      } else {
        _scheduleFollowBottom();
      }
    } catch (error) {
      if (!mounted) return;
      if (error is ApiError && error.kind == ApiErrorKind.unauthorized) {
        _goPair(expired: true);
      }
    } finally {
      _refreshInFlight = false;
    }
  }

  Future<void> _loadOlder() async {
    if (!_hasMore || _loadingOlder || _olderCursor == null) return;
    final hadClients = _scrollController.hasClients;
    final prevMax = hadClients ? _scrollController.position.maxScrollExtent : 0.0;
    final prevPixels = hadClients ? _scrollController.position.pixels : 0.0;
    setState(() => _loadingOlder = true);
    try {
      final page = await widget.services.sessionApi.listMessages(
        widget.sessionId,
        cursor: _olderCursor,
        size: 40,
      );
      if (!mounted) return;
      setState(() {
        _olderCursor = page.nextCursor;
        _hasMore = page.hasMore;
        _store.applyMessagePage(page);
      });
      if (hadClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollController.hasClients) return;
          final delta = _scrollController.position.maxScrollExtent - prevMax;
          if (delta > 0) {
            _scrollController.jumpTo(prevPixels + delta);
          }
        });
      }
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _pickImage() async {
    final remaining = maxImageAttachments - _attachments.where((a) => a.isImage).length;
    if (remaining <= 0) {
      _showToast('每条消息最多上传 $maxImageAttachments 张图片');
      return;
    }
    final files = await _imagePicker.pickMultiImage(imageQuality: 85, limit: remaining);
    if (files.isEmpty || !mounted) return;
    await _uploadImages(files.take(remaining).toList());
  }

  /// 上传图片到草稿目录：字节先落盘，发送时只回传标识。失败即停，已成功的留在附件条里。
  Future<void> _uploadImages(List<XFile> files) async {
    for (final file in files) {
      try {
        final uploaded = await widget.services.draftApi.uploadDraftImage(
          widget.sessionId,
          file.path,
          fileName: file.name,
        );
        if (!mounted) return;
        setState(() {
          _attachments.add(
            ComposerAttachment(
              id: uploaded.id,
              kind: 'image',
              name: uploaded.name ?? file.name,
              previewUrl: widget.services.draftApi.draftImageUrl(widget.sessionId, uploaded.id),
            ),
          );
        });
      } catch (error) {
        if (mounted) _showToast(describeError(error));
        return;
      }
    }
  }

  /// 选任意文件：图片仍走草稿图片通道，文档与纯文本走会话附件通道（后端才是格式权威）。
  Future<void> _pickFiles() async {
    final remaining = maxDocumentAttachments - _attachments.where((a) => !a.isImage).length;
    if (remaining <= 0) {
      _showToast('每条消息最多附带 $maxDocumentAttachments 个文档附件');
      return;
    }
    List<XFile> picked;
    try {
      picked = await openFiles();
    } catch (_) {
      if (mounted) _showToast('打不开文件选择器，请重试');
      return;
    }
    if (picked.isEmpty || !mounted) return;
    if (picked.length > remaining) {
      _showToast('每条消息最多附带 $maxDocumentAttachments 个文档附件');
    }
    await _uploadFiles(picked.take(remaining).toList());
  }

  Future<void> _uploadFiles(List<XFile> files) async {
    for (final file in files) {
      final path = file.path;
      if (path.isEmpty) {
        _showToast('读不到 ${file.name}，请换一个位置再试');
        continue;
      }
      if (isImageFileName(file.name)) {
        if (_attachments.where((a) => a.isImage).length >= maxImageAttachments) {
          _showToast('每条消息最多上传 $maxImageAttachments 张图片');
          continue;
        }
        await _uploadImages([file]);
        continue;
      }
      try {
        final uploaded = await widget.services.attachmentApi.upload(
          widget.sessionId,
          path,
          fileName: file.name,
        );
        if (!mounted) return;
        setState(() {
          _attachments.add(
            ComposerAttachment(
              id: uploaded.id,
              kind: uploaded.kind,
              name: uploaded.name,
              sizeBytes: uploaded.sizeBytes,
            ),
          );
        });
      } catch (error) {
        if (mounted) _showToast(describeError(error));
        return;
      }
    }
  }

  /// 打开输入区的文件附件：交给系统浏览器/默认程序，图片不走这里（点缩略图看大图就行）。
  Future<void> _openComposerAttachment(ComposerAttachment attachment) async {
    if (attachment.isImage) return;
    final url = widget.services.attachmentApi.attachmentUrl(widget.sessionId, attachment.id);
    if (url.isEmpty) return;
    try {
      final opened = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!opened && mounted) _showToast('没有可打开该文件的应用');
    } catch (_) {
      if (mounted) _showToast('打开附件失败，请重试');
    }
  }

  String _composeInput(String raw) {
    final skill = _options.skillName;
    if (skill.isEmpty) return raw;
    return '请使用 Skill 完成工作，Skill 名称：$skill\n$raw';
  }

  Future<void> _send() async {
    final raw = _inputController.text.trim();
    final imageIds = [for (final attachment in _attachments) if (attachment.isImage) attachment.id];
    final attachmentIds = [
      for (final attachment in _attachments)
        if (!attachment.isImage) attachment.id,
    ];
    if ((raw.isEmpty && imageIds.isEmpty && attachmentIds.isEmpty) || _sending) return;

    final commandId = newCommandId();
    final fullInput = _composeInput(raw);
    final imageUrls = _attachments
        .where((a) => a.isImage)
        .map((a) => a.previewUrl ?? '')
        .where((url) => url.isNotEmpty)
        .toList();
    final fileAttachments = [
      for (final attachment in _attachments)
        if (!attachment.isImage)
          MessageAttachmentVO(
            id: attachment.id,
            name: attachment.name,
            extension: fileExtension(attachment.name),
            kind: attachment.kind,
            sizeBytes: attachment.sizeBytes,
          ),
    ];
    final wasIdle = _store.runStatus != 'RUNNING';

    setState(() {
      _sending = true;
      _followingBottom = true;
      if (wasIdle) {
        _store.addOptimisticUserMessage(
          commandId: commandId,
          text: fullInput,
          imageUrls: imageUrls,
          attachments: fileAttachments,
        );
      }
    });
    _anchorToBottom();

    try {
      // 确保 SSE 已完成 READY 握手再发命令，避免首帧事件在入桶前丢失。
      await _sseClient?.waitUntilReady(const Duration(seconds: 3));
      final receipt = await widget.services.agentApi.acceptCommand(
        sessionId: widget.sessionId,
        input: fullInput,
        commandId: commandId,
        mode: _options.mode,
        draftImageIds: imageIds,
        attachmentIds: attachmentIds,
      );
      if (!mounted) return;
      _inputController.clear();
      setState(() {
        _attachments.clear();
      });
      _options.setSubmitMode(SubmitMode.auto);
      if (receipt.pending) {
        _showToast('已加入待发送队列');
      }
      await _refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _store.removeOptimisticUserMessage(commandId);
        if (wasIdle) _store.setRunStatus('IDLE');
      });
      _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _stop() async {
    if (_stopping) return;
    setState(() => _stopping = true);
    try {
      await widget.services.agentApi.stopSession(widget.sessionId);
      if (mounted) _showToast('已请求停止');
      await _refresh();
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  Future<void> _resume() async {
    if (_resuming) return;
    setState(() => _resuming = true);
    try {
      await widget.services.agentApi.resumeSession(widget.sessionId);
      if (mounted) _showToast('已继续执行');
      await _refresh();
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _resuming = false);
    }
  }

  Future<void> _switchWorkspace(String workspaceId) async {
    if (workspaceId == _workspaceId) return;
    try {
      final session = await widget.services.sessionApi.createSession(workspaceId: workspaceId);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ChatPage(services: widget.services, sessionId: session.id),
        ),
      );
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    }
  }

  String _resolveImageUrl(String src) {
    return widget.services.httpClient.absoluteUrl(src, withToken: true);
  }

  /// 会话附件地址（图片内联预览、文件下载共用同一个接口）。
  String _resolveAttachmentUrl(String attachmentId) {
    return widget.services.attachmentApi.attachmentUrl(widget.sessionId, attachmentId);
  }

  void _goPair({bool expired = false}) {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => PairPage(services: widget.services, expired: expired),
      ),
      (_) => false,
    );
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final running = _store.runStatus == 'RUNNING';
    final suspended = _store.runStatus == 'SUSPENDED';

    return ListenableBuilder(
      listenable: _options,
      builder: (context, _) {
        final workspaceName = _options.workspaceLabel(_workspaceId);
        final rendered = _store.buildRenderItems();

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _sessionName.isNotEmpty ? _sessionName : '对话',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                if (workspaceName.isNotEmpty)
                  Text(
                    workspaceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                  ),
              ],
            ),
            actions: [
              if (running || suspended)
                Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: running ? colors.accentSoft : colors.warningSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    running ? '执行中' : '已挂起',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: running ? colors.textPrimary : colors.warning,
                    ),
                  ),
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: colors.borderSubtle),
            ),
          ),
          body: Column(
            children: [
              if (_streamHealth == StreamHealthState.reconnecting ||
                  _streamHealth == StreamHealthState.failed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  color: _streamHealth == StreamHealthState.failed
                      ? colors.dangerSoft
                      : colors.warningSoft,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _streamHealth == StreamHealthState.failed
                              ? '实时事件流已断开'
                              : '实时事件流重连中…',
                          style: TextStyle(
                            fontSize: 12,
                            color: _streamHealth == StreamHealthState.failed
                                ? colors.danger
                                : colors.warning,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _sseClient?.reconnect(),
                        child: Text(
                          '重连',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    if (_loading && rendered.isEmpty)
                      Center(
                        child: CircularProgressIndicator(strokeWidth: 2, color: colors.accent),
                      )
                    else if (rendered.isEmpty)
                      Center(
                        child: Text(
                          '还没有消息，发一条试试',
                          style: TextStyle(fontSize: 14, color: colors.textMuted),
                        ),
                      )
                    else
                      NotificationListener<ScrollNotification>(
                        onNotification: (notification) {
                          if (notification is ScrollUpdateNotification &&
                              notification.dragDetails != null) {
                            final m = notification.metrics;
                            _followingBottom = (m.maxScrollExtent - m.pixels) <= 32;
                          }
                          return false;
                        },
                        child: ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                          itemCount: rendered.length + (_hasMore ? 1 : 0),
                          itemBuilder: (_, index) {
                            if (_hasMore && index == 0) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: Text(
                                    _loadingOlder ? '加载更早的消息…' : '下拉加载更早的消息',
                                    style: TextStyle(fontSize: 12, color: colors.textFaint),
                                  ),
                                ),
                              );
                            }
                            final item = rendered[index - (_hasMore ? 1 : 0)];
                            return _buildItemWidget(item);
                          },
                        ),
                      ),
                    if (_showBackToBottom && rendered.isNotEmpty)
                      Positioned(
                        right: 16,
                        bottom: 12,
                        child: GestureDetector(
                          onTap: () => _scrollToBottom(animated: true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: colors.borderDefault),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.arrow_downward_rounded,
                                  size: 14,
                                  color: colors.textPrimary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '回到底部',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              LxComposer(
                controller: _inputController,
                options: _options,
                attachments: _attachments,
                running: running,
                suspended: suspended,
                sending: _sending,
                stopping: _stopping,
                resuming: _resuming,
                workspaceName: workspaceName,
                onSend: _send,
                onStop: _stop,
                onResume: _resume,
                onPickImage: _pickImage,
                onPickFiles: _pickFiles,
                onRemoveAttachment: (id) {
                  setState(() => _attachments.removeWhere((a) => a.id == id));
                },
                onOpenAttachment: _openComposerAttachment,
                onSwitchWorkspace: _switchWorkspace,
                onOptionError: (err) => _showToast(describeError(err)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildItemWidget(ChatRenderItem item) {
    final colors = context.lx;
    return switch (item) {
      UserMessageRenderItem(:final message) => MessageBubble(
          key: ValueKey(item.key),
          message: message,
          resolveImageUrl: _resolveImageUrl,
          resolveAttachmentUrl: _resolveAttachmentUrl,
        ),
      AssistantTurnRenderItem() => AssistantTurnView(
          key: ValueKey(item.key),
          turn: item,
          sessionId: widget.sessionId,
          toolCallApi: widget.services.toolCallApi,
          resolveImageUrl: _resolveImageUrl,
          onCardDecided: () => _refresh(),
        ),
      ToolRenderItem(:final toolCall) => ToolCallRow(
          key: ValueKey(item.key),
          toolCall: toolCall,
        ),
      CardsRenderItem(:final cards) => CardDeck(
          key: ValueKey(item.key),
          cards: cards,
          toolCallApi: widget.services.toolCallApi,
          sessionId: widget.sessionId,
          resolveImageUrl: _resolveImageUrl,
          onDecided: () => _refresh(),
        ),
      NoticeRenderItem(:final text) => Container(
          key: ValueKey(item.key),
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceSunken,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Text(
            text,
            style: TextStyle(fontSize: 12.5, color: colors.textMuted),
          ),
        ),
      ThinkingRenderItem(:final text, :final streaming) => ThinkingBlock(
          key: ValueKey(item.key),
          text: text,
          streaming: streaming,
        ),
      MessageRenderItem(:final message) => MessageBubble(
          key: ValueKey(item.key),
          message: message,
          resolveImageUrl: _resolveImageUrl,
          resolveAttachmentUrl: _resolveAttachmentUrl,
        ),
    };
  }
}
