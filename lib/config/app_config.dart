import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 已接入的电脑端绑定关系。
///
/// 与旧模型最大的区别：`token` **可以为空**。访问令牌是短期凭证，由本机私钥随时换新；
/// 真正决定「还认得这台电脑」的是 `deviceId` + 后端身份（`instanceId` + `fingerprint`）。
class PairConfig {
  const PairConfig({
    required this.baseUrl,
    required this.token,
    required this.deviceId,
    required this.deviceName,
    this.instanceId = '',
    this.fingerprint = '',
    this.tokenExpiresAt,
  });

  final String baseUrl;

  /// 当前令牌；空表示手上没有（尚未换到或已过期），不代表需要重新接入。
  final String token;

  final String deviceId;
  final String deviceName;

  /// 后端实例标识；换令牌时按它归档，也用于识别「换了一台后端」。
  final String instanceId;

  /// 后端签署密钥指纹；与记录不符即拒绝续期。
  final String fingerprint;

  final DateTime? tokenExpiresAt;

  /// 是否具备续期条件：设备标识与后端身份都记着才谈得上换令牌。
  bool get canRenew =>
      deviceId.isNotEmpty && instanceId.isNotEmpty && fingerprint.isNotEmpty;

  /// 令牌缺失或即将过期（留一分钟余量，避免请求正好卡在过期瞬间）。
  bool needsRenewal({DateTime? now}) {
    if (token.isEmpty || tokenExpiresAt == null) return true;
    final remaining = tokenExpiresAt!.difference(now ?? DateTime.now());
    return remaining < const Duration(minutes: 1);
  }

  /// 换到新令牌后的副本。
  PairConfig withToken(String nextToken, DateTime expiresAt) {
    return PairConfig(
      baseUrl: baseUrl,
      token: nextToken,
      deviceId: deviceId,
      deviceName: deviceName,
      instanceId: instanceId,
      fingerprint: fingerprint,
      tokenExpiresAt: expiresAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'token': token,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'instanceId': instanceId,
        'fingerprint': fingerprint,
        'tokenExpiresAt': tokenExpiresAt?.toIso8601String(),
      };

  /// 仅用于旧版本明文记录的迁移读取。
  static PairConfig? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final baseUrl = json['baseUrl']?.toString().trim() ?? '';
    if (baseUrl.isEmpty) return null;
    return PairConfig(
      baseUrl: baseUrl,
      token: json['token']?.toString().trim() ?? '',
      deviceId: json['deviceId']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? '',
    );
  }
}

/// 记忆的后端地址与设备名（凭证失效时不丢失，方便直接输接入码重连）。
///
/// 这里刻意不含 token：地址与设备名是**非机密**的重连线索，
/// 而 token 是可直接驱动电脑端 Agent 的凭证，两者必须分开存放。
class RememberedEndpoint {
  const RememberedEndpoint({required this.baseUrl, required this.deviceName});

  final String baseUrl;
  final String deviceName;
}

/// 去除尾斜杠并归一地址格式。
String normalizeBaseUrl(String raw) {
  return raw.trim().replaceAll(RegExp(r'/+$'), '');
}

/// 本地配置与主题偏好存储。
///
/// 启动时通过 [init] 加载一次进内存缓存，之后同步读取、异步落盘，
/// 避免每次发请求都等待异步磁盘读取。
///
/// token 不进 SharedPreferences：那份存储是明文（Android 上是普通的 XML 偏好文件），
/// 而 token 等于电脑端 Agent 的控制权；设备开了云备份或被 root 之后，明文凭证就是直接抄走。
/// token 单独放平台密钥库（Android Keystore / iOS Keychain），
/// 地址与设备标识这类非机密项仍走 SharedPreferences。
class AppConfigStore extends ChangeNotifier {
  /// 旧版把整个 PairConfig 塞在这里，迁移时读一次并立刻删除。
  static const _legacyConfigKey = 'lingxi.remote.config.v1';
  static const _endpointKey = 'lingxi.remote.endpoint.v1';
  static const _themeModeKey = 'lingxi.theme.mode.v1';

  /// 密钥库里的 token 键名。
  static const _secureTokenKey = 'lingxi.remote.token.v1';

  /// 设备标识与后端身份的键名（不敏感，与 token 分开存）。
  static const _serverKey = 'lingxi.remote.server.v1';

  /// 旧版单独存过设备标识；迁移时读一次并删除。
  static const _legacyDeviceIdKey = 'lingxi.remote.deviceId.v1';

  SharedPreferences? _prefs;
  FlutterSecureStorage? _secure;
  PairConfig? _config;
  RememberedEndpoint? _endpoint;
  ThemeMode _themeMode = ThemeMode.system;

  PairConfig? get config => _config;
  RememberedEndpoint? get endpoint => _endpoint;
  ThemeMode get themeMode => _themeMode;

  /// 密钥库句柄：测试可注入内存实现，生产走平台默认实现。
  @visibleForTesting
  set secureStorageForTesting(FlutterSecureStorage storage) => _secure = storage;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;
    _secure ??= const FlutterSecureStorage();

    _endpoint = _readEndpoint(prefs);
    _themeMode = _readThemeMode(prefs);
    _config = await _readConfig(prefs);
  }

  RememberedEndpoint? _readEndpoint(SharedPreferences prefs) {
    final rawEndpoint = prefs.getString(_endpointKey);
    if (rawEndpoint == null || rawEndpoint.isEmpty) return null;
    try {
      final decoded = jsonDecode(rawEndpoint) as Map<String, dynamic>;
      final url = decoded['baseUrl']?.toString().trim() ?? '';
      if (url.isEmpty) return null;
      return RememberedEndpoint(
        baseUrl: url,
        deviceName: decoded['deviceName']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  ThemeMode _readThemeMode(SharedPreferences prefs) {
    switch (prefs.getString(_themeModeKey)) {
      case 'dark':
        return ThemeMode.dark;
      case 'light':
        return ThemeMode.light;
      default:
        return ThemeMode.system;
    }
  }

  /// 读绑定关系：token 从密钥库，地址与设备标识从偏好文件。
  ///
  /// 兼容旧版本：偏好文件里若还留着明文 PairConfig，读出来、搬进密钥库并立刻删除那条记录。
  /// 旧记录没有后端身份，因而不可续期 —— 这类用户会被引导重新接入一次，属于预期的迁移代价。
  Future<PairConfig?> _readConfig(SharedPreferences prefs) async {
    final secure = _secure!;
    final legacy = prefs.getString(_legacyConfigKey);
    if (legacy != null && legacy.isNotEmpty) {
      final migrated = _migrateLegacy(legacy);
      if (migrated != null) {
        if (migrated.token.isNotEmpty) {
          await secure.write(key: _secureTokenKey, value: migrated.token);
        }
        await prefs.remove(_legacyConfigKey);
        await _writeEndpoint(prefs, migrated.baseUrl, migrated.deviceName);
        await _writeServer(prefs, deviceId: migrated.deviceId);
        _endpoint = RememberedEndpoint(
          baseUrl: migrated.baseUrl,
          deviceName: migrated.deviceName,
        );
        // 旧记录没有后端身份，因此不可续期：旧令牌用完即止，之后引导重新接入。
        return migrated;
      } else {
        // 内容不合法就丢掉，避免每次启动都重试迁移。
        await prefs.remove(_legacyConfigKey);
      }
    }

    final endpoint = _endpoint;
    if (endpoint == null) return null;

    final token = (await secure.read(key: _secureTokenKey))?.trim() ?? '';
    final binding = _readServer(prefs) ?? _ServerBinding(deviceId: prefs.getString(_legacyDeviceIdKey) ?? '');
    if (binding.deviceId.isEmpty) {
      // 从未接入成功过：留在接入页。
      return null;
    }
    return PairConfig(
      baseUrl: endpoint.baseUrl,
      token: token,
      deviceId: binding.deviceId,
      deviceName: endpoint.deviceName,
      instanceId: binding.instanceId,
      fingerprint: binding.fingerprint,
      tokenExpiresAt: binding.tokenExpiresAt,
    );
  }

  PairConfig? _migrateLegacy(String raw) {
    try {
      return PairConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>?);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveConfig(PairConfig next) async {
    final normalized = PairConfig(
      baseUrl: normalizeBaseUrl(next.baseUrl),
      token: next.token.trim(),
      deviceId: next.deviceId,
      deviceName: next.deviceName,
      instanceId: next.instanceId,
      fingerprint: next.fingerprint,
      tokenExpiresAt: next.tokenExpiresAt,
    );
    _config = normalized;
    _endpoint = RememberedEndpoint(
      baseUrl: normalized.baseUrl,
      deviceName: normalized.deviceName,
    );

    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _secure ??= const FlutterSecureStorage();
    await _persistToken(normalized.token);
    await _writeServer(
      prefs,
      deviceId: normalized.deviceId,
      instanceId: normalized.instanceId,
      fingerprint: normalized.fingerprint,
      tokenExpiresAt: normalized.tokenExpiresAt,
    );
    await _writeEndpoint(prefs, normalized.baseUrl, normalized.deviceName);
    await prefs.remove(_legacyConfigKey);
    await prefs.remove(_legacyDeviceIdKey);
    notifyListeners();
  }

  /// 只换令牌，不改绑定关系。
  ///
  /// 刻意不通知监听者：这条路径经常在某个请求收到 401 之后的中途触发，
  /// 而配对状态并没有变化 —— 通知会让根组件整棵重建，把进行中的请求与导航状态抖一遍。
  Future<void> updateToken(String token, DateTime expiresAt) async {
    final current = _config;
    if (current == null) return;
    final updated = current.withToken(token, expiresAt);
    _config = updated;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await _persistToken(token);
    await _writeServer(
      prefs,
      deviceId: updated.deviceId,
      instanceId: updated.instanceId,
      fingerprint: updated.fingerprint,
      tokenExpiresAt: expiresAt,
    );
  }

  Future<void> _persistToken(String token) async {
    _secure ??= const FlutterSecureStorage();
    if (token.isEmpty) {
      await _secure!.delete(key: _secureTokenKey);
    } else {
      await _secure!.write(key: _secureTokenKey, value: token);
    }
  }

  Future<void> _writeServer(
    SharedPreferences prefs, {
    required String deviceId,
    String instanceId = '',
    String fingerprint = '',
    DateTime? tokenExpiresAt,
  }) async {
    await prefs.setString(
      _serverKey,
      jsonEncode({
        'deviceId': deviceId,
        'instanceId': instanceId,
        'fingerprint': fingerprint,
        'tokenExpiresAt': tokenExpiresAt?.toIso8601String(),
      }),
    );
  }

  _ServerBinding? _readServer(SharedPreferences prefs) {
    final raw = prefs.getString(_serverKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final deviceId = decoded['deviceId']?.toString() ?? '';
      if (deviceId.isEmpty) return null;
      return _ServerBinding(
        deviceId: deviceId,
        instanceId: decoded['instanceId']?.toString() ?? '',
        fingerprint: decoded['fingerprint']?.toString() ?? '',
        tokenExpiresAt: DateTime.tryParse(decoded['tokenExpiresAt']?.toString() ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeEndpoint(SharedPreferences prefs, String baseUrl, String deviceName) async {
    await prefs.setString(
      _endpointKey,
      jsonEncode({'baseUrl': baseUrl, 'deviceName': deviceName}),
    );
  }

  /// 清除绑定关系与令牌，保留已记忆的后端地址和设备名。
  ///
  /// 设备密钥不动：它是这台手机的身份，跨后端复用；重新接入时同一把公钥会登记成新的一行台账。
  Future<void> clearConfig() async {
    _config = null;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _secure ??= const FlutterSecureStorage();
    await _secure!.delete(key: _secureTokenKey);
    await prefs.remove(_serverKey);
    await prefs.remove(_legacyDeviceIdKey);
    await prefs.remove(_legacyConfigKey);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final value = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
    await prefs.setString(_themeModeKey, value);
  }
}

/// 偏好文件里的后端绑定。
class _ServerBinding {
  const _ServerBinding({
    required this.deviceId,
    this.instanceId = '',
    this.fingerprint = '',
    this.tokenExpiresAt,
  });

  final String deviceId;
  final String instanceId;
  final String fingerprint;
  final DateTime? tokenExpiresAt;
}
