import 'http_client.dart';

enum PermissionMode {
  approvalRequired('APPROVAL_REQUIRED', '审批模式', '每条命令都要你批准，文件只能在工作区内读写'),
  delegatedApproval('DELEGATED_APPROVAL', '代我审批', '只有危险命令需要批准'),
  fullAccess('FULL_ACCESS', '完全访问', '命令不再审批，可访问工作区外的文件');

  const PermissionMode(this.wire, this.label, this.detail);

  final String wire;
  final String label;
  final String detail;

  static PermissionMode fromWire(String? raw) {
    for (final mode in PermissionMode.values) {
      if (mode.wire == raw) return mode;
    }
    return PermissionMode.approvalRequired;
  }
}

enum SubmitMode {
  auto('AUTO', '自动', '直接执行'),
  plan('PLAN', '先出方案', '只读，先给方案等你批准'),
  ask('ASK', '只读问答', '只读，不写文件不改代码');

  const SubmitMode(this.wire, this.label, this.detail);

  final String wire;
  final String label;
  final String detail;
}

enum ReasoningEffort {
  off('off', '关闭'),
  low('low', '低'),
  medium('medium', '中'),
  high('high', '高'),
  xhigh('xhigh', '极高'),
  max('max', '拉满');

  const ReasoningEffort(this.wire, this.label);

  final String wire;
  final String label;

  static ReasoningEffort fromWire(String? raw) {
    for (final item in ReasoningEffort.values) {
      if (item.wire == raw) return item;
    }
    return ReasoningEffort.medium;
  }
}

class UserConfigVO {
  const UserConfigVO({
    this.modelId,
    this.permissionMode,
    this.reasoningEffort,
  });

  final String? modelId;
  final String? permissionMode;
  final String? reasoningEffort;

  factory UserConfigVO.fromJson(Map<String, dynamic>? json) {
    return UserConfigVO(
      modelId: json?['modelId']?.toString(),
      permissionMode: json?['permissionMode']?.toString(),
      reasoningEffort: json?['reasoningEffort']?.toString(),
    );
  }
}

class WorkspaceVO {
  const WorkspaceVO({required this.id, this.name, this.workDir});

  final String id;
  final String? name;
  final String? workDir;

  factory WorkspaceVO.fromJson(Map<String, dynamic> json) {
    return WorkspaceVO(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString(),
      workDir: json['workDir']?.toString(),
    );
  }
}

class ModelVO {
  const ModelVO({
    required this.id,
    this.modelName,
    this.providerName,
    this.reasoningEfforts = const [],
  });

  final String id;
  final String? modelName;
  final String? providerName;
  final List<String> reasoningEfforts;

  factory ModelVO.fromJson(Map<String, dynamic> json) {
    final efforts = (json['reasoningEfforts'] as List? ?? [])
        .map((e) => e?.toString() ?? '')
        .where((e) => e.isNotEmpty)
        .toList();
    return ModelVO(
      id: json['id']?.toString() ?? '',
      modelName: json['modelName']?.toString(),
      providerName: json['providerName']?.toString(),
      reasoningEfforts: efforts,
    );
  }
}

class SkillVO {
  const SkillVO({required this.name, this.description});

  final String name;
  final String? description;

  factory SkillVO.fromJson(Map<String, dynamic> json) {
    return SkillVO(
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString(),
    );
  }
}

class McpVO {
  McpVO({
    required this.id,
    this.name,
    this.description,
    this.status,
  });

  final String id;
  final String? name;
  final String? description;
  int? status;

  factory McpVO.fromJson(Map<String, dynamic> json) {
    return McpVO(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString(),
      description: json['description']?.toString(),
      status: json['status'] is num ? (json['status'] as num).toInt() : null,
    );
  }
}

bool supportsEffort(ModelVO? model, ReasoningEffort effort) {
  final supported = model?.reasoningEfforts;
  if (supported == null || supported.isEmpty) return true;
  return supported.contains(effort.wire);
}

ReasoningEffort nearestEffort(ModelVO? model, ReasoningEffort current) {
  if (supportsEffort(model, current)) return current;
  for (final option in ReasoningEffort.values) {
    if (supportsEffort(model, option)) return option;
  }
  return ReasoningEffort.medium;
}

/// 桌面端全局配置与资源清单遥控接口。
class OptionsApi {
  OptionsApi(this._http);

  final LxHttpClient _http;

  Future<UserConfigVO> loadUserConfig() {
    return _http.request<UserConfigVO>(
      '/config/current',
      decoder: (raw) => UserConfigVO.fromJson(
        raw is Map ? Map<String, dynamic>.from(raw) : null,
      ),
    );
  }

  Future<void> updateUserConfig({
    String? modelId,
    PermissionMode? permissionMode,
    ReasoningEffort? reasoningEffort,
  }) {
    return _http.request<void>(
      '/config/current/update',
      method: 'POST',
      data: {
        'modelId': ?modelId,
        if (permissionMode != null) 'permissionMode': permissionMode.wire,
        if (reasoningEffort != null) 'reasoningEffort': reasoningEffort.wire,
      },
      decoder: (_) {},
    );
  }

  Future<List<WorkspaceVO>> listWorkspaces() {
    return _http.request<List<WorkspaceVO>>(
      '/workspace/list?page=1&pageSize=100',
      decoder: (raw) {
        final records = raw is Map ? (raw['records'] as List? ?? []) : const [];
        return records
            .whereType<Map>()
            .map((e) => WorkspaceVO.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
    );
  }

  Future<List<ModelVO>> listModels() {
    return _http.request<List<ModelVO>>(
      '/model/list?page=1&pageSize=200',
      decoder: (raw) {
        final records = raw is Map ? (raw['records'] as List? ?? []) : const [];
        return records
            .whereType<Map>()
            .map((e) => ModelVO.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
    );
  }

  Future<List<SkillVO>> listSkills() {
    return _http.request<List<SkillVO>>(
      '/skill/list',
      decoder: (raw) {
        if (raw is! List) return const [];
        return raw
            .whereType<Map>()
            .map((e) => SkillVO.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
    );
  }

  Future<List<McpVO>> listMcps() {
    return _http.request<List<McpVO>>(
      '/mcp/list?page=1&pageSize=100',
      decoder: (raw) {
        final records = raw is Map ? (raw['records'] as List? ?? []) : const [];
        return records
            .whereType<Map>()
            .map((e) => McpVO.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      },
    );
  }

  /// 局部更新 MCP 启停状态：只带 id 与 status，避免覆盖后端其它容错字段。
  Future<void> setMcpEnabled(String id, bool enabled) {
    return _http.request<void>(
      '/mcp/update',
      method: 'POST',
      data: {'id': id, 'status': enabled ? 1 : 0},
      decoder: (_) {},
    );
  }
}
