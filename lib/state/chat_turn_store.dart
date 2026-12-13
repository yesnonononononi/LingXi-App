import 'dart:convert';
import '../api/attachment_api.dart';
import '../api/session_api.dart';
import '../api/sse_client.dart';
import '../utils/tool_call_card.dart';
import '../utils/tool_display.dart';

sealed class ChatRenderItem {
  const ChatRenderItem(this.key);
  final String key;
}

class UserMessageRenderItem extends ChatRenderItem {
  const UserMessageRenderItem(
    super.key, {
    required this.message,
    this.startedAtMillis,
  });

  final SessionMessageVO message;
  final int? startedAtMillis;
}

class AssistantTurnRenderItem extends ChatRenderItem {
  const AssistantTurnRenderItem(
    super.key, {
    required this.turnId,
    required this.status,
    required this.isRunning,
    required this.isSuspended,
    required this.isTerminal,
    required this.processSteps,
    required this.promptDecks,
    required this.bodyText,
    required this.bodyImageUrls,
    required this.bodyStreaming,
    this.turnMeta,
    this.errorNotice,
    this.startedAtMillis,
  });

  final String turnId;
  final String status;
  final bool isRunning;
  final bool isSuspended;
  final bool isTerminal;
  final List<ProcessTimelineStep> processSteps;
  final List<List<PromptCard>> promptDecks;
  final String bodyText;
  final List<String> bodyImageUrls;
  final bool bodyStreaming;
  final ChatTurnVO? turnMeta;
  final String? errorNotice;
  final int? startedAtMillis;
}

class ToolRenderItem extends ChatRenderItem {
  const ToolRenderItem(super.key, this.toolCall);
  final ToolCallVO toolCall;
}

class CardsRenderItem extends ChatRenderItem {
  const CardsRenderItem(super.key, this.cards);
  final List<PromptCard> cards;
}

class NoticeRenderItem extends ChatRenderItem {
  const NoticeRenderItem(super.key, this.text);
  final String text;
}

class ThinkingRenderItem extends ChatRenderItem {
  const ThinkingRenderItem(super.key, this.text, {this.streaming = false});
  final String text;
  final bool streaming;
}

class MessageRenderItem extends ChatRenderItem {
  const MessageRenderItem(super.key, this.message);
  final SessionMessageVO message;
}

/// 按十进制整数（雪花 ID / 版本号）解析；非纯数字返回 `null`。
BigInt? parseNumericId(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return BigInt.from(raw);
  final text = raw.toString().trim();
  if (text.isEmpty || !RegExp(r'^\d+$').hasMatch(text)) return null;
  return BigInt.tryParse(text);
}

int _compareNumericFirst(String? a, String? b) {
  final na = parseNumericId(a);
  final nb = parseNumericId(b);
  if (na != null && nb != null) return na.compareTo(nb);
  if (na != null) return -1;
  if (nb != null) return 1;
  return (a ?? '').compareTo(b ?? '');
}

int _toMillis(Object? raw) {
  if (raw == null) return 0;
  if (raw is num) return raw.toInt();
  return DateTime.tryParse(raw.toString())?.millisecondsSinceEpoch ?? 0;
}

/// 单一权威来源的会话轮次/块状态协调器。
///
/// 历史查询（`turns` / `turnViews` + `records`）与实时 SSE（`TURN_SNAPSHOT` /
/// `BLOCK_UPSERT` / 框架流式增量事件）共用同一套按 `turnId` -> `(responseId, order)` ->
/// `blockId` 的合并与排序逻辑，按 PC 端回答组粒度产出渲染条目。
class ChatTurnStore {
  static const String _syntheticLiveTurnId = '__live__';

  final Map<String, _TurnEntry> _turns = {};
  final Map<String, ChatTurnVO> _turnMetas = {};
  final Map<String, SessionMessageVO> _recordsById = {};
  final Map<String, ToolCallVO> _toolCallsById = {};

  String? _activeTurnId;
  _OptimisticTurn? _optimistic;
  String _runStatus = 'IDLE';

  String get runStatus => _runStatus;

  void setRunStatus(String status) {
    _runStatus = status;
  }

  /// 发送前插入乐观用户气泡，直到权威轮次带回真实提问才清理。
  void addOptimisticUserMessage({
    required String commandId,
    required String text,
    List<String> imageUrls = const [],
    List<MessageAttachmentVO> attachments = const [],
  }) {
    BigInt? maxExistingTurn;
    for (final tid in _turns.keys) {
      if (tid == _syntheticLiveTurnId) continue;
      final parsed = parseNumericId(tid);
      if (parsed != null && (maxExistingTurn == null || parsed > maxExistingTurn)) {
        maxExistingTurn = parsed;
      }
    }
    _optimistic = _OptimisticTurn(
      commandId: commandId,
      text: text,
      imageUrls: imageUrls,
      attachments: attachments,
      afterTurnId: maxExistingTurn,
      createdAtMillis: DateTime.now().millisecondsSinceEpoch,
    );
    _runStatus = 'RUNNING';
  }

  void removeOptimisticUserMessage(String commandId) {
    if (_optimistic?.commandId == commandId) {
      _optimistic = null;
    }
  }

  /// 合并后端分页结果（`turns` / `turnViews` 为权威，兼容无 `turnView` 的老记录）。
  void applyMessagePage(SessionMessagePageVO page) {
    for (final msg in page.records) {
      final tc = msg.toolCall;
      if (tc != null && tc.id != null && tc.id!.isNotEmpty) {
        _toolCallsById[tc.id!] = tc;
      }
      _recordsById[_recordKey(msg)] = msg;
    }

    page.turns.forEach((key, meta) {
      _turnMetas[key] = meta;
    });

    page.turnViews.forEach((_, view) {
      _upsertTurnView(view);
    });

    _reconcileLegacyRecordsWithoutTurnView();
    _maybeClearOptimistic();
  }

  /// 消费单条 SSE 事件（严格按当前会话 `sessionId` 过滤，忽略子代理会话帧）。
  SseApplyEffect applySseEvent(RawSseEvent raw, String sessionId) {
    final data = raw.data;
    if (data == null) return const SseApplyEffect();

    switch (raw.event) {
      case 'TURN_SNAPSHOT':
      case 'BLOCK_UPSERT':
        final eventSessionId = data['sessionId']?.toString() ?? '';
        if (eventSessionId.isNotEmpty && eventSessionId != sessionId) {
          return const SseApplyEffect();
        }
        final rawView = data['view'];
        if (rawView is! Map) return const SseApplyEffect();
        final view = TurnViewVO.fromJson(Map<String, dynamic>.from(rawView));
        if (view.sessionId.isNotEmpty && view.sessionId != sessionId) {
          return const SseApplyEffect();
        }
        final isSnapshot = raw.event == 'TURN_SNAPSHOT';
        _upsertTurnView(view, isSnapshot: isSnapshot);
        if (view.status == 'RUNNING' || view.status == 'ACCEPTED') {
          _runStatus = 'RUNNING';
          _activeTurnId = view.turnId;
        } else if (view.status == 'WAITING') {
          _runStatus = 'SUSPENDED';
          _activeTurnId = view.turnId;
        } else if (view.status == 'COMPLETED' || view.status == 'FAILED' || view.status == 'CANCELLED') {
          if (_activeTurnId == null ||
              _activeTurnId == view.turnId ||
              _activeTurnId == _syntheticLiveTurnId) {
            _runStatus = 'IDLE';
          }
        }
        _maybeClearOptimistic();
        final hasPromised = view.blocks.any((b) => b.type == 'TOOL' && b.status == 'PROMISED');
        final needTurnMeta = view.status == 'COMPLETED' || view.status == 'FAILED' || view.status == 'CANCELLED';
        return SseApplyEffect(shouldReconcile: hasPromised || needTurnMeta);
    }

    // 框架运行时事件：按 metaData.sessionId 严格过滤归属。
    final meta = data['metaData'];
    final eventSessionId = meta is Map ? meta['sessionId']?.toString() : null;
    if (eventSessionId != null && eventSessionId.isNotEmpty && eventSessionId != sessionId) {
      return const SseApplyEffect();
    }
    final metaTurnId = meta is Map ? meta['turnId']?.toString() : null;
    final turnId = (metaTurnId != null && metaTurnId.isNotEmpty)
        ? metaTurnId
        : (_activeTurnId ?? _syntheticLiveTurnId);

    switch (raw.event) {
      case 'EXECUTION_STARTED':
      case 'EXECUTION_RESUME':
        _runStatus = 'RUNNING';
        if (metaTurnId != null && metaTurnId.isNotEmpty) {
          _promoteSyntheticTurn(metaTurnId);
          _activeTurnId = metaTurnId;
        } else {
          _activeTurnId ??= _syntheticLiveTurnId;
        }
        final turn = _obtainTurn(turnId);
        turn.status = 'RUNNING';
        turn.startedAtMillis ??= DateTime.now().millisecondsSinceEpoch;
        return const SseApplyEffect();

      case 'PARTIAL_THINKING':
        final delta = data['content']?.toString() ?? '';
        if (delta.isEmpty) return const SseApplyEffect();
        _runStatus = 'RUNNING';
        final turn = _obtainActiveTurnForEvent(metaTurnId);
        final responseId = data['responseId']?.toString();
        final blockId = responseId != null && responseId.isNotEmpty
            ? 'thinking:$responseId'
            : 'thinking:live';
        final order = (data['order'] is num) ? (data['order'] as num).toInt() : 0;
        final offset = (data['offset'] is num) ? (data['offset'] as num).toInt() : null;
        turn.writeTextDelta(
          blockId: blockId,
          type: 'THINKING',
          responseId: responseId,
          order: order,
          delta: delta,
          offset: offset,
        );
        return const SseApplyEffect();

      case 'PARTIAL_TEXT':
        final delta = data['content']?.toString() ?? '';
        if (delta.isEmpty) return const SseApplyEffect();
        _runStatus = 'RUNNING';
        final turn = _obtainActiveTurnForEvent(metaTurnId);
        final responseId = data['responseId']?.toString();
        final blockId = responseId != null && responseId.isNotEmpty
            ? 'text:$responseId'
            : 'text:live';
        final order = (data['order'] is num) ? (data['order'] as num).toInt() : 1;
        final offset = (data['offset'] is num) ? (data['offset'] as num).toInt() : null;
        turn.writeTextDelta(
          blockId: blockId,
          type: 'TEXT',
          responseId: responseId,
          order: order,
          delta: delta,
          offset: offset,
        );
        return const SseApplyEffect();

      case 'COMPLETE_TEXT':
        final full = data['content']?.toString() ?? '';
        if (full.isEmpty) return const SseApplyEffect();
        final turn = _obtainActiveTurnForEvent(metaTurnId);
        final responseId = data['responseId']?.toString();
        final blockId = responseId != null && responseId.isNotEmpty
            ? 'text:$responseId'
            : 'text:live';
        final order = (data['order'] is num) ? (data['order'] as num).toInt() : 1;
        turn.completeTextBlock(
          blockId: blockId,
          type: 'TEXT',
          responseId: responseId,
          order: order,
          fullText: full,
        );
        return const SseApplyEffect();

      case 'AI_MESSAGE':
        final turn = _obtainActiveTurnForEvent(metaTurnId);
        final responseId = data['responseId']?.toString();
        final thinking = data['thinking']?.toString();
        final text = data['text']?.toString();
        final thinkingOrder =
            (data['thinkingOrder'] is num) ? (data['thinkingOrder'] as num).toInt() : 0;
        final textOrder = (data['order'] is num) ? (data['order'] as num).toInt() : 1;
        if (thinking != null && thinking.isNotEmpty) {
          turn.completeTextBlock(
            blockId: responseId != null && responseId.isNotEmpty
                ? 'thinking:$responseId'
                : 'thinking:live',
            type: 'THINKING',
            responseId: responseId,
            order: thinkingOrder,
            fullText: thinking,
          );
        }
        if (text != null && text.isNotEmpty) {
          turn.completeTextBlock(
            blockId: responseId != null && responseId.isNotEmpty
                ? 'text:$responseId'
                : 'text:live',
            type: 'TEXT',
            responseId: responseId,
            order: textOrder,
            fullText: text,
            isBody: data['isBody'] is bool ? data['isBody'] as bool : null,
          );
        }
        return const SseApplyEffect(shouldReconcile: true);

      case 'TOOL_CALL_PREPARE':
      case 'TOOL_CALL':
      case 'TOOL_COMPLETED':
        final turn = _obtainActiveTurnForEvent(metaTurnId);
        final responseId = data['responseId']?.toString();
        final callId = (data['requestId'] ?? data['toolCallId'])?.toString() ?? '';
        if (callId.isEmpty) {
          return const SseApplyEffect(shouldReconcile: true);
        }
        final reqIdx = (data['requestIndex'] ?? data['index']) is num
            ? ((data['requestIndex'] ?? data['index']) as num).toInt()
            : 0;
        final order = (data['order'] is num) ? (data['order'] as num).toInt() : (2 + reqIdx);
        final status = switch (raw.event) {
          'TOOL_COMPLETED' => data['resultStatus']?.toString() ?? 'COMPLETED',
          _ => 'STARTED',
        };
        turn.upsertToolFromEvent(
          toolCallId: callId,
          responseId: responseId,
          order: order,
          status: status,
          toolName: data['toolName']?.toString(),
          arguments: data['args']?.toString(),
          output: data['output']?.toString(),
        );
        return const SseApplyEffect(shouldReconcile: true);

      case 'EXECUTION_SUSPENDED':
        _runStatus = 'SUSPENDED';
        final turn = _turns[turnId];
        if (turn != null) turn.status = 'WAITING';
        return const SseApplyEffect(shouldReconcile: true);

      case 'EXECUTION_COMPLETED':
        _runStatus = 'IDLE';
        final turn = _turns[turnId];
        if (turn != null) {
          turn.status = 'COMPLETED';
          turn.markAllTextBlocksComplete();
        }
        return const SseApplyEffect(shouldReconcile: true);

      case 'EXECUTION_FAILED':
        _runStatus = 'IDLE';
        final turn = _turns[turnId];
        final errMsg = data['errMsg']?.toString();
        if (turn != null) {
          turn.status = 'FAILED';
          turn.markAllTextBlocksComplete();
          if (errMsg != null && errMsg.isNotEmpty) {
            turn.errorNotice = errMsg;
          }
        }
        return SseApplyEffect(shouldReconcile: true, errorMessage: errMsg);

      case 'EXECUTION_CANCELLED':
        _runStatus = 'IDLE';
        final turn = _turns[turnId];
        if (turn != null) {
          turn.status = 'CANCELLED';
          turn.markAllTextBlocksComplete();
        }
        return const SseApplyEffect(shouldReconcile: true);
    }

    return const SseApplyEffect();
  }

  /// 生成用于列表展示的升序渲染条目（`ListView(reverse: true)` 从底向上渲染）。
  List<ChatRenderItem> buildRenderItems() {
    final items = <ChatRenderItem>[];

    final legacyTurnIds = <String>{};
    final orphanRecords = <SessionMessageVO>[];
    final legacyByTurn = <String, List<SessionMessageVO>>{};

    for (final msg in _recordsById.values) {
      final tid = msg.turnId;
      if (tid == null || tid.isEmpty) {
        orphanRecords.add(msg);
        continue;
      }
      if (_turns.containsKey(tid)) {
        continue;
      }
      legacyTurnIds.add(tid);
      legacyByTurn.putIfAbsent(tid, () => []).add(msg);
    }

    if (orphanRecords.isNotEmpty) {
      orphanRecords.sort(_compareRecords);
      _appendLegacyRecords(items, orphanRecords);
    }

    final allTurnIds = <String>{..._turns.keys, ...legacyTurnIds}.toList()
      ..sort((a, b) {
        if (a == _syntheticLiveTurnId) return 1;
        if (b == _syntheticLiveTurnId) return -1;
        return _compareNumericFirst(a, b);
      });

    for (final tid in allTurnIds) {
      final turn = _turns[tid];
      if (turn != null) {
        _appendTurnItems(items, turn);
      } else {
        final rows = legacyByTurn[tid] ?? const [];
        rows.sort(_compareRecords);
        _appendLegacyRecords(items, rows);
      }
    }

    final opt = _optimistic;
    if (opt != null) {
      final insertIdx = _findOptimisticInsertIndex(items, opt);
      items.insert(
        insertIdx,
        UserMessageRenderItem(
          'optimistic:${opt.commandId}',
          message: SessionMessageVO(
            id: 'optimistic-${opt.commandId}',
            type: 'USER',
            text: opt.text,
            imageUrls: opt.imageUrls,
            attachments: opt.attachments,
            createTime: opt.createdAtMillis,
          ),
          startedAtMillis: opt.createdAtMillis,
        ),
      );
      if (_runStatus == 'RUNNING' && insertIdx == items.length - 1) {
        items.add(
          AssistantTurnRenderItem(
            'live:waiting',
            turnId: _syntheticLiveTurnId,
            status: 'RUNNING',
            isRunning: true,
            isSuspended: false,
            isTerminal: false,
            processSteps: const [],
            promptDecks: const [],
            bodyText: '',
            bodyImageUrls: const [],
            bodyStreaming: false,
            startedAtMillis: opt.createdAtMillis,
          ),
        );
      }
    }

    return items;
  }

  int _findOptimisticInsertIndex(List<ChatRenderItem> items, _OptimisticTurn opt) {
    for (var i = 0; i < items.length; i++) {
      final key = items[i].key;
      if (key.startsWith('turn:')) {
        final rest = key.substring('turn:'.length);
        final colonIdx = rest.indexOf(':');
        final itemTid = colonIdx == -1 ? rest : rest.substring(0, colonIdx);
        if (itemTid == _syntheticLiveTurnId) return i;
        final tidNum = parseNumericId(itemTid);
        if (opt.afterTurnId == null || (tidNum != null && tidNum > opt.afterTurnId!)) {
          return i;
        }
      }
    }
    return items.length;
  }

  void _appendTurnItems(List<ChatRenderItem> items, _TurnEntry turn) {
    final prefix = 'turn:${turn.turnId}';
    final turnMeta = _turnMetas[turn.turnId];
    final startedAtMillis = _resolveStartedAtMillis(turn, turnMeta);

    final userText = turn.userMessage ?? '';
    if (userText.isNotEmpty || turn.userImageUrls.isNotEmpty || turn.userAttachments.isNotEmpty) {
      items.add(
        UserMessageRenderItem(
          '$prefix:user',
          message: SessionMessageVO(
            id: turn.userMessageId ?? '$prefix:user',
            turnId: turn.turnId,
            type: 'USER',
            text: userText,
            imageUrls: turn.userImageUrls,
            attachments: turn.userAttachments,
            createTime: startedAtMillis,
          ),
          startedAtMillis: startedAtMillis,
        ),
      );
    }

    for (final supp in turn.resumeSupplements) {
      if (supp.text.trim().isEmpty) continue;
      items.add(
        UserMessageRenderItem(
          '$prefix:supp:${supp.messageId}',
          message: SessionMessageVO(
            id: supp.messageId,
            turnId: turn.turnId,
            type: 'USER',
            text: supp.text,
            createTime: supp.createdAt,
          ),
          startedAtMillis: _toMillis(supp.createdAt),
        ),
      );
    }

    final allBlocks = <_OrderedBlock>[
      for (final b in turn.textBlocks.values) _OrderedTextBlock(b),
      for (final b in turn.toolBlocks.values) _OrderedToolBlock(b),
    ]..sort((a, b) => _compareBlockCoords(a.responseId, a.order, a.blockId, b.responseId, b.order, b.blockId));

    final effectiveStatus = _resolveEffectiveTurnStatus(turn, turnMeta);
    final isRunning = effectiveStatus == 'RUNNING' || effectiveStatus == 'ACCEPTED';
    final isSuspended = effectiveStatus == 'WAITING';
    final isTerminal =
        effectiveStatus == 'COMPLETED' || effectiveStatus == 'FAILED' || effectiveStatus == 'CANCELLED';

    final processSteps = <ProcessTimelineStep>[];
    final promptDecks = <List<PromptCard>>[];
    final decksByGroup = <String, List<PromptCard>>{};
    final bodyTexts = <String>[];
    final bodyImages = <String>[];
    var bodyStreaming = false;

    for (final entry in allBlocks) {
      if (entry is _OrderedTextBlock) {
        final blk = entry.block;
        final active = isRunning && !blk.complete;
        if (blk.isBody == true) {
          if (blk.text.trim().isNotEmpty) bodyTexts.add(blk.text);
          if (blk.imageUrls.isNotEmpty) bodyImages.addAll(blk.imageUrls);
          if (active) bodyStreaming = true;
          continue;
        }
        if (blk.type == 'THINKING') {
          if (blk.text.trim().isEmpty) continue;
          processSteps.add(
            ThoughtProcessStep(
              id: blk.blockId,
              text: blk.text,
              streaming: active,
            ),
          );
        } else {
          if (blk.text.trim().isEmpty && blk.imageUrls.isEmpty) continue;
          if (blk.imageUrls.isNotEmpty) {
            bodyImages.addAll(blk.imageUrls);
          }
          if (blk.text.trim().isNotEmpty) {
            processSteps.add(
              TextProcessStep(
                id: blk.blockId,
                text: blk.text,
                streaming: active,
              ),
            );
          }
        }
      } else if (entry is _OrderedToolBlock) {
        final tc = _resolveToolCallVO(entry.block);
        if (tc.type == 'PROMISE') {
          final card = toPromptCard(tc);
          final groupKey = '${turn.turnId}:${card.kind.wire}:${card.pending}';
          final existing = decksByGroup[groupKey];
          if (existing != null) {
            existing.add(card);
          } else {
            final group = [card];
            decksByGroup[groupKey] = group;
            promptDecks.add(group);
          }
        } else {
          processSteps.add(
            ToolProcessStep(
              id: entry.block.blockId,
              toolCall: tc,
            ),
          );
        }
      }
    }

    final bodyText = bodyTexts.join('\n\n');
    final hasAssistantContent = processSteps.isNotEmpty ||
        promptDecks.isNotEmpty ||
        bodyText.isNotEmpty ||
        bodyImages.isNotEmpty ||
        isRunning ||
        isTerminal;

    if (hasAssistantContent) {
      items.add(
        AssistantTurnRenderItem(
          '$prefix:assistant',
          turnId: turn.turnId,
          status: effectiveStatus,
          isRunning: isRunning,
          isSuspended: isSuspended,
          isTerminal: isTerminal,
          processSteps: processSteps,
          promptDecks: promptDecks,
          bodyText: bodyText,
          bodyImageUrls: bodyImages,
          bodyStreaming: bodyStreaming,
          turnMeta: turnMeta,
          errorNotice: turn.errorNotice ?? turnMeta?.errorReason,
          startedAtMillis: startedAtMillis,
        ),
      );
    }
  }

  String _resolveEffectiveTurnStatus(_TurnEntry turn, ChatTurnVO? meta) {
    final live = turn.status.toUpperCase();
    final metaStatus = (meta?.status ?? '').toUpperCase();
    if (live == 'COMPLETED' || live == 'FAILED' || live == 'CANCELLED') return live;
    if (metaStatus == 'COMPLETED' || metaStatus == 'FAILED' || metaStatus == 'CANCELLED') {
      return metaStatus;
    }
    return live.isNotEmpty ? live : (metaStatus.isNotEmpty ? metaStatus : 'ACCEPTED');
  }

  int? _resolveStartedAtMillis(_TurnEntry turn, ChatTurnVO? meta) {
    final fromMeta = _toMillis(meta?.startedAt);
    if (fromMeta > 0) return fromMeta;
    return turn.startedAtMillis;
  }

  ToolCallVO _resolveToolCallVO(_ToolBlockEntry blk) {
    final cached = _toolCallsById[blk.toolCallId];
    final mappedStatus = _mapBlockToolStatus(blk.status);
    final decodedArgs = _tryDecodeJson(blk.arguments);
    final wrappedInput = decodedArgs is Map && !decodedArgs.containsKey('args')
        ? <String, dynamic>{'args': decodedArgs}
        : decodedArgs;
    final decodedOutput = _tryDecodeMap(blk.output);

    if (cached != null && cached.type == 'PROMISE') {
      return ToolCallVO(
        id: cached.id ?? blk.toolCallId,
        conversationId: cached.conversationId,
        sessionMessageId: cached.sessionMessageId,
        executionId: cached.executionId ?? int.tryParse(blk.executionId ?? ''),
        toolName: cached.toolName ?? blk.toolName,
        type: cached.type,
        status: mappedStatus == 'in_progress' ? (cached.status ?? mappedStatus) : mappedStatus,
        version: blk.version?.toString() ?? cached.version,
        allowedActions: cached.allowedActions,
        unavailableReason: cached.unavailableReason,
        title: cached.title ?? blk.toolName,
        content: cached.content,
        rawInput: cached.rawInput ?? wrappedInput ?? blk.arguments,
        rawOutput: cached.rawOutput ?? decodedOutput,
        metaData: cached.metaData ?? _buildToolMetaData(blk),
        pending: mappedStatus == 'pending',
        createdAt: cached.createdAt,
        updatedAt: cached.updatedAt,
      );
    }

    final decodedOutputFallback = decodedOutput ??
        (blk.output != null && blk.output!.trim().isNotEmpty
            ? <String, dynamic>{'output': _tryDecodeJson(blk.output) ?? blk.output}
            : null);

    return ToolCallVO(
      id: blk.toolCallId,
      conversationId: cached?.conversationId,
      sessionMessageId: cached?.sessionMessageId,
      executionId: cached?.executionId ?? int.tryParse(blk.executionId ?? ''),
      toolName: blk.toolName ?? cached?.toolName,
      type: cached?.type ?? 'TOOL',
      status: mappedStatus,
      version: blk.version?.toString() ?? cached?.version,
      allowedActions: cached?.allowedActions ?? const [],
      unavailableReason: cached?.unavailableReason,
      title: cached?.title ?? blk.toolName,
      content: cached?.content,
      rawInput: cached?.rawInput ?? wrappedInput ?? blk.arguments,
      rawOutput: decodedOutputFallback ?? cached?.rawOutput,
      metaData: cached?.metaData ?? _buildToolMetaData(blk),
      pending: mappedStatus == 'pending',
      createdAt: cached?.createdAt,
      updatedAt: cached?.updatedAt,
    );
  }

  Object? _buildToolMetaData(_ToolBlockEntry blk) {
    final meta = <String, dynamic>{};
    if (blk.plusLines != null ||
        blk.minusLines != null ||
        blk.oldStartLine != null ||
        blk.newStartLine != null ||
        blk.fileRecordId != null) {
      meta['fileEdit'] = {
        if (blk.plusLines != null) 'plusLines': blk.plusLines,
        if (blk.minusLines != null) 'minusLines': blk.minusLines,
        if (blk.oldStartLine != null) 'oldStartLine': blk.oldStartLine,
        if (blk.oldEndLine != null) 'oldEndLine': blk.oldEndLine,
        if (blk.newStartLine != null) 'newStartLine': blk.newStartLine,
        if (blk.newEndLine != null) 'newEndLine': blk.newEndLine,
        if (blk.fileRecordId != null) 'recordId': blk.fileRecordId,
      };
    }
    if (blk.exitCode != null || blk.truncated != null) {
      meta['commandOutput'] = {
        if (blk.exitCode != null) 'exitCode': blk.exitCode,
        if (blk.truncated != null) 'truncated': blk.truncated,
      };
    }
    return meta.isEmpty ? null : {'_meta': meta};
  }

  String _mapBlockToolStatus(String status) {
    return switch (status.trim().toUpperCase()) {
      'COMPLETED' => 'completed',
      'PROMISED' => 'pending',
      'STARTED' || 'STREAMING' => 'in_progress',
      'FAILED' || 'REJECTED' || 'TIMED_OUT' || 'CANCELLED' => 'failed',
      _ => status.toLowerCase(),
    };
  }

  Object? _tryDecodeJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return raw;
    }
  }

  Map<String, dynamic>? _tryDecodeMap(String? raw) {
    final decoded = _tryDecodeJson(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  }

  void _appendLegacyRecords(List<ChatRenderItem> items, List<SessionMessageVO> rows) {
    final decks = <String, List<PromptCard>>{};
    for (final msg in rows) {
      final key = _recordKey(msg);
      if (msg.type == 'SYSTEM' || msg.type == 'ERROR') {
        if (msg.text != null && msg.text!.isNotEmpty) {
          items.add(NoticeRenderItem(key, msg.text!));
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
            items.add(CardsRenderItem(key, group));
          }
        } else {
          items.add(ToolRenderItem(key, tc));
        }
        continue;
      }
      if (msg.type == 'AI') {
        final thinking = msg.thinking?.trim() ?? '';
        if (thinking.isNotEmpty) {
          items.add(ThinkingRenderItem('$key:think', thinking));
        }
        if ((msg.text?.trim().isEmpty ?? true) && msg.imageUrls.isEmpty) {
          continue;
        }
      }
      items.add(MessageRenderItem(key, msg));
    }
  }

  int _compareRecords(SessionMessageVO a, SessionMessageVO b) {
    final ta = _toMillis(a.createTime);
    final tb = _toMillis(b.createTime);
    if (ta != tb) return ta.compareTo(tb);
    return _compareNumericFirst(a.id, b.id);
  }

  String _recordKey(SessionMessageVO msg) {
    if (msg.id != null && msg.id!.isNotEmpty) return msg.id!;
    return '${msg.type ?? ''}:${msg.turnId ?? ''}:${msg.createTime ?? ''}';
  }

  _TurnEntry _obtainTurn(String turnId) {
    return _turns.putIfAbsent(turnId, () => _TurnEntry(turnId));
  }

  _TurnEntry _obtainActiveTurnForEvent(String? metaTurnId) {
    if (metaTurnId != null && metaTurnId.isNotEmpty) {
      _promoteSyntheticTurn(metaTurnId);
      _activeTurnId = metaTurnId;
      return _obtainTurn(metaTurnId);
    }
    final targetId = _activeTurnId ?? _syntheticLiveTurnId;
    _activeTurnId = targetId;
    return _obtainTurn(targetId);
  }

  void _promoteSyntheticTurn(String realTurnId) {
    final synthetic = _turns.remove(_syntheticLiveTurnId);
    if (synthetic == null) return;
    final target = _obtainTurn(realTurnId);
    target.startedAtMillis ??= synthetic.startedAtMillis;
    for (final entry in synthetic.textBlocks.entries) {
      target.textBlocks.putIfAbsent(entry.key, () => entry.value);
    }
    for (final entry in synthetic.toolBlocks.entries) {
      target.toolBlocks.putIfAbsent(entry.key, () => entry.value);
    }
  }

  void _upsertTurnView(TurnViewVO view, {bool isSnapshot = true}) {
    if (view.turnId.isEmpty) return;
    _promoteSyntheticTurn(view.turnId);
    final entry = _obtainTurn(view.turnId);
    entry.startedAtMillis ??= _optimistic?.createdAtMillis;

    final incomingVer = parseNumericId(view.viewVersion) ?? BigInt.zero;
    if (isSnapshot && entry.viewVersion != null && incomingVer < entry.viewVersion!) {
      return;
    }
    if (entry.viewVersion == null || incomingVer > entry.viewVersion!) {
      entry.viewVersion = incomingVer;
    }

    if (view.status.isNotEmpty) {
      final alreadyTerminal =
          entry.status == 'COMPLETED' || entry.status == 'FAILED' || entry.status == 'CANCELLED';
      final incomingNonTerminal =
          view.status == 'RUNNING' || view.status == 'ACCEPTED' || view.status == 'WAITING';
      if (!(alreadyTerminal && incomingNonTerminal)) {
        entry.status = view.status;
      }
    }
    if (view.userMessage != null) entry.userMessage = view.userMessage;
    if (view.userMessageId != null) entry.userMessageId = view.userMessageId;
    if (view.userImageUrls.isNotEmpty) entry.userImageUrls = view.userImageUrls;
    if (view.userAttachments.isNotEmpty) entry.userAttachments = view.userAttachments;
    if (view.resumeSupplements.isNotEmpty) entry.resumeSupplements = view.resumeSupplements;

    for (final blk in view.blocks) {
      if (blk.type == 'TOOL') {
        entry.upsertToolBlock(blk);
      } else {
        entry.upsertTextBlock(blk);
      }
    }

    if (entry.status == 'COMPLETED' || entry.status == 'FAILED' || entry.status == 'CANCELLED') {
      entry.markAllTextBlocksComplete();
    }
  }

  void _reconcileLegacyRecordsWithoutTurnView() {
    for (final msg in _recordsById.values) {
      final tid = msg.turnId;
      if (tid == null || tid.isEmpty) continue;
      final turn = _turns[tid];
      if (turn == null) continue;
      if (msg.type == 'USER' && turn.startedAtMillis == null) {
        final t = _toMillis(msg.createTime);
        if (t > 0) turn.startedAtMillis = t;
      }
      if ((msg.type == 'ERROR' || msg.type == 'SYSTEM') && (msg.text?.trim().isNotEmpty ?? false)) {
        turn.errorNotice ??= msg.text!.trim();
      }
    }
  }

  void _maybeClearOptimistic() {
    final opt = _optimistic;
    if (opt == null) return;
    for (final entry in _turns.entries) {
      if (entry.key == _syntheticLiveTurnId) continue;
      final tidNum = parseNumericId(entry.key);
      final isNewer = opt.afterTurnId == null || (tidNum != null && tidNum > opt.afterTurnId!);
      final hasUser =
          (entry.value.userMessage?.isNotEmpty ?? false) ||
          entry.value.userImageUrls.isNotEmpty ||
          entry.value.userAttachments.isNotEmpty;
      if (isNewer && hasUser) {
        entry.value.startedAtMillis ??= opt.createdAtMillis;
        _optimistic = null;
        return;
      }
    }
  }
}

class SseApplyEffect {
  const SseApplyEffect({
    this.shouldReconcile = false,
    this.errorMessage,
  });

  final bool shouldReconcile;
  final String? errorMessage;
}

class _OptimisticTurn {
  const _OptimisticTurn({
    required this.commandId,
    required this.text,
    required this.imageUrls,
    required this.attachments,
    required this.afterTurnId,
    required this.createdAtMillis,
  });

  final String commandId;
  final String text;
  final List<String> imageUrls;
  final List<MessageAttachmentVO> attachments;
  final BigInt? afterTurnId;
  final int createdAtMillis;
}

class _TurnEntry {
  _TurnEntry(this.turnId);

  final String turnId;
  String status = 'ACCEPTED';
  BigInt? viewVersion;
  String? userMessage;
  String? userMessageId;
  List<String> userImageUrls = const [];
  List<MessageAttachmentVO> userAttachments = const [];
  List<ResumeSupplementVO> resumeSupplements = const [];
  String? errorNotice;
  int? startedAtMillis;

  final Map<String, _TextBlockEntry> textBlocks = {};
  final Map<String, _ToolBlockEntry> toolBlocks = {};

  void writeTextDelta({
    required String blockId,
    required String type,
    required String? responseId,
    required int order,
    required String delta,
    int? offset,
  }) {
    final buf = textBlocks.putIfAbsent(
      blockId,
      () => _TextBlockEntry(blockId: blockId, type: type, responseId: responseId, order: order),
    );
    if (responseId != null && responseId.isNotEmpty) buf.responseId ??= responseId;
    buf.writeDelta(delta, offset: offset);
  }

  void completeTextBlock({
    required String blockId,
    required String type,
    required String? responseId,
    required int order,
    required String fullText,
    bool? isBody,
  }) {
    final buf = textBlocks.putIfAbsent(
      blockId,
      () => _TextBlockEntry(blockId: blockId, type: type, responseId: responseId, order: order),
    );
    if (responseId != null && responseId.isNotEmpty) buf.responseId ??= responseId;
    if (fullText.length >= buf.text.length || !buf.complete) {
      buf.text = fullText;
    }
    buf.pendingSegments.clear();
    buf.complete = true;
    if (isBody == true) buf.isBody = true;
  }

  void upsertTextBlock(ChatBlockVO blk) {
    final buf = textBlocks.putIfAbsent(
      blk.blockId,
      () => _TextBlockEntry(
        blockId: blk.blockId,
        type: blk.type,
        responseId: blk.responseId,
        order: blk.order,
      ),
    );
    buf.order = blk.order;
    if (blk.responseId != null && blk.responseId!.isNotEmpty) {
      buf.responseId = blk.responseId;
    }
    final incoming = blk.text ?? '';
    if (incoming.length >= buf.text.length) {
      buf.text = incoming;
      buf.pendingSegments.clear();
    }
    if (blk.imageUrls.isNotEmpty) buf.imageUrls = blk.imageUrls;
    if (blk.status == 'COMPLETE' && incoming.length >= buf.text.length) {
      buf.complete = true;
    }
    if (blk.isBody == true) {
      buf.isBody = true;
    } else if (buf.isBody == null && blk.isBody != null) {
      buf.isBody = blk.isBody;
    }
  }

  void upsertToolBlock(ChatBlockVO blk) {
    final callId = blk.toolCallId ?? blk.blockId.replaceFirst('tool:', '');
    final incomingVersion = parseNumericId(blk.version);
    final existing = toolBlocks[blk.blockId];
    if (existing != null &&
        existing.version != null &&
        (incomingVersion == null || incomingVersion < existing.version!)) {
      return;
    }
    toolBlocks[blk.blockId] = _ToolBlockEntry(
      blockId: blk.blockId,
      toolCallId: callId,
      responseId: blk.responseId ?? existing?.responseId,
      order: blk.order,
      status: blk.status,
      toolName: blk.toolName ?? existing?.toolName,
      arguments: blk.arguments ?? existing?.arguments,
      output: blk.output ?? existing?.output,
      version: incomingVersion ?? existing?.version,
      plusLines: blk.plusLines ?? existing?.plusLines,
      minusLines: blk.minusLines ?? existing?.minusLines,
      oldStartLine: blk.oldStartLine ?? existing?.oldStartLine,
      oldEndLine: blk.oldEndLine ?? existing?.oldEndLine,
      newStartLine: blk.newStartLine ?? existing?.newStartLine,
      newEndLine: blk.newEndLine ?? existing?.newEndLine,
      fileRecordId: blk.fileRecordId ?? existing?.fileRecordId,
      executionId: blk.executionId ?? existing?.executionId,
      exitCode: blk.exitCode ?? existing?.exitCode,
      truncated: blk.truncated ?? existing?.truncated,
    );
  }

  void upsertToolFromEvent({
    required String toolCallId,
    required String? responseId,
    required int order,
    required String status,
    String? toolName,
    String? arguments,
    String? output,
  }) {
    final blockId = 'tool:$toolCallId';
    final existing = toolBlocks[blockId];
    final alreadyTerminal = existing != null &&
        existing.status != 'STARTED' &&
        existing.status != 'STREAMING';
    if (alreadyTerminal && status == 'STARTED') return;

    toolBlocks[blockId] = _ToolBlockEntry(
      blockId: blockId,
      toolCallId: toolCallId,
      responseId: responseId ?? existing?.responseId,
      order: existing != null ? existing.order : order,
      status: status,
      toolName: toolName ?? existing?.toolName,
      arguments: arguments ?? existing?.arguments,
      output: output ?? existing?.output,
      version: existing?.version,
      plusLines: existing?.plusLines,
      minusLines: existing?.minusLines,
      oldStartLine: existing?.oldStartLine,
      oldEndLine: existing?.oldEndLine,
      newStartLine: existing?.newStartLine,
      newEndLine: existing?.newEndLine,
      fileRecordId: existing?.fileRecordId,
      executionId: existing?.executionId,
      exitCode: existing?.exitCode,
      truncated: existing?.truncated,
    );
  }

  void markAllTextBlocksComplete() {
    for (final blk in textBlocks.values) {
      blk.complete = true;
    }
  }
}

sealed class _OrderedBlock {
  String get blockId;
  String? get responseId;
  int get order;
}

class _OrderedTextBlock implements _OrderedBlock {
  const _OrderedTextBlock(this.block);
  final _TextBlockEntry block;

  @override
  String get blockId => block.blockId;

  @override
  String? get responseId => block.responseId;

  @override
  int get order => block.order;
}

class _OrderedToolBlock implements _OrderedBlock {
  const _OrderedToolBlock(this.block);
  final _ToolBlockEntry block;

  @override
  String get blockId => block.blockId;

  @override
  String? get responseId => block.responseId;

  @override
  int get order => block.order;
}

int _compareBlockCoords(
  String? respA,
  int orderA,
  String idA,
  String? respB,
  int orderB,
  String idB,
) {
  final na = parseNumericId(respA);
  final nb = parseNumericId(respB);
  if (na != null && nb != null && na != nb) {
    return na.compareTo(nb);
  }
  if (orderA != orderB) return orderA.compareTo(orderB);
  return idA.compareTo(idB);
}

class _TextBlockEntry {
  _TextBlockEntry({
    required this.blockId,
    required this.type,
    required this.responseId,
    required this.order,
  });

  final String blockId;
  final String type;
  String? responseId;
  int order;
  String text = '';
  bool complete = false;
  bool? isBody;
  List<String> imageUrls = const [];
  final Map<int, String> pendingSegments = {};

  void writeDelta(String delta, {int? offset}) {
    if (offset == null || offset < 0) {
      text += delta;
      return;
    }
    if (offset == text.length && pendingSegments.isEmpty) {
      text += delta;
      return;
    }
    if (offset + delta.length <= text.length) {
      return;
    }
    if (offset < text.length) {
      text += delta.substring(text.length - offset);
      return;
    }
    final prev = pendingSegments[offset];
    if (prev == null || delta.length > prev.length) {
      pendingSegments[offset] = delta;
    }
    final keys = pendingSegments.keys.toList()..sort();
    for (final start in keys) {
      if (start > text.length) break;
      final seg = pendingSegments.remove(start)!;
      if (start + seg.length > text.length) {
        text += seg.substring(text.length - start);
      }
    }
  }
}

class _ToolBlockEntry {
  _ToolBlockEntry({
    required this.blockId,
    required this.toolCallId,
    required this.responseId,
    required this.order,
    required this.status,
    this.toolName,
    this.arguments,
    this.output,
    this.version,
    this.plusLines,
    this.minusLines,
    this.oldStartLine,
    this.oldEndLine,
    this.newStartLine,
    this.newEndLine,
    this.fileRecordId,
    this.executionId,
    this.exitCode,
    this.truncated,
  });

  final String blockId;
  final String toolCallId;
  final String? responseId;
  final int order;
  final String status;
  final String? toolName;
  final String? arguments;
  final String? output;
  final BigInt? version;
  final int? plusLines;
  final int? minusLines;
  final int? oldStartLine;
  final int? oldEndLine;
  final int? newStartLine;
  final int? newEndLine;
  final String? fileRecordId;
  final String? executionId;
  final int? exitCode;
  final bool? truncated;
}
