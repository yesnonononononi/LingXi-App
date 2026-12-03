import 'dart:convert';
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
class AppConfigStore extends ChangeNotifier {
  static const _configKey = 'lingxi.remote.config.v1';
  static const _endpointKey = 'lingxi.remote.endpoint.v1';
  static const _themeModeKey = 'lingxi.theme.mode.v1';

  SharedPreferences? _prefs;
  PairConfig? _config;
  RememberedEndpoint? _endpoint;
  ThemeMode _themeMode = ThemeMode.system;

  PairConfig? get config => _config;
  RememberedEndpoint? get endpoint => _endpoint;
  ThemeMode get themeMode => _themeMode;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;

    final rawConfig = prefs.getString(_configKey);
    if (rawConfig != null && rawConfig.isNotEmpty) {
      try {
        _config = PairConfig.fromJson(jsonDecode(rawConfig) as Map<String, dynamic>?);
      } catch (_) {
        _config = null;
      }
    }

    final rawEndpoint = prefs.getString(_endpointKey);
    if (rawEndpoint != null && rawEndpoint.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawEndpoint) as Map<String, dynamic>;
        final url = decoded['baseUrl']?.toString().trim() ?? '';
        if (url.isNotEmpty) {
          _endpoint = RememberedEndpoint(
            baseUrl: url,
            deviceName: decoded['deviceName']?.toString() ?? '',
          );
        }
      } catch (_) {
        _endpoint = null;
      }
    }

    switch (prefs.getString(_themeModeKey)) {
      case 'dark':
        _themeMode = ThemeMode.dark;
      case 'light':
        _themeMode = ThemeMode.light;
      default:
        _themeMode = ThemeMode.system;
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
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setString(_configKey, jsonEncode(normalized.toJson()));
    await prefs.setString(
      _endpointKey,
      jsonEncode({
        'baseUrl': normalized.baseUrl,
        'deviceName': normalized.deviceName,
      }),
    );
    notifyListeners();
  }

  /// 仅清除活跃凭证（token），保留已记忆的后端地址和设备名。
  Future<void> clearConfig() async {
    _config = null;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.remove(_configKey);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    final value = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
    await prefs.setString(_themeModeKey, value);
  }
}
