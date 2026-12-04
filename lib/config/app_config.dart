import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 已配对的桌面端连接凭证。
class PairConfig {
  const PairConfig({
    required this.baseUrl,
    required this.token,
    required this.deviceId,
    required this.deviceName,
  });

  final String baseUrl;
  final String token;
  final String deviceId;
  final String deviceName;

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'token': token,
        'deviceId': deviceId,
        'deviceName': deviceName,
      };

  static PairConfig? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final baseUrl = json['baseUrl']?.toString().trim() ?? '';
    final token = json['token']?.toString().trim() ?? '';
    if (baseUrl.isEmpty || token.isEmpty) return null;
    return PairConfig(
      baseUrl: baseUrl,
      token: token,
      deviceId: json['deviceId']?.toString() ?? '',
      deviceName: json['deviceName']?.toString() ?? '',
    );
  }
}

/// 记忆的后端地址与设备名（401 清凭证时不丢失，方便直接输配对码重连）。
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
/// 地址与主题这类非机密项仍走 SharedPreferences。
class AppConfigStore extends ChangeNotifier {
  /// 旧版把整个 PairConfig 塞在这里，迁移时读一次并立刻删除。
  static const _legacyConfigKey = 'lingxi.remote.config.v1';
  static const _endpointKey = 'lingxi.remote.endpoint.v1';
  static const _themeModeKey = 'lingxi.theme.mode.v1';

  /// 密钥库里的 token 键名。
  static const _secureTokenKey = 'lingxi.remote.token.v1';

  /// 设备标识在偏好文件里的键名（不敏感，与 token 成对保存）。
  static const _deviceIdKey = 'lingxi.remote.deviceId.v1';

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

  /// 读凭证：token 从密钥库，地址与设备名从偏好文件。
  ///
  /// 兼容旧版本：偏好文件里若还留着明文 PairConfig，读出来、搬进密钥库并立刻删除那条记录，
  /// 之后不再回写 —— 迁移是一次性的，不能让它长期把明文留在原地。
  Future<PairConfig?> _readConfig(SharedPreferences prefs) async {
    final secure = _secure!;
    final legacy = prefs.getString(_legacyConfigKey);
    if (legacy != null && legacy.isNotEmpty) {
      final migrated = _migrateLegacy(legacy);
      if (migrated != null) {
        await secure.write(key: _secureTokenKey, value: migrated.token);
        await prefs.remove(_legacyConfigKey);
        await _writeEndpoint(prefs, migrated.baseUrl, migrated.deviceName);
        return migrated;
      }
      // 内容不合法就丢掉，避免每次启动都重试迁移。
      await prefs.remove(_legacyConfigKey);
    }

    final endpoint = _endpoint;
    if (endpoint == null) return null;
    final token = await secure.read(key: _secureTokenKey);
    if (token == null || token.trim().isEmpty) return null;
    final deviceId = prefs.getString(_deviceIdKey) ?? '';
    return PairConfig(
      baseUrl: endpoint.baseUrl,
      token: token,
      deviceId: deviceId,
      deviceName: endpoint.deviceName,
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
    );
    _config = normalized;
    _endpoint = RememberedEndpoint(
      baseUrl: normalized.baseUrl,
      deviceName: normalized.deviceName,
    );

    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _secure ??= const FlutterSecureStorage();
    await _secure!.write(key: _secureTokenKey, value: normalized.token);
    // 设备标识不敏感，但和 token 成对；放偏好文件里以便未解锁密钥库时也能展示设备名。
    await prefs.setString(_deviceIdKey, normalized.deviceId);
    await _writeEndpoint(prefs, normalized.baseUrl, normalized.deviceName);
    await prefs.remove(_legacyConfigKey);
    notifyListeners();
  }

  Future<void> _writeEndpoint(SharedPreferences prefs, String baseUrl, String deviceName) async {
    await prefs.setString(
      _endpointKey,
      jsonEncode({'baseUrl': baseUrl, 'deviceName': deviceName}),
    );
  }

  /// 仅清除活跃凭证（token），保留已记忆的后端地址和设备名。
  Future<void> clearConfig() async {
    _config = null;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    _secure ??= const FlutterSecureStorage();
    await _secure!.delete(key: _secureTokenKey);
    await prefs.remove(_deviceIdKey);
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
