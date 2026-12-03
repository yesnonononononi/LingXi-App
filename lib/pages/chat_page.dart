import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../api/agent_api.dart';
import '../api/http_client.dart';
import '../api/options_api.dart';
import '../api/session_api.dart';
import '../api/sse_client.dart';
import '../services/lingxi_services.dart';
import '../state/session_options.dart';
import '../theme/lx_theme.dart';
import '../utils/tool_call_card.dart';
import '../widgets/card_deck.dart';
import '../widgets/lx_composer.dart';
import '../widgets/message_bubble.dart';
import '../widgets/thinking_block.dart';
import '../widgets/tool_call_row.dart';
import 'pair_page.dart';

sealed class _RenderItem {
  const _RenderItem(this.key);
  final String key;
}

class _ToolRenderItem extends _RenderItem {
  const _ToolRenderItem(super.key, this.toolCall);
  final ToolCallVO toolCall;
}

class _CardsRenderItem extends _RenderItem {
  const _CardsRenderItem(super.key, this.cards);
  final List<PromptCard> cards;
}

class _NoticeRenderItem extends _RenderItem {
  const _NoticeRenderItem(super.key, this.text);
  final String text;
}

class _ThinkingRenderItem extends _RenderItem {
  const _ThinkingRenderItem(super.key, this.text, {this.streaming = false});
  final String text;
  final bool streaming;
}

class _MessageRenderItem extends _RenderItem {
  const _MessageRenderItem(super.key, this.message);
  final SessionMessageVO message;
}

/// 聊天主页面：
/// - 原生 SSE (`GET /a/completion/{sessionId}/events`) 实时流式推送；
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
  late final SessionOptionsController _options;

  SessionSseClient? _sseClient;
  StreamHealthState _streamHealth = StreamHealthState.idle;

  List<SessionMessageVO> _messages = const [];
  String _sessionName = '';
  String? _workspaceId;
  String _runStatus = 'IDLE';

  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasMore = false;
  String? _olderCursor;

  bool _sending = false;
  bool _stopping = false;
  bool _resuming = false;
  bool _showBackToBottom = false;

  final List<ComposerAttachment> _attachments = [];

  // SSE 流式增量缓冲（在后端落库追平前实时展示在底部）。
  String _liveThinking = '';
  String _liveText = '';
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
    final data = raw.data;
    final meta = data?['metaData'];
    final eventSessionId = meta is Map ? meta['sessionId']?.toString() : null;
    if (eventSessionId != null && eventSessionId.isNotEmpty && eventSessionId != widget.sessionId) {
      return;
    }

    switch (raw.event) {
      case 'EXECUTION_STARTED':
      case 'EXECUTION_RESUME':
        setState(() {
          _runStatus = 'RUNNING';
          _liveThinking = '';
          _liveText = '';
        });
      case 'PARTIAL_THINKING':
        final delta = data?['content']?.toString() ?? '';
        if (delta.isNotEmpty) {
          setState(() {
            _runStatus = 'RUNNING';
            _liveThinking += delta;
          });
        }
      case 'PARTIAL_TEXT':
        final delta = data?['content']?.toString() ?? '';
        if (delta.isNotEmpty) {
          setState(() {
            _runStatus = 'RUNNING';
            _liveText += delta;
          });
        }
      case 'COMPLETE_TEXT':
        final full = data?['content']?.toString() ?? '';
        if (full.isNotEmpty) {
          setState(() => _liveText = full);
        }
      case 'AI_MESSAGE':
        final thinking = data?['thinking']?.toString();
        final text = data?['text']?.toString();
        setState(() {
          if (thinking != null && thinking.isNotEmpty) _liveThinking = thinking;
          if (text != null && text.isNotEmpty) _liveText = text;
        });
        _scheduleReconcile();
      case 'TOOL_CALL_PREPARE':
      case 'TOOL_CALL':
      case 'TOOL_COMPLETED':
        _scheduleReconcile();
      case 'EXECUTION_SUSPENDED':
        setState(() => _runStatus = 'SUSPENDED');
        _scheduleReconcile();
      case 'EXECUTION_COMPLETED':
      case 'EXECUTION_FAILED':
      case 'EXECUTION_CANCELLED':
        setState(() => _runStatus = 'IDLE');
        _scheduleReconcile();
    }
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
    final farFromBottom = pos.pixels > 96;
    if (farFromBottom != _showBackToBottom) {
      setState(() => _showBackToBottom = farFromBottom);
    }
    if (pos.pixels >= pos.maxScrollExtent - 120 && _hasMore && !_loadingOlder) {
      _loadOlder();
    }
  }

  Future<void> _scrollToBottom({bool animated = false}) async {
    if (!_scrollController.hasClients) return;
    if (animated) {
      await _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(0);
    }
  }

  int _toMillis(Object? raw) {
    if (raw == null) return 0;
    if (raw is num) return raw.toInt();
    return DateTime.tryParse(raw.toString())?.millisecondsSinceEpoch ?? 0;
  }

  List<SessionMessageVO> _sortAscending(List<SessionMessageVO> list) {
    final copy = [...list];
    copy.sort((a, b) {
      final ta = _toMillis(a.createTime);
      final tb = _toMillis(b.createTime);
      if (ta != tb) return ta.compareTo(tb);
      return (a.id ?? '').compareTo(b.id ?? '');
    });
    return copy;
  }

  String _messageKey(SessionMessageVO msg) {
    if (msg.id != null && msg.id!.isNotEmpty) return msg.id!;
    return '${msg.type ?? ''}:${msg.turnId ?? ''}:${msg.createTime ?? ''}';
  }

  List<SessionMessageVO> _mergeMessages(
    List<SessionMessageVO> current,
    List<SessionMessageVO> incoming,
  ) {
    final byId = <String, SessionMessageVO>{};
    for (final msg in current) {
      // 乐观占位气泡在权威历史返回后被替换清理。
      if (msg.id != null && msg.id!.startsWith('optimistic-')) continue;
      byId[_messageKey(msg)] = msg;
    }
    for (final msg in incoming) {
      byId[_messageKey(msg)] = msg;
    }
    return _sortAscending(byId.values.toList());
  }

  Future<void> _refresh({bool anchor = false}) async {
    if (_refreshInFlight) return;
    _refreshInFlight = true;
    try {
      final page = await widget.services.sessionApi.listMessages(widget.sessionId, size: 40);
      final incoming = _sortAscending(page.records);
      final session = await widget.services.sessionApi.findSession(widget.sessionId).catchError((_) => null);

      if (!mounted) return;
      setState(() {
        if (anchor && _olderCursor == null && !_hasMore) {
          _olderCursor = page.nextCursor;
          _hasMore = page.hasMore;
        }
        _messages = _mergeMessages(_messages, incoming);
        if (session != null) {
          if (session.runStatus != null) _runStatus = session.runStatus!;
          if (session.name != null) _sessionName = session.name!;
          if (session.workspaceId != null) _workspaceId = session.workspaceId;
        }
        // 终态或挂起态已拿回权威消息，清理实时增量缓冲避免重复渲染。
        if (_runStatus != 'RUNNING') {
          _liveThinking = '';
          _liveText = '';
        }
      });

      if (anchor) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _scrollToBottom();
        });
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
        _messages = _mergeMessages(_messages, page.records);
      });
    } catch (error) {
      if (mounted) _showToast(describeError(error));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _pickImage() async {
    final remaining = 9 - _attachments.length;
    if (remaining <= 0) {
      _showToast('最多只能附带 9 张图片');
      return;
    }
    final files = await _imagePicker.pickMultiImage(imageQuality: 85, limit: remaining);
    if (files.isEmpty || !mounted) return;

    for (final file in files.take(remaining)) {
      try {
        final uploaded = await widget.services.draftApi.uploadDraftImage(
          widget.sessionId,
          file.path,
        );
        if (!mounted) return;
        setState(() {
          _attachments.add(
            ComposerAttachment(
              id: uploaded.id,
              url: widget.services.draftApi.draftImageUrl(widget.sessionId, uploaded.id),
            ),
          );
        });
      } catch (error) {
        if (mounted) _showToast(describeError(error));
        break;
      }
    }
  }

  String _composeInput(String raw) {
    final skill = _options.skillName;
    if (skill.isEmpty) return raw;
    return '请使用 Skill 完成工作，Skill 名称：$skill\n$raw';
  }

  Future<void> _send() async {
    final raw = _inputController.text.trim();
    final imageIds = _attachments.map((a) => a.id).toList();
    if ((raw.isEmpty && imageIds.isEmpty) || _sending) return;

    final commandId = newCommandId();
    final fullInput = _composeInput(raw);
    final imageUrls = _attachments.map((a) => a.url).toList();
    final wasIdle = _runStatus != 'RUNNING';

    setState(() {
      _sending = true;
      if (wasIdle) {
        _messages = [
          ..._messages,
          SessionMessageVO(
            id: 'optimistic-$commandId',
            type: 'USER',
            text: fullInput,
            imageUrls: imageUrls,
            createTime: DateTime.now().millisecondsSinceEpoch,
          ),
        ];
        _runStatus = 'RUNNING';
        _liveThinking = '';
        _liveText = '';
      }
    });
    _scrollToBottom();

    try {
      final receipt = await widget.services.agentApi.acceptCommand(
        sessionId: widget.sessionId,
        input: fullInput,
        commandId: commandId,
        mode: _options.mode,
        draftImageIds: imageIds,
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
        _messages = _messages.where((m) => m.id != 'optimistic-$commandId').toList();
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

  List<_RenderItem> _buildRenderItems() {
    final items = <_RenderItem>[];
    final decks = <String, List<PromptCard>>{};

    for (final msg in _messages) {
      final key = _messageKey(msg);

      if (msg.type == 'SYSTEM' || msg.type == 'ERROR') {
        if (msg.text != null && msg.text!.isNotEmpty) {
          items.add(_NoticeRenderItem(key, msg.text!));
        }
        continue;
      }

      if (msg.type == 'TOOL') {
        final tc = msg.toolCall;
        if (tc == null) continue;
        if (tc.type == 'PROMISE') {
          final card = toPromptCard(tc);
          final groupKey = '${msg.turnId ?? key}:${card.kind.wire}:${card.pending}';
          final existing = decks[groupKey];
          if (existing != null) {
            existing.add(card);
          } else {
            final group = [card];
            decks[groupKey] = group;
            items.add(_CardsRenderItem(key, group));
          }
        } else {
          items.add(_ToolRenderItem(key, tc));
        }
        continue;
      }

      if (msg.type == 'AI') {
        final thinking = msg.thinking?.trim() ?? '';
        if (thinking.isNotEmpty) {
          items.add(_ThinkingRenderItem('$key:think', thinking));
        }
        if ((msg.text?.trim().isEmpty ?? true) && msg.imageUrls.isEmpty) {
          continue;
        }
      }

      items.add(_MessageRenderItem(key, msg));
    }

    // 实时流式增量层：当处于 RUNNING 且 SSE 已收到增量但 DB 还未同步到最新轮次文本时显示在底部。
    if (_runStatus == 'RUNNING') {
      if (_liveThinking.trim().isNotEmpty) {
        items.add(_ThinkingRenderItem('live:think', _liveThinking, streaming: true));
      }
      if (_liveText.isNotEmpty || _liveThinking.isEmpty) {
        items.add(
          _MessageRenderItem(
            'live:ai',
            SessionMessageVO(
              id: 'live:ai',
              type: 'AI',
              text: _liveText,
              isStreaming: true,
            ),
          ),
        );
      }
    }

    return items;
  }

  String _resolveImageUrl(String src) {
    return widget.services.httpClient.absoluteUrl(src, withToken: true);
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
    final running = _runStatus == 'RUNNING';
    final suspended = _runStatus == 'SUSPENDED';

    return ListenableBuilder(
      listenable: _options,
      builder: (context, _) {
        final workspaceName = _options.workspaceLabel(_workspaceId);
        final rendered = _buildRenderItems();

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
                      ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                        itemCount: rendered.length + (_hasMore ? 1 : 0),
                        itemBuilder: (_, index) {
                          if (_hasMore && index == rendered.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Center(
                                child: Text(
                                  _loadingOlder ? '加载更早的消息…' : '上滑加载更早的消息',
                                  style: TextStyle(fontSize: 12, color: colors.textFaint),
                                ),
                              ),
                            );
                          }
                          final item = rendered[rendered.length - 1 - index];
                          return _buildItemWidget(item);
                        },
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
                onRemoveAttachment: (id) {
                  setState(() => _attachments.removeWhere((a) => a.id == id));
                },
                onSwitchWorkspace: _switchWorkspace,
                onOptionError: (err) => _showToast(describeError(err)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildItemWidget(_RenderItem item) {
    final colors = context.lx;
    return switch (item) {
      _ToolRenderItem(:final toolCall) => ToolCallRow(
          key: ValueKey(item.key),
          toolCall: toolCall,
        ),
      _CardsRenderItem(:final cards) => CardDeck(
          key: ValueKey(item.key),
          cards: cards,
          toolCallApi: widget.services.toolCallApi,
          sessionId: widget.sessionId,
          resolveImageUrl: _resolveImageUrl,
          onDecided: () => _refresh(),
        ),
      _NoticeRenderItem(:final text) => Container(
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
      _ThinkingRenderItem(:final text, :final streaming) => ThinkingBlock(
          key: ValueKey(item.key),
          text: text,
          streaming: streaming,
        ),
      _MessageRenderItem(:final message) => MessageBubble(
          key: ValueKey(item.key),
          message: message,
          resolveImageUrl: _resolveImageUrl,
        ),
    };
  }
}
