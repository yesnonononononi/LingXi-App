import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/config/app_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 配置存储的凭证安全契约。
///
/// 这里守的是「token 到底写到了哪里」——不是 UI 行为，而是可被静态检查发现不了的
/// 持久化位置错误：一旦有人图省事把 token 塞回 SharedPreferences，
/// 设备开云备份或被 root 之后凭证就是明文抄走。
void main() {
  late _FakeSecureStorage secure;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    secure = _FakeSecureStorage();
  });

  AppConfigStore store() => AppConfigStore()..secureStorageForTesting = secure;

  test('AC-1 保存凭证时 token 只进密钥库，偏好文件里不得出现 token 明文', () async {
    final subject = store();
    await subject.init();
    await subject.saveConfig(const PairConfig(
      baseUrl: 'http://192.168.1.10:8080',
      token: 'tok-secret-value',
      deviceId: 'mobile-abc',
      deviceName: '我的手机',
    ));

    expect(secure.values['lingxi.remote.token.v1'], 'tok-secret-value',
        reason: 'token 必须落在平台密钥库');

    final plain = prefs.getString('lingxi.remote.config.v1') ?? '';
    expect(plain.contains('tok-secret-value'), isFalse,
        reason: '旧键不得再写入 token 明文');
    for (final entry in prefs.getKeys()) {
      final value = prefs.get(entry);
      if (value is String) {
        expect(value.contains('tok-secret-value'), isFalse,
            reason: '偏好文件键 $entry 里出现了 token 明文');
      }
    }
  });

  test('AC-2 重启后能从密钥库读回凭证，地址与设备名来自偏好文件', () async {
    final first = store();
    await first.init();
    await first.saveConfig(const PairConfig(
      baseUrl: 'http://192.168.1.10:8080/',
      token: 'tok-round-trip',
      deviceId: 'mobile-abc',
      deviceName: '我的手机',
    ));

    // 模拟重启：新的 store 实例，密钥库与偏好文件仍是同一份。
    final second = store();
    await second.init();

    expect(second.config, isNotNull);
    expect(second.config!.baseUrl, 'http://192.168.1.10:8080',
        reason: '尾斜杠应归一');
    expect(second.config!.token, 'tok-round-trip');
    expect(second.config!.deviceId, 'mobile-abc');
    expect(second.config!.deviceName, '我的手机');
  });

  test('AC-3 旧版本明文凭证会被搬进密钥库并删除旧记录', () async {
    SharedPreferences.setMockInitialValues({
      'lingxi.remote.config.v1':
          '{"baseUrl":"http://10.0.0.5:8080","token":"legacy-token","deviceId":"mobile-old","deviceName":"旧手机"}',
    });
    prefs = await SharedPreferences.getInstance();

    final subject = store();
    await subject.init();

    expect(subject.config?.token, 'legacy-token', reason: '迁移后应立即可用');
    expect(secure.values['lingxi.remote.token.v1'], 'legacy-token');
    expect(prefs.getString('lingxi.remote.config.v1'), isNull,
        reason: '旧明文记录必须删除，不能留在原地');
  });

  test('AC-4 401 清除凭证时密钥库里的 token 被删除，但仍记得地址方便重连', () async {
    final subject = store();
    await subject.init();
    await subject.saveConfig(const PairConfig(
      baseUrl: 'http://192.168.1.10:8080',
      token: 'tok-to-clear',
      deviceId: 'mobile-abc',
      deviceName: '我的手机',
    ));

    await subject.clearConfig();

    expect(subject.config, isNull);
    expect(secure.values.containsKey('lingxi.remote.token.v1'), isFalse,
        reason: '清除凭证必须删掉密钥库里的 token');
    expect(subject.endpoint?.baseUrl, 'http://192.168.1.10:8080',
        reason: '地址要留着，否则用户得重新手输 IP');
  });
}

/// 内存版密钥库：只实现被测代码用到的读写删。
class _FakeSecureStorage implements FlutterSecureStorage {
  final Map<String, String> values = {};

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      values[key];

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
