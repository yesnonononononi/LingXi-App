/// 工具行的展示元信息：意图、作用对象与命令行。
class ToolMeta {
  const ToolMeta({
    required this.intention,
    required this.target,
    required this.command,
  });

  final String intention;
  final String target;
  final String command;
}

const List<String> _intentionKeys = [
  'description',
  'intention',
  'title',
  'question',
  'task',
];

const List<String> _targetKeys = [
  'pattern',
  'keyword',
  'wikiName',
  'name',
  'url',
  'path',
];

Map<String, dynamic> _toArgs(Object? rawInput) {
  if (rawInput is! Map) return const {};
  final args = rawInput['args'];
  if (args is! Map) return const {};
  return Map<String, dynamic>.from(args);
}

String _firstText(Map<String, dynamic> args, List<String> keys) {
  for (final key in keys) {
    final value = args[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
  }
  return '';
}

/// 从 `rawInput.args` 提取工具意图与作用对象，与桌面端同一优先级。
ToolMeta resolveToolMeta(Object? rawInput) {
  final args = _toArgs(rawInput);
  final target = _firstText(args, _targetKeys);
  final intention = _firstText(args, _intentionKeys);
  return ToolMeta(
    intention: intention.isNotEmpty ? intention : target,
    target: target,
    command: _firstText(args, const ['command']),
  );
}
