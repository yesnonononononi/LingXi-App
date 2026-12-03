/// 后端 `ToolCallVO` 的客户端模型。
class ToolCallVO {
  const ToolCallVO({
    this.id,
    this.conversationId,
    this.sessionMessageId,
    this.executionId,
    this.toolName,
    this.type,
    this.status,
    this.version,
    this.allowedActions = const [],
    this.unavailableReason,
    this.title,
    this.content,
    this.rawInput,
    this.rawOutput,
    this.metaData,
    this.pending,
    this.createdAt,
    this.updatedAt,
  });

  final String? id;
  final String? conversationId;
  final int? sessionMessageId;
  final int? executionId;
  final String? toolName;
  final String? type;
  final String? status;
  final String? version;
  final List<String> allowedActions;
  final String? unavailableReason;
  final String? title;
  final Map<String, dynamic>? content;
  final Object? rawInput;
  final Map<String, dynamic>? rawOutput;
  final Object? metaData;
  final bool? pending;
  final String? createdAt;
  final String? updatedAt;

  factory ToolCallVO.fromJson(Map<String, dynamic> json) {
    final actions = (json['allowedActions'] as List? ?? [])
        .map((e) => e?.toString() ?? '')
        .where((e) => e.isNotEmpty)
        .toList();
    return ToolCallVO(
      id: json['id']?.toString(),
      conversationId: json['conversationId']?.toString(),
      sessionMessageId: json['sessionMessageId'] is num
          ? (json['sessionMessageId'] as num).toInt()
          : null,
      executionId:
          json['executionId'] is num ? (json['executionId'] as num).toInt() : null,
      toolName: json['toolName']?.toString(),
      type: json['type']?.toString(),
      status: json['status']?.toString(),
      version: json['version']?.toString(),
      allowedActions: actions,
      unavailableReason: json['unavailableReason']?.toString(),
      title: json['title']?.toString(),
      content: json['content'] is Map
          ? Map<String, dynamic>.from(json['content'] as Map)
          : null,
      rawInput: json['rawInput'],
      rawOutput: json['rawOutput'] is Map
          ? Map<String, dynamic>.from(json['rawOutput'] as Map)
          : null,
      metaData: json['metaData'],
      pending: json['pending'] is bool ? json['pending'] as bool : null,
      createdAt: json['createdAt']?.toString(),
      updatedAt: json['updatedAt']?.toString(),
    );
  }
}

enum CardKind {
  plan('PLAN', '计划'),
  choice('CHOICE', '提问'),
  command('COMMAND', '命令审批'),
  fileWrite('FILE_WRITE', '文件改动'),
  unavailable('UNAVAILABLE', '未知卡片');

  const CardKind(this.wire, this.label);

  final String wire;
  final String label;
}

enum ApprovalDisplayState { answered, approved, rejected, unknown }

enum PromptCardStatus { pending, inProgress, completed, preparing }

class PromptCard {
  const PromptCard({
    required this.kind,
    required this.toolCallId,
    this.conversationId,
    required this.title,
    required this.content,
    this.options,
    this.workDir,
    this.shell,
    this.command,
    this.path,
    this.intention,
    required this.status,
    this.version,
    this.allowedActions = const [],
    this.unavailableReason,
    required this.pending,
    this.outcome,
    this.answer,
    this.stdout,
    this.exitCode,
    required this.unavailable,
  });

  final CardKind kind;
  final String toolCallId;
  final String? conversationId;
  final String title;
  final String content;
  final List<String>? options;
  final String? workDir;
  final String? shell;
  final String? command;
  final String? path;
  final String? intention;
  final PromptCardStatus status;
  final String? version;
  final List<String> allowedActions;
  final String? unavailableReason;
  final bool pending;
  final String? outcome;
  final String? answer;
  final String? stdout;
  final int? exitCode;
  final bool unavailable;
}

const _approvedOutcomes = {'APPROVED', 'SUCCEEDED'};
const _rejectedOutcomes = {'REJECTED', 'CANCELLED', 'FAILED', 'TIMED_OUT'};
const _answeredOutcomes = {'ANSWERED'};

String normalizeOutcome(String? raw) => (raw ?? '').trim().toUpperCase();

ApprovalDisplayState? resolveApprovalState(String outcome, bool pending) {
  if (_answeredOutcomes.contains(outcome)) return ApprovalDisplayState.answered;
  if (_approvedOutcomes.contains(outcome)) return ApprovalDisplayState.approved;
  if (_rejectedOutcomes.contains(outcome)) return ApprovalDisplayState.rejected;
  return pending ? null : ApprovalDisplayState.unknown;
}

/// 唯一可审批判定：`type == 'PROMISE' && status == 'pending'`（不信任单一字段）。
bool isApprovableCard(ToolCallVO card) {
  return card.type == 'PROMISE' && card.status == 'pending';
}

bool canDecide(PromptCard card, String action) {
  return card.pending && card.allowedActions.contains(action);
}

CardKind resolveCardKind(Object? content) {
  if (content is! Map) return CardKind.unavailable;
  final raw = (content['kind']?.toString() ?? '').trim().toUpperCase();
  for (final kind in CardKind.values) {
    if (kind != CardKind.unavailable && kind.wire == raw) return kind;
  }
  return CardKind.unavailable;
}

String _toText(Object? value) {
  if (value == null) return '';
  return value.toString();
}

String _resolveCardContent(CardKind kind, Map<String, dynamic>? content) {
  if (content == null) return '';
  switch (kind) {
    case CardKind.plan:
      return _toText(content['text']);
    case CardKind.choice:
      return _toText(content['question']);
    case CardKind.command:
      return _toText(content['command']);
    case CardKind.fileWrite:
      return _toText(content['path']);
    case CardKind.unavailable:
      return '';
  }
}

List<String>? _resolveOptions(Map<String, dynamic>? content) {
  final raw = content?['options'];
  if (raw is! List) return null;
  return raw.map((item) => (item ?? '').toString().trim()).where((s) => s.isNotEmpty).toList();
}

PromptCardStatus _resolveCardStatus(String? status) {
  switch ((status ?? '').trim().toLowerCase()) {
    case 'pending':
      return PromptCardStatus.pending;
    case 'in_progress':
      return PromptCardStatus.inProgress;
    case 'completed':
      return PromptCardStatus.completed;
    default:
      return PromptCardStatus.preparing;
  }
}

/// 把权威 [ToolCallVO] 映射为卡片视图模型。
PromptCard toPromptCard(ToolCallVO card) {
  final content = card.content;
  final rawOutput = card.rawOutput;
  final kind = resolveCardKind(content);
  final planTitle = _toText(content?['title']);
  final exitCodeRaw = rawOutput?['exitCode'];

  String? nonEmptyText(Object? value) {
    final s = _toText(value);
    return s.isEmpty ? null : s;
  }

  return PromptCard(
    kind: kind,
    toolCallId: card.id ?? '',
    conversationId: card.conversationId,
    title: planTitle.isNotEmpty ? planTitle : (card.title ?? ''),
    content: _resolveCardContent(kind, content),
    options: kind == CardKind.choice ? _resolveOptions(content) : null,
    workDir: nonEmptyText(content?['workDir']),
    shell: nonEmptyText(content?['shell']),
    command: nonEmptyText(content?['command']),
    path: nonEmptyText(content?['path']),
    intention: nonEmptyText(content?['intention']),
    status: _resolveCardStatus(card.status),
    version: card.version,
    allowedActions: card.allowedActions,
    unavailableReason: card.unavailableReason,
    pending: isApprovableCard(card),
    outcome: rawOutput?['outcome']?.toString(),
    answer: nonEmptyText(rawOutput?['answer']),
    stdout: nonEmptyText(rawOutput?['stdout']),
    exitCode: exitCodeRaw is int
        ? exitCodeRaw
        : (exitCodeRaw is num ? exitCodeRaw.toInt() : null),
    unavailable: kind == CardKind.unavailable,
  );
}
