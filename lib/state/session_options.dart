import 'package:flutter/foundation.dart';
import '../api/options_api.dart';

/// 遥控选项状态管理器：读取桌面端配置、写入与失败回滚。
class SessionOptionsController extends ChangeNotifier {
  SessionOptionsController(this._api);

  final OptionsApi _api;

  List<WorkspaceVO> workspaces = const [];
  List<ModelVO> models = const [];
  List<SkillVO> skills = const [];
  List<McpVO> mcps = const [];

  String modelId = '';
  PermissionMode permissionMode = PermissionMode.approvalRequired;
  ReasoningEffort reasoningEffort = ReasoningEffort.medium;
  SubmitMode mode = SubmitMode.auto;
  String skillName = '';
  bool loading = false;

  ModelVO? get currentModel {
    for (final m in models) {
      if (m.id == modelId) return m;
    }
    return null;
  }

  List<ReasoningEffort> get effortOptions => ReasoningEffort.values
      .where((option) => supportsEffort(currentModel, option))
      .toList();

  String workspaceLabel(String? id) {
    if (id == null || id.isEmpty) return '';
    for (final w in workspaces) {
      if (w.id == id) return w.name ?? id;
    }
    return '';
  }

  String get modelLabel => currentModel?.modelName ?? '';

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      final results = await Future.wait<Object?>([
        _api.loadUserConfig().then<Object?>((v) => v).catchError((_) => null),
        _api.listWorkspaces().then<Object?>((v) => v).catchError((_) => const <WorkspaceVO>[]),
        _api.listModels().then<Object?>((v) => v).catchError((_) => const <ModelVO>[]),
        _api.listSkills().then<Object?>((v) => v).catchError((_) => const <SkillVO>[]),
        _api.listMcps().then<Object?>((v) => v).catchError((_) => const <McpVO>[]),
      ]);

      final config = results[0] as UserConfigVO?;
      workspaces = results[1] as List<WorkspaceVO>;
      models = results[2] as List<ModelVO>;
      skills = results[3] as List<SkillVO>;
      mcps = results[4] as List<McpVO>;

      if (config != null) {
        modelId = config.modelId ?? '';
        if (config.permissionMode != null) {
          permissionMode = PermissionMode.fromWire(config.permissionMode);
        }
        if (config.reasoningEffort != null) {
          reasoningEffort = ReasoningEffort.fromWire(config.reasoningEffort);
        }
      }
      reasoningEffort = nearestEffort(currentModel, reasoningEffort);
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void setSubmitMode(SubmitMode next) {
    mode = next;
    notifyListeners();
  }

  void setSkillName(String next) {
    skillName = next;
    notifyListeners();
  }

  Future<void> selectModel(String id) async {
    final prevModel = modelId;
    final prevEffort = reasoningEffort;
    modelId = id;
    final nextEffort = nearestEffort(currentModel, prevEffort);
    reasoningEffort = nextEffort;
    notifyListeners();
    try {
      await _api.updateUserConfig(modelId: id, reasoningEffort: nextEffort);
    } catch (_) {
      modelId = prevModel;
      reasoningEffort = prevEffort;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> selectPermission(PermissionMode next) async {
    final prev = permissionMode;
    permissionMode = next;
    notifyListeners();
    try {
      await _api.updateUserConfig(permissionMode: next);
    } catch (_) {
      permissionMode = prev;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> selectEffort(ReasoningEffort next) async {
    final prev = reasoningEffort;
    reasoningEffort = next;
    notifyListeners();
    try {
      await _api.updateUserConfig(reasoningEffort: next);
    } catch (_) {
      reasoningEffort = prev;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> toggleMcp(String id, bool enabled) async {
    McpVO? target;
    for (final item in mcps) {
      if (item.id == id) {
        target = item;
        break;
      }
    }
    final prev = target?.status;
    if (target != null) {
      target.status = enabled ? 1 : 0;
      notifyListeners();
    }
    try {
      await _api.setMcpEnabled(id, enabled);
    } catch (_) {
      if (target != null && prev != null) {
        target.status = prev;
        notifyListeners();
      }
      rethrow;
    }
  }
}
