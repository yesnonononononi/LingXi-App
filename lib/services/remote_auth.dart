import '../api/device_identity.dart';
import '../api/http_client.dart';
import '../api/remote_api.dart';
import '../config/app_config.dart';

/// 建立与维护信任关系（相当于 SSH 的 `ssh-copy-id` + 每次连接的 publickey 认证）。
///
/// 两件事：**接入**与**换取令牌**。
/// 接入用一次性接入码把本机公钥登记到后端台账，之后后端只认这把钥匙；
/// 换取令牌用本机私钥对一次性挑战串签名，换回一张短期令牌供业务请求使用。
class RemoteAuthService {
  RemoteAuthService({
    required LxHttpClient http,
    required this._configStore,
    required this._identityStore,
  }) : _api = RemoteApi(http);

  final RemoteApi _api;
  final AppConfigStore _configStore;
  final DeviceIdentityStore _identityStore;

  /// 令牌缺省时的兜底有效期：只在后端没回 `expiresInSeconds` 时用到。
  static const _fallbackTokenTtl = Duration(hours: 1);

  /// 用一次性接入码登记本设备，并把第一张令牌存下来。
  ///
  /// 成功后本机记住 `instanceId` 与后端指纹 —— 从此这台电脑换了密钥就会连不上，
  /// 而不是安静地连到一台不同的机器上。
  Future<void> bootstrap({
    required String baseUrl,
    required String code,
    required String deviceName,
  }) async {
    final base = normalizeBaseUrl(baseUrl);
    final identity = await _identityStore.load();
    final result = await _api.bootstrap(
      baseUrl: base,
      code: code,
      deviceName: deviceName,
      publicKey: identity.publicKeyBase64,
    );
    if (result.deviceId.isEmpty || result.instanceId.isEmpty) {
      throw ApiError(ApiErrorKind.business, '接入响应不完整', rawMessage: '接入失败，请重试');
    }
    await _configStore.saveConfig(PairConfig(
      baseUrl: base,
      token: result.token,
      deviceId: result.deviceId,
      deviceName: result.name.isNotEmpty ? result.name : deviceName,
      instanceId: result.instanceId,
      fingerprint: result.fingerprint,
      tokenExpiresAt: DateTime.now().add(_ttl(result.expiresInSeconds)),
    ));
  }

  /// 用本机私钥换一张新令牌。
  ///
  /// @return 新令牌；无法续期（未接入、后端身份变化、设备被撤销）时为 null
  /// @throws ApiError 网络不可达时抛出 —— 连不上不代表凭证失效，不能据此清掉绑定关系
  Future<String?> renewToken() async {
    final current = _configStore.config;
    if (current == null || !current.canRenew) return null;

    try {
      // 先认后端：指纹或实例标识不符就说明这里已经不是我接入过的那台。
      final remote = await _api.identity(current.baseUrl);
      if (remote.instanceId != current.instanceId ||
          remote.fingerprint != current.fingerprint) {
        await _configStore.clearConfig();
        return null;
      }

      final identity = await _identityStore.load();
      final challenge = await _api.challenge(
        baseUrl: current.baseUrl,
        deviceId: current.deviceId,
      );
      final signature = await identity.sign(challenge.challenge);
      final issued = await _api.token(
        baseUrl: current.baseUrl,
        deviceId: current.deviceId,
        challenge: challenge.challenge,
        signature: signature,
      );
      if (issued.token.isEmpty) return null;

      await _configStore.updateToken(
        issued.token,
        DateTime.now().add(_ttl(issued.expiresInSeconds)),
      );
      return issued.token;
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.network) rethrow;
      return null;
    }
  }

  /// 启动时的主动续期：只在令牌确实要过期时才联网，正常冷启动不发多余请求。
  Future<void> ensureFreshToken() async {
    final current = _configStore.config;
    if (current == null || !current.canRenew || !current.needsRenewal()) return;
    try {
      await renewToken();
    } on ApiError {
      // 后端暂时连不上：留到首次业务请求再试，不阻塞启动。
    }
  }

  Duration _ttl(int seconds) =>
      seconds > 0 ? Duration(seconds: seconds) : _fallbackTokenTtl;
}
