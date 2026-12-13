import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lingxi_app/api/sse_client.dart';
import 'package:lingxi_app/config/app_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_secure_storage.dart';

/// 长连接的凭证失效处理。
///
/// 长连接是第一个撞上令牌到期的地方。这里守的是**不要把可续期当成被踢下线**：
/// 令牌按天过期，若 401 直接回接入页，用户每天都会被莫名其妙赶出去重新输接入码。
void main() {
  late FakeSecureStorage secure;
  late AppConfigStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    secure = FakeSecureStorage();
    store = AppConfigStore()..secureStorageForTesting = secure;
    await store.init();
    await store.saveConfig(PairConfig(
      baseUrl: 'http://pc.local:8088',
      token: 'tok-old',
      deviceId: 'mobile-1',
      deviceName: '我的手机',
      instanceId: 'inst-a',
      fingerprint: 'SHA256:server-a',
      tokenExpiresAt: DateTime.now().add(const Duration(hours: 1)),
    ));
  });

  test('SSE-1 401 后用私钥换新令牌并重连，不得清掉绑定', () async {
    var renewCount = 0;
    var unauthorizedCount = 0;
    final healthHistory = <StreamHealthState>[];

    final client = SessionSseClient(
      configStore: store,
      sessionId: 'session-1',
      onHealthChange: healthHistory.add,
      tokenRenewer: () async {
        renewCount++;
        await store.updateToken('tok-new', DateTime.now().add(const Duration(hours: 1)));
        return 'tok-new';
      },
      onUnauthorized: () async => unauthorizedCount++,
      clientFactory: () => MockClient((request) async {
        if (request.headers['Authorization'] != 'Bearer tok-new') {
          return http.Response('', 401);
        }
        return http.Response(
          'event: READY\ndata: {}\n\n',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      }),
      onEvent: (_) {},
    );

    client.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(renewCount, 1, reason: '401 应触发一次续期');
    expect(unauthorizedCount, 0, reason: '能续期就不该判定为被踢下线');
    expect(store.config?.token, 'tok-new', reason: '新令牌要落到配置里');
    // 模拟流在 READY 后结束，健康度会回到 reconnecting（真实服务端会一直挂着）；
    // 这里只要求它确实跑到过 ready，而不是停在 failed。
    expect(healthHistory, contains(StreamHealthState.ready), reason: '新令牌重连后应就绪');
    expect(healthHistory, isNot(contains(StreamHealthState.failed)));

    client.close();
  });

  test('SSE-2 续期也换不到令牌时才清绑定并通知回接入页', () async {
    var unauthorizedCount = 0;

    final client = SessionSseClient(
      configStore: store,
      sessionId: 'session-1',
      tokenRenewer: () async => null,
      onUnauthorized: () async => unauthorizedCount++,
      clientFactory: () => MockClient((_) async => http.Response('', 401)),
      onEvent: (_) {},
    );

    client.start();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(unauthorizedCount, 1);
    expect(store.config, isNull, reason: '真失效才清绑定');
    expect(store.endpoint?.baseUrl, 'http://pc.local:8088', reason: '地址仍留着方便重新接入');

    client.close();
  });
}
