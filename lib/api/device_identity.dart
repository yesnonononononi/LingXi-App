import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Ed25519 公钥的 X.509 SubjectPublicKeyInfo 前缀。
///
/// 后端用 Java 的 `KeyFactory("Ed25519") + X509EncodedKeySpec` 解析公钥，因此上报的必须是
/// DER 形态而不是裸的 32 字节。Ed25519 的 SPKI 结构固定（无参数、无填充），前缀恒为这 12 字节。
const List<int> _spkiPrefix = [
  0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00,
];

final _ed25519 = Ed25519();

String _base64UrlNoPad(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

/// 本机设备身份：一对 Ed25519 密钥（相当于 SSH 的 `~/.ssh/id_ed25519`）。
///
/// 私钥永不离开本机，也不上报后端；换令牌时用它给一次性挑战串签名。
class DeviceIdentity {
  DeviceIdentity._(this._keyPair, this._publicKeyDer, this.fingerprint);

  final SimpleKeyPair _keyPair;
  final List<int> _publicKeyDer;

  /// 公钥指纹，形如 `SHA256:...`。
  ///
  /// 口径是**对 DER 求 SHA-256**，与后端 `RemoteKeys.fingerprint` 一致；
  /// 对裸 32 字节求哈希会得出另一个值，两边永远对不上。
  final String fingerprint;

  /// 上报给后端的公钥（DER 的 Base64）。
  String get publicKeyBase64 => base64.encode(_publicKeyDer);

  /// 对挑战串的 UTF-8 字节签名，返回 Base64 的 64 字节签名。
  Future<String> sign(String challenge) async {
    final signature = await _ed25519.sign(utf8.encode(challenge), keyPair: _keyPair);
    return base64.encode(signature.bytes);
  }

  /// 由 32 字节种子恢复身份（同一种子得到同一把密钥与同一个指纹）。
  static Future<DeviceIdentity> fromSeed(List<int> seed) async {
    final keyPair = await _ed25519.newKeyPairFromSeed(seed);
    final publicKey = await keyPair.extractPublicKey();
    final der = <int>[..._spkiPrefix, ...publicKey.bytes];
    final digest = await Sha256().hash(der);
    return DeviceIdentity._(keyPair, der, 'SHA256:${_base64UrlNoPad(digest.bytes)}');
  }
}

/// 身份密钥的持久化。
///
/// 种子进平台密钥库（Android Keystore / iOS Keychain），与访问令牌同一安全域：
/// 两者泄露的后果都是「别人能冒充这台手机」。SharedPreferences 是明文，放不得。
class DeviceIdentityStore {
  DeviceIdentityStore({FlutterSecureStorage? secure})
      : _secure = secure ?? const FlutterSecureStorage();

  static const _seedKey = 'lingxi.remote.identity.v1';

  final FlutterSecureStorage _secure;
  Future<DeviceIdentity>? _cached;

  /// 读取本机身份；首次调用时生成并落盘。失败不缓存，下次重试。
  Future<DeviceIdentity> load() => _cached ??= _loadOrCreate();

  Future<DeviceIdentity> _loadOrCreate() async {
    final stored = await _secure.read(key: _seedKey);
    if (stored != null && stored.isNotEmpty) {
      final seed = _decodeSeed(stored);
      if (seed != null) {
        return DeviceIdentity.fromSeed(seed);
      }
      // 内容坏了就重新生成：新身份能让客户端重新接入，留着坏数据才是死路。
    }
    final keyPair = await _ed25519.newKeyPair();
    final seed = await keyPair.extractPrivateKeyBytes();
    await _secure.write(key: _seedKey, value: base64.encode(seed));
    return DeviceIdentity.fromSeed(seed);
  }

  List<int>? _decodeSeed(String raw) {
    try {
      final seed = base64.decode(raw);
      return seed.length == 32 ? seed : null;
    } catch (_) {
      return null;
    }
  }
}
