import 'http_client.dart';

/// 后端身份：实例标识与签署密钥指纹。
///
/// 客户端首次接入时记下两者，之后每次续期前都要核对 —— 不符就说明这里已经不是当初那台后端
/// （被重建，或被冒充），必须停下来让用户决断，不能把凭证交出去。
class BackendIdentity {
  const BackendIdentity({required this.instanceId, required this.fingerprint});

  final String instanceId;
  final String fingerprint;

  factory BackendIdentity.fromJson(Map<String, dynamic> json) {
    return BackendIdentity(
      instanceId: json['instanceId']?.toString() ?? '',
      fingerprint: json['fingerprint']?.toString() ?? '',
    );
  }
}

/// 接入结果：设备已在后端登记，附带第一张访问令牌。
class BootstrapResult {
  const BootstrapResult({
    required this.instanceId,
    required this.fingerprint,
    required this.deviceId,
    required this.name,
    required this.kind,
    required this.token,
    required this.expiresInSeconds,
  });

  final String instanceId;
  final String fingerprint;
  final String deviceId;
  final String name;
  final String kind;
  final String token;
  final int expiresInSeconds;

  factory BootstrapResult.fromJson(Map<String, dynamic> json) {
    return BootstrapResult(
      instanceId: json['instanceId']?.toString() ?? '',
      fingerprint: json['fingerprint']?.toString() ?? '',
      deviceId: json['deviceId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
      expiresInSeconds: _toInt(json['expiresInSeconds']),
    );
  }
}

/// 一次性挑战串：设备对它的 UTF-8 字节签名，证明自己握有私钥。
class AuthChallenge {
  const AuthChallenge({required this.challenge, required this.expiresAt});

  final String challenge;
  final String expiresAt;

  factory AuthChallenge.fromJson(Map<String, dynamic> json) {
    return AuthChallenge(
      challenge: json['challenge']?.toString() ?? '',
      expiresAt: json['expiresAt']?.toString() ?? '',
    );
  }
}

/// 新签发的访问令牌。
class AuthToken {
  const AuthToken({required this.token, required this.expiresInSeconds});

  final String token;
  final int expiresInSeconds;

  factory AuthToken.fromJson(Map<String, dynamic> json) {
    return AuthToken(
      token: json['token']?.toString() ?? '',
      expiresInSeconds: _toInt(json['expiresInSeconds']),
    );
  }
}

int _toInt(dynamic value) {
  if (value is int) return value;
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

/// 建立信任的四个匿名端点。
///
/// 顺序即协议：**认后端 → 接入 → 领挑战 → 换令牌**。它们都不带 Bearer ——
/// 还没有令牌的人才需要它们，带凭证反而会让 401 处理绕回自己。
class RemoteApi {
  RemoteApi(this._http);

  final LxHttpClient _http;

  /// 取后端身份（接入前与每次续期前核对）。
  Future<BackendIdentity> identity(String baseUrl) {
    return _http.request<BackendIdentity>(
      '/remote/identity',
      auth: false,
      baseUrl: baseUrl,
      decoder: (raw) => BackendIdentity.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  /// 用一次性接入码登记本设备，并拿到第一张令牌。
  Future<BootstrapResult> bootstrap({
    required String baseUrl,
    required String code,
    required String deviceName,
    required String publicKey,
  }) {
    return _http.request<BootstrapResult>(
      '/remote/bootstrap',
      method: 'POST',
      auth: false,
      baseUrl: baseUrl,
      data: {
        'code': code.trim(),
        'deviceName': deviceName.trim().isEmpty ? '手机' : deviceName.trim(),
        'kind': 'MOBILE',
        'publicKey': publicKey,
      },
      decoder: (raw) => BootstrapResult.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  /// 领一个一次性挑战串。
  Future<AuthChallenge> challenge({required String baseUrl, required String deviceId}) {
    return _http.request<AuthChallenge>(
      '/remote/auth/challenge',
      method: 'POST',
      auth: false,
      baseUrl: baseUrl,
      data: {'deviceId': deviceId},
      decoder: (raw) => AuthChallenge.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  /// 以签名换令牌。
  Future<AuthToken> token({
    required String baseUrl,
    required String deviceId,
    required String challenge,
    required String signature,
  }) {
    return _http.request<AuthToken>(
      '/remote/auth/token',
      method: 'POST',
      auth: false,
      baseUrl: baseUrl,
      data: {
        'deviceId': deviceId,
        'challenge': challenge,
        'signature': signature,
      },
      decoder: (raw) => AuthToken.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }
}
