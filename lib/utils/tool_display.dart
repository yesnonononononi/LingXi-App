import 'dart:convert';

import 'tool_call_card.dart';
import 'tool_meta.dart';

/// PC 端工具短渲染名映射（对应 `frontend/src/utils/toolDisplayNames.ts`）。
const Map<String, String> _toolRenderNames = {
  'read_file': '读取文件',
  'search_files': '检索文件内容',
  'load_memory': '读取项目记忆',
  'search_wiki': '检索项目记忆',
  'write_wiki': '写入项目记忆',
  'edit_wiki': '编辑项目记忆',
  'write_user_memory': '写用户记忆',
  'read_image': '读取图片',
  'generate_image': '生成图片',
  'edit_file': '编辑文件',
  'write_file': '写入文件',
  'delete_file': '删除文件',
  'execute_command': '执行命令',
  'manage_command': '确认后台任务状态',
  'require_choice': '请求用户选择',
  'create_plan': '创建计划',
  'create_checklist': '创建执行清单',
  'get_current_checklist': '查看当前执行清单',
  'get_checklist': '按标识查看执行清单',
  'update_checklist_step': '更新清单步骤',
  'modify_checklist': '修改执行清单',
  'delete_checklist': '删除执行清单',
  'call_sub_agent': '调用子 Agent',
  'send_mail_to_agent': '发送 Agent 邮件',
  'peek_teammate_state': '查看队员状态',
  'terminate_sub_agent': '终止子代理',
  'compact_context': '压缩上下文',
  'search_tool': '检索工具',
  'list_mcp_tools': '列举 MCP 工具',
  'call_mcp_tool': '调用 MCP 工具',
  'read_skill': '读取技能',
  'create_scheduled_task': '创建定时任务',
  'list_scheduled_tasks': '查看定时任务',
};

/// 工具渲染名：对齐 PC 端 `resolveToolRenderName`，支持 `mcp_<server>_<tool>` 拆解。
String resolveToolRenderName(String? toolName) {
  if (toolName == null || toolName.trim().isEmpty) return '';
  final trimmed = toolName.trim();
  final known = _toolRenderNames[trimmed];
  if (known != null) return known;
  if (trimmed.startsWith('mcp_')) {
    final rest = trimmed.substring(4);
    final sep = rest.indexOf('_');
    if (sep > 0 && sep + 1 < rest.length) {
      return rest.substring(sep + 1);
    }
    return rest.endsWith('_') ? rest.substring(0, rest.length - 1) : rest;
  }
  return trimmed;
}

/// 提取路径最后一段文件名（对齐 PC `extractLastSegment`）。
String extractLastSegment(String? path) {
  if (path == null) return '';
  final cleaned = cleanDisplayPath(path);
  if (cleaned.isEmpty) return '';
  final normalized = cleaned.replaceAll('\\', '/');
  final parts = normalized.split('/').where((s) => s.isNotEmpty).toList();
  return parts.isEmpty ? cleaned : parts.last;
}

/// 清理工具展示路径中的冗余引号与首尾空白。
String cleanDisplayPath(String raw) {
  final s = raw.trim();
  if (s.length >= 2 &&
      ((s.startsWith('"') && s.endsWith('"')) || (s.startsWith("'") && s.endsWith("'")))) {
    return s.substring(1, s.length - 1);
  }
  return s;
}

bool _isReadFileTool(String? toolName) => toolName == 'read_file' || toolName == 'read_image';

bool _isFileMutationTool(String? toolName) =>
    toolName == 'edit_file' || toolName == 'write_file' || toolName == 'delete_file';

/// 判断工具目标是否为需要提炼文件名并用 Tooltip 展示全路径的文件路径工具。
bool isFilePathTool(String? toolName) =>
    _isReadFileTool(toolName) || _isFileMutationTool(toolName);

/// 对齐 PC 端 `canExpandToolRow`：读文件无需展开；编辑工具未终结前不展开半截 diff。
bool canExpandToolRow(String? toolName, String? status) {
  if (toolName == null || toolName.isEmpty) return false;
  final s = (status ?? '').toLowerCase();
  if (_isFileMutationTool(toolName) && (s == 'in_progress' || s == 'pending')) {
    return false;
  }
  return !_isReadFileTool(toolName);
}

enum ToolCategoryKind {
  fileSearch,
  fileDelete,
  fileWrite,
  fileEdit,
  fileDoc,
  imageRead,
  imageGenerate,
  skill,
  memoryRead,
  mail,
  checklist,
  plan,
  schedule,
  choice,
  subAgent,
  peek,
  terminate,
  compact,
  command,
  manageCommand,
  mcpCall,
  other,
}

ToolCategoryKind resolveToolCategoryKind(String? toolName) {
  switch (toolName) {
    case 'search_files':
    case 'search_wiki':
    case 'search_tool':
      return ToolCategoryKind.fileSearch;
    case 'delete_file':
      return ToolCategoryKind.fileDelete;
    case 'write_file':
      return ToolCategoryKind.fileWrite;
    case 'edit_file':
    case 'edit_wiki':
    case 'write_wiki':
      return ToolCategoryKind.fileEdit;
    case 'read_image':
      return ToolCategoryKind.imageRead;
    case 'generate_image':
      return ToolCategoryKind.imageGenerate;
    case 'read_skill':
      return ToolCategoryKind.skill;
    case 'load_memory':
    case 'write_user_memory':
      return ToolCategoryKind.memoryRead;
    case 'send_mail_to_agent':
      return ToolCategoryKind.mail;
    case 'create_checklist':
    case 'get_current_checklist':
    case 'get_checklist':
    case 'update_checklist_step':
    case 'modify_checklist':
    case 'delete_checklist':
    case 'list_mcp_tools':
      return ToolCategoryKind.checklist;
    case 'create_plan':
      return ToolCategoryKind.plan;
    case 'create_scheduled_task':
    case 'list_scheduled_tasks':
      return ToolCategoryKind.schedule;
    case 'require_choice':
      return ToolCategoryKind.choice;
    case 'call_sub_agent':
      return ToolCategoryKind.subAgent;
    case 'peek_teammate_state':
      return ToolCategoryKind.peek;
    case 'terminate_sub_agent':
      return ToolCategoryKind.terminate;
    case 'compact_context':
      return ToolCategoryKind.compact;
    case 'execute_command':
      return ToolCategoryKind.command;
    case 'manage_command':
      return ToolCategoryKind.manageCommand;
    case 'call_mcp_tool':
      return ToolCategoryKind.mcpCall;
    case 'read_file':
      return ToolCategoryKind.fileDoc;
    default:
      if (toolName != null && toolName.startsWith('mcp_')) {
        return ToolCategoryKind.mcpCall;
      }
      return ToolCategoryKind.other;
  }
}

/// 过程时间线上的单步条目（思考 / 工具调用 / 过程叙述文本）。
sealed class ProcessTimelineStep {
  const ProcessTimelineStep(this.id);
  final String id;
}

class ThoughtProcessStep extends ProcessTimelineStep {
  const ThoughtProcessStep({
    required String id,
    required this.text,
    required this.streaming,
  }) : super(id);

  final String text;
  final bool streaming;
}

class ToolProcessStep extends ProcessTimelineStep {
  const ToolProcessStep({
    required String id,
    required this.toolCall,
  }) : super(id);

  final ToolCallVO toolCall;
}

class TextProcessStep extends ProcessTimelineStep {
  const TextProcessStep({
    required String id,
    required this.text,
    required this.streaming,
  }) : super(id);

  final String text;
  final bool streaming;
}

sealed class ProcessPart {
  const ProcessPart(this.id);
  final String id;
}

class ProcessSegment extends ProcessPart {
  ProcessSegment({
    required String id,
    required this.items,
    required this.closed,
  }) : super(id);

  final List<ProcessTimelineStep> items;
  bool closed;
}

class ProcessTextPart extends ProcessPart {
  const ProcessTextPart({
    required String id,
    required this.step,
  }) : super(id);

  final TextProcessStep step;
}

/// 按过程文本边界将连续思考/工具步骤切成折叠段（对齐 PC `buildProcessSegments`）。
List<ProcessPart> buildProcessParts(List<ProcessTimelineStep> steps) {
  final parts = <ProcessPart>[];
  ProcessSegment? current;

  for (final step in steps) {
    if (step is TextProcessStep) {
      if (current != null) {
        current.closed = true;
        current = null;
      }
      parts.add(ProcessTextPart(id: step.id, step: step));
      continue;
    }
    if (current == null) {
      current = ProcessSegment(id: 'seg:${step.id}', items: [], closed: false);
      parts.add(current);
    }
    current.items.add(step);
  }
  return parts;
}

enum ProcessSegmentMode { live, summary }

enum ProcessPreviewKind { text, value, none }

class ProcessHeadline {
  const ProcessHeadline({
    required this.title,
    required this.preview,
    required this.previewKind,
    required this.status,
  });

  final String title;
  final String preview;
  final ProcessPreviewKind previewKind;
  final String status;
}

class ProcessSegmentView {
  const ProcessSegmentView({
    required this.segment,
    required this.mode,
    required this.sweep,
    required this.headline,
    required this.runningCount,
    required this.pendingCount,
  });

  final ProcessSegment segment;
  final ProcessSegmentMode mode;
  final bool sweep;
  final ProcessHeadline headline;
  final int runningCount;
  final int pendingCount;
}

sealed class ProcessDerivedPart {
  const ProcessDerivedPart();
}

class ProcessDerivedSegment extends ProcessDerivedPart {
  const ProcessDerivedSegment(this.view);
  final ProcessSegmentView view;
}

class ProcessDerivedText extends ProcessDerivedPart {
  const ProcessDerivedText(this.part);
  final ProcessTextPart part;
}

/// 派生每段的过程折叠行视图模型，保证整组过程至多只有最后一段 live 扫光（对齐 PC `deriveProcessViews`）。
List<ProcessDerivedPart> deriveProcessViews(
  List<ProcessPart> parts, {
  required bool ongoing,
}) {
  final draft = <ProcessDerivedPart>[];
  var liveIndex = -1;

  for (final part in parts) {
    if (part is ProcessTextPart) {
      draft.add(ProcessDerivedText(part));
      continue;
    }
    final seg = part as ProcessSegment;
    final summary = _summarizeSegment(seg.items);
    final mode = (seg.closed && summary.runningCount <= 0 && summary.pendingCount <= 0) || !ongoing
        ? ProcessSegmentMode.summary
        : ProcessSegmentMode.live;
    if (mode == ProcessSegmentMode.live) {
      liveIndex = draft.length;
    }
    draft.add(
      ProcessDerivedSegment(
        ProcessSegmentView(
          segment: seg,
          mode: mode,
          sweep: false,
          headline: _formatHeadline(summary, active: mode == ProcessSegmentMode.live),
          runningCount: summary.runningCount,
          pendingCount: summary.pendingCount,
        ),
      ),
    );
  }

  if (liveIndex >= 0) {
    final target = draft[liveIndex];
    if (target is ProcessDerivedSegment) {
      draft[liveIndex] = ProcessDerivedSegment(
        ProcessSegmentView(
          segment: target.view.segment,
          mode: target.view.mode,
          sweep: true,
          headline: target.view.headline,
          runningCount: target.view.runningCount,
          pendingCount: target.view.pendingCount,
        ),
      );
    }
  }
  return draft;
}

class _SegmentSummary {
  const _SegmentSummary({
    required this.toolNames,
    required this.targets,
    required this.runningCount,
    required this.pendingCount,
    required this.latest,
  });

  final List<String> toolNames;
  final List<String> targets;
  final int runningCount;
  final int pendingCount;
  final ProcessTimelineStep? latest;
}

String _basename(String path) => extractLastSegment(path);

_SegmentSummary _summarizeSegment(List<ProcessTimelineStep> items) {
  final toolNames = <String>[];
  final targets = <String>[];
  var runningCount = 0;
  var pendingCount = 0;
  ProcessTimelineStep? latest;

  for (final item in items) {
    latest = item;
    if (item is ThoughtProcessStep) {
      if (item.streaming) runningCount += 1;
      continue;
    }
    if (item is ToolProcessStep) {
      final tc = item.toolCall;
      final name = resolveToolRenderName(tc.toolName);
      if (name.isNotEmpty && !toolNames.contains(name)) {
        toolNames.add(name);
      }
      final meta = resolveToolMeta(tc.rawInput);
      final target = meta.target.isNotEmpty ? _basename(meta.target) : meta.intention;
      if (target.isNotEmpty && !targets.contains(target)) {
        targets.add(target);
      }
      final st = (tc.status ?? '').toLowerCase();
      if (st == 'in_progress') {
        runningCount += 1;
      } else if (st == 'pending') {
        pendingCount += 1;
      }
    }
  }
  return _SegmentSummary(
    toolNames: toolNames,
    targets: targets,
    runningCount: runningCount,
    pendingCount: pendingCount,
    latest: latest,
  );
}

ProcessHeadline _formatHeadline(_SegmentSummary summary, {required bool active}) {
  const maxNames = 3;
  const maxTargets = 3;
  const maxPreviewChars = 320;

  String title;
  if (active) {
    final latest = summary.latest;
    if (latest is ToolProcessStep) {
      title = resolveToolRenderName(latest.toolCall.toolName);
      if (title.isEmpty) title = '工具调用';
    } else {
      title = '思考';
    }
  } else {
    if (summary.toolNames.isEmpty) {
      title = '思考';
    } else if (summary.toolNames.length <= maxNames) {
      title = summary.toolNames.join('、');
    } else {
      title = '${summary.toolNames.take(maxNames).join('、')} 等 ${summary.toolNames.length} 类操作';
    }
  }

  String preview = '';
  var previewKind = ProcessPreviewKind.none;
  if (active) {
    final latest = summary.latest;
    if (latest is ThoughtProcessStep) {
      final raw = latest.text;
      final tail = raw.length > maxPreviewChars ? raw.substring(raw.length - maxPreviewChars) : raw;
      final compact = tail.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (compact.isNotEmpty) {
        preview = compact;
        previewKind = ProcessPreviewKind.text;
      }
    } else if (latest is ToolProcessStep) {
      final meta = resolveToolMeta(latest.toolCall.rawInput);
      final v = meta.target.isNotEmpty
          ? _basename(meta.target)
          : (meta.intention.isNotEmpty ? meta.intention : meta.command);
      if (v.isNotEmpty) {
        preview = v;
        previewKind = ProcessPreviewKind.value;
      }
    }
  } else if (summary.targets.isNotEmpty) {
    preview = summary.targets.length <= maxTargets
        ? summary.targets.join('、')
        : '${summary.targets.take(maxTargets).join('、')} 等 ${summary.targets.length} 个目标';
    previewKind = ProcessPreviewKind.value;
  }

  final statusParts = <String>[
    if (summary.pendingCount > 0) '${summary.pendingCount} 项待确认',
    if (!active && summary.runningCount > 0) '${summary.runningCount} 项执行中',
  ];

  return ProcessHeadline(
    title: title,
    preview: preview,
    previewKind: previewKind,
    status: statusParts.join('、'),
  );
}

/// 格式化轮次总耗时（对齐 PC `formatDurationOrPlaceholder`）。
String formatTurnDuration(int? elapsedMs) {
  if (elapsedMs == null || elapsedMs <= 0) return '';
  if (elapsedMs < 1000) return '${elapsedMs}ms';
  final seconds = elapsedMs / 1000.0;
  if (seconds < 60) return '${seconds.toStringAsFixed(1)}s';
  final mins = elapsedMs ~/ 60000;
  final remSec = ((elapsedMs % 60000) / 1000.0).round();
  return '${mins}m ${remSec}s';
}

/// 格式化 token 计数（对齐 PC 紧凑显示）。
String formatTokenCount(int? tokens) {
  if (tokens == null || tokens <= 0) return '';
  if (tokens < 1000) return '$tokens';
  return '${(tokens / 1000.0).toStringAsFixed(1)}k';
}

final RegExp _truncationMarkRe = RegExp(r'\[OUTPUT_TRUNCATED\]');
final RegExp _exitCodeSuffixRe = RegExp(r'\s*Exiting code\s*:\s*(-?\d+)\s*$');

/// 终端工具执行结果视图模型（对齐 PC `CommandOutputResult.vue` + `toolResultPayload.ts`）。
class CommandResultView {
  const CommandResultView({
    this.isBackground = false,
    this.taskId = '',
    this.backgroundMessage = '',
    this.stdout = '',
    this.exitCode,
    this.truncated = false,
    this.error = '',
  });

  final bool isBackground;
  final String taskId;
  final String backgroundMessage;
  final String stdout;
  final int? exitCode;
  final bool truncated;
  final String error;
}

/// 解析终端工具执行结果，剥离外层 JSON 信封与尾部 `Exiting code :N`。
CommandResultView parseCommandResult({
  required Map<String, dynamic>? rawOutput,
  required Object? metaData,
  required String? unavailableReason,
  int maxChars = 8000,
}) {
  final errReason = (unavailableReason ?? '').trim();
  if (rawOutput == null) {
    return CommandResultView(error: errReason);
  }

  final taskId = (rawOutput['taskId'] ?? '').toString().trim();
  if (taskId.isNotEmpty) {
    final bgMsg = (rawOutput['message'] ?? '').toString().trim();
    return CommandResultView(
      isBackground: true,
      taskId: taskId,
      backgroundMessage: bgMsg.isEmpty ? '已转入后台执行' : bgMsg,
      error: errReason,
    );
  }

  String rawStdout = '';
  if (rawOutput.containsKey('output') || rawOutput.containsKey('stdout')) {
    rawStdout = (rawOutput['output'] ?? rawOutput['stdout'] ?? '').toString();
  } else if (rawOutput.isNotEmpty) {
    rawStdout = const JsonEncoder.withIndent('  ').convert(rawOutput);
  }

  Map<String, dynamic>? cmdMeta;
  if (metaData is Map) {
    final inner = metaData['_meta'] is Map
        ? (metaData['_meta'] as Map)['commandOutput']
        : metaData['commandOutput'];
    if (inner is Map) {
      cmdMeta = inner.map((k, v) => MapEntry(k.toString(), v));
    }
  }

  int? exitCode;
  final metaExitCode = cmdMeta?['exitCode'];
  if (metaExitCode is num) {
    exitCode = metaExitCode.toInt();
  } else {
    final m = _exitCodeSuffixRe.firstMatch(rawStdout);
    if (m != null) {
      exitCode = int.tryParse(m.group(1) ?? '');
    }
  }

  var truncated = cmdMeta?['truncated'] == true || _truncationMarkRe.hasMatch(rawStdout);
  var stdout = rawStdout.replaceFirst(_exitCodeSuffixRe, '');
  if (stdout.length > maxChars) {
    final total = stdout.length;
    stdout = '${stdout.substring(0, maxChars)}\n…（已截断，完整共 $total 字符）';
    truncated = true;
  }

  final outputErr = (rawOutput['error'] ?? '').toString().trim();
  final combinedErr = errReason.isNotEmpty ? errReason : outputErr;

  return CommandResultView(
    stdout: stdout,
    exitCode: exitCode,
    truncated: truncated,
    error: combinedErr,
  );
}
