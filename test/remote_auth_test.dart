import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lingxi_app/api/device_identity.dart';
import 'package:lingxi_app/api/http_client.dart';
import 'package:lingxi_app/config/app_config.dart';
import 'package:lingxi_app/services/remote_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_secure_storage.dart';

/// 接入与续期的契约。
///
/// 守三条最容易在重构里被悄悄破坏、且一破就等于鉴权语义走样的行为：
/// ① 令牌过期后能自动换新并重放一次；② 后端身份变化时拒绝续期并清掉绑定；
/// ③ 网络故障不得被当成凭证失效（否则手机一断网就被迫重新接入）。
void main() {
  test('RI-1 令牌过期时自动用私钥换新，并把原请求重放一次', () async {
    final h = _Harness();
    await h.store.init();
    await h.auth.bootstrap(baseUrl: 'http://pc.local:8088', code: '123456', deviceName: '我的手机');

    expect(h.store.config?.token, 'tok-1', reason: '接入响应里就带第一张令牌');
    expect(h.store.config?.instanceId, 'inst-a', reason: '接入时记录后端身份');
    expect(h.store.config?.canRenew, isTrue);

    // `/ping` 只认续期后的令牌：第一次 401，客户端应换新并重放。
    final payload = await h.client.request<Map<String, dynamic>>(
      '/ping',
      decoder: (raw) => Map<String, dynamic>.from(raw as Map),
    );

    expect(payload['ok'], isTrue);
    expect(h.store.config?.token, 'tok-2', reason: '新令牌必须落到配置里');
    expect(h.secure.values['lingxi.remote.token.v1'], 'tok-2', reason: '令牌仍旧只进密钥库');
    expect(h.renewCount, 1, reason: '只重放一次，不做无限重试');
  });

  test('RI-2 后端身份变化时拒绝续期，并清掉本地绑定', () async {
    final h = _Harness();
    await h.store.init();
    await h.auth.bootstrap(baseUrl: 'http://pc.local:8088', code: '123456', deviceName: '我的手机');

    // 同一地址换了一把签署密钥：可能是后端被重建，也可能有人在冒充。
    h.serverFingerprint = 'SHA256:server-b';

    final renewed = await h.auth.renewToken();

    expect(renewed, isNull, reason: '身份不符时不得换出令牌');
    expect(h.store.config, isNull, reason: '绑定关系必须清掉，交给用户重新接入');
    expect(h.store.endpoint?.baseUrl, 'http://pc.local:8088',
        reason: '地址要留着，否则用户得重新手输');
  });

  test('RI-3 续期时网络故障不等于凭证失效，绑定关系必须保留', () async {
    final h = _Harness();
    await h.store.init();
    await h.auth.bootstrap(baseUrl: 'http://pc.local:8088', code: '123456', deviceName: '我的手机');

    h.offline = true;

    await expectLater(
      h.auth.renewToken(),
      throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.network)),
      reason: '连不上是可恢复失败，不能伪装成 HTTP 401',
    );
    expect(h.store.config, isNotNull, reason: '断网不该把用户踢回接入页');
    expect(h.store.config?.deviceId, 'mobile-1');
  });
}

/// 一套装配好的客户端：MockClient 按路径回放后端行为，状态在内存里。
class _Harness {
  _Harness() {
    SharedPreferences.setMockInitialValues({});
    secure = FakeSecureStorage();
    store = AppConfigStore()..secureStorageForTesting = secure;
    client = LxHttpClient(configStore: store, client: MockClient(_handle));
    auth = RemoteAuthService(
      http: client,
      configStore: store,
      identityStore: DeviceIdentityStore(secure: secure),
    );
    client.tokenRenewer = auth.renewToken;
  }

  late final FakeSecureStorage secure;
  late final AppConfigStore store;
  late final LxHttpClient client;
  late final RemoteAuthService auth;

  String serverFingerprint = 'SHA256:server-a';
  bool offline = false;
  int renewCount = 0;

  Future<http.Response> _handle(http.Request request) async {
    if (offline) {
      throw Exception('offline');
    }
    switch (request.url.path) {
      case '/remote/identity':
        return _ok({'instanceId': 'inst-a', 'fingerprint': serverFingerprint});
      case '/remote/bootstrap':
        return _ok({
          'instanceId': 'inst-a',
          'fingerprint': 'SHA256:server-a',
          'deviceId': 'mobile-1',
          'name': '我的手机',
          'kind': 'MOBILE',
          'deviceFingerprint': 'SHA256:device',
          'token': 'tok-1',
          'expiresInSeconds': 3600,
        });
      case '/remote/auth/challenge':
        renewCount++;
        return _ok({'challenge': 'challenge-1', 'expiresAt': '2099-01-01T00:00:00Z'});
      case '/remote/auth/token':
        return _ok({'token': 'tok-2', 'expiresInSeconds': 3600});
      case '/ping':
        final authorized = request.headers['Authorization'] == 'Bearer tok-2';
        return authorized ? _ok({'ok': true}) : http.Response('', 401);
      default:
        return http.Response('', 404);
    }
  }

  static http.Response _ok(Object data) {
    return http.Response(
      jsonEncode({'code': 1, 'errMsg': null, 'data': data}),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}
