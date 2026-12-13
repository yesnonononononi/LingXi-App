import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lingxi_app/api/http_client.dart';
import 'package:lingxi_app/config/app_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 上传通道的 multipart 契约。
///
/// 后端按每个 part 的 Content-Type 判图片/文档类别，而 `MultipartFile.fromPath`
/// 默认发 `application/octet-stream`——那会让手机端每张图都被退回成「只支持上传图片文件」。
void main() {
  late _CapturingClient client;
  late LxHttpClient httpClient;
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    client = _CapturingClient();
    final store = AppConfigStore()..secureStorageForTesting = _FakeSecureStorage();
    await store.init();
    await store.saveConfig(const PairConfig(
      baseUrl: 'http://192.168.1.10:8080',
      token: 'tok-upload',
      deviceId: 'mobile-abc',
      deviceName: '我的手机',
    ));
    httpClient = LxHttpClient(configStore: store, client: client);
    tempDir = await Directory.systemTemp.createTemp('lingxi-upload-test');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<String> upload(String fileName, {String? contentType}) async {
    final file = File('${tempDir.path}/$fileName');
    await file.writeAsBytes(const [1, 2, 3]);
    await httpClient.uploadFile<void>(
      '/session/1/attachments',
      file.path,
      'file',
      contentType: contentType,
      decoder: (_) {},
    );
    return client.body;
  }

  test('上传按后缀给出真实 Content-Type，图片不会被当成二进制流', () async {
    final body = await upload('photo.jpg');
    expect(body, contains('content-type: image/jpeg'));
    expect(body, isNot(contains('application/octet-stream')));
  });

  test('文档附件按后缀给出 pdf/docx 的 MIME', () async {
    expect(await upload('spec.pdf'), contains('content-type: application/pdf'));
    expect(
      await upload('report.docx'),
      contains(
        'content-type: application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      ),
    );
  });

  test('调用方显式给出的 MIME 优先于后缀推断', () async {
    final body = await upload('photo.jpg', contentType: 'image/png');
    expect(body, contains('content-type: image/png'));
  });
}

/// 只截获请求体，不真的发网络请求。
class _CapturingClient extends http.BaseClient {
  String body = '';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    body = utf8.decode(await request.finalize().toBytes(), allowMalformed: true);
    return http.StreamedResponse(
      Stream.value(utf8.encode('{"code":1,"data":{}}')),
      200,
    );
  }
}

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
