import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/api/device_identity.dart';

import 'support/fake_secure_storage.dart';

/// 设备身份契约。
///
/// 守两件后端会直接依赖的事：**指纹口径**与**公钥编码**。两者任一漂移，
/// 表现都只是「接入时签名校验失败」这一句无信息量的错误，排查成本极高。
void main() {
  test('DI-1 同一份种子得到同一把密钥与同一个指纹，且种子只进密钥库', () async {
    final secure = FakeSecureStorage();
    final first = await DeviceIdentityStore(secure: secure).load();

    final stored = secure.values['lingxi.remote.identity.v1'];
    expect(stored, isNotNull, reason: '种子必须落进平台密钥库');
    expect(base64.decode(stored!).length, 32, reason: 'Ed25519 种子固定 32 字节');

    // 模拟重启：新的 store 实例，密钥库仍是同一份。
    final second = await DeviceIdentityStore(secure: secure).load();
    expect(second.fingerprint, first.fingerprint, reason: '重启不得换身份，否则后端台账里全是孤儿行');
    expect(second.publicKeyBase64, first.publicKeyBase64);
  });

  test('DI-2 公钥是 44 字节的 X.509 DER，指纹对 DER 求哈希，签名为 64 字节且可验', () async {
    final identity = await DeviceIdentityStore(secure: FakeSecureStorage()).load();
    final der = base64.decode(identity.publicKeyBase64);

    expect(der.length, 44, reason: 'Java 的 X509EncodedKeySpec 只认 DER，裸 32 字节会被拒');
    expect(der.sublist(0, 12),
        [0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00],
        reason: 'Ed25519 SubjectPublicKeyInfo 前缀是固定的');

    final digest = await Sha256().hash(der);
    final expected = 'SHA256:${base64Url.encode(digest.bytes).replaceAll('=', '')}';
    expect(identity.fingerprint, expected, reason: '指纹必须对 DER 求哈希，与后端口径一致');

    const challenge = 'one-time-challenge-value';
    final signature = await identity.sign(challenge);
    expect(base64.decode(signature).length, 64, reason: 'Ed25519 签名固定 64 字节');

    final publicKey = SimplePublicKey(der.sublist(12), type: KeyPairType.ed25519);
    final verified = await Ed25519().verify(
      utf8.encode(challenge),
      signature: Signature(base64.decode(signature), publicKey: publicKey),
    );
    expect(verified, isTrue, reason: '后端用同一段挑战串验签，必须通过');
  });
}
