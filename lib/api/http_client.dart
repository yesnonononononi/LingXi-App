import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import '../config/app_config.dart';

/// 后端统一响应信封的成功业务码。
const int lxSuccessCode = 1;

enum ApiErrorKind {
  unauthorized,
  forbidden,
  notFound,
  server,
  business,
  network,
  unknown,
}

class ApiError implements Exception {
  ApiError(
    this.kind,
    this.message, {
    this.status,
    this.rawMessage,
  });

  final ApiErrorKind kind;
  final String message;
  final int? status;
  final String? rawMessage;

  @override
  String toString() => 'ApiError($kind, status=$status, message=$message)';
}

/// 面向用户的错误文案（不直接暴露内部堆栈）。
String describeError(Object error) {
  if (error is! ApiError) return '操作失败，请重试';
  switch (error.kind) {
    case ApiErrorKind.unauthorized:
      return '设备未接入或凭证已失效，请重新接入';
    case ApiErrorKind.forbidden:
      return '没有权限执行该操作';
    case ApiErrorKind.notFound:
      return '接口不存在，请确认后端版本';
    case ApiErrorKind.server:
      return '电脑端服务异常';
    case ApiErrorKind.business:
      final raw = error.rawMessage?.trim() ?? '';
      return raw.isNotEmpty ? raw : '操作失败';
    case ApiErrorKind.network:
      return '连不上电脑，请确认地址、端口与网络';
    case ApiErrorKind.unknown:
      return '操作失败，请重试';
  }
}

ApiErrorKind _classifyStatus(int status) {
  if (status == 401) return ApiErrorKind.unauthorized;
  if (status == 403) return ApiErrorKind.forbidden;
  if (status == 404) return ApiErrorKind.notFound;
  if (status >= 500) return ApiErrorKind.server;
  return ApiErrorKind.unknown;
}

/// 表单字段项：允许同名重复字段（如 `draftImageIds`），与后端 `List<String>` 绑定一致。
class FormFieldEntry {
  const FormFieldEntry(this.name, this.value);

  final String name;
  final String value;
}

/// 统一 HTTP 客户端封装：自动附带 Bearer 凭证、解包 `Result.data`、401 自动换令牌并重试。
///
/// 令牌是短期凭证，过期与后端撤销都会表现为 401。两者的区别靠续期结果判定：
/// 能用本机私钥换到新令牌就是前者（重试即可），换不到才是后者（清掉绑定回去重新接入）。
class LxHttpClient {
  LxHttpClient({
    required this.configStore,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final AppConfigStore configStore;
  final http.Client _client;

  /// 换令牌回调，装配期由服务容器注入（它需要本机私钥，而本类只管发请求）。
  Future<String?> Function()? tokenRenewer;

  /// 发请求并在 401 时尝试续期重放一次。
  ///
  /// 重放只做一次：换到新令牌后仍是 401，说明这台设备在后端真的没有资格了。
  Future<http.Response> _send(
    Future<http.BaseRequest> Function(String token) build, {
    required bool auth,
    required Duration timeout,
  }) async {
    var token = auth ? (configStore.config?.token ?? '') : '';
    var response = await _dispatch(build, token, timeout);
    if (auth && response.statusCode == 401) {
      final renewed = await _renew();
      if (renewed != null && renewed.isNotEmpty) {
        token = renewed;
        response = await _dispatch(build, token, timeout);
      }
    }
    if (auth && response.statusCode == 401) {
      await configStore.clearConfig();
    }
    return response;
  }

  /// 续期失败返回 null；**网络故障直接抛出**。
  ///
  /// 连不上不代表凭证失效，把绑定关系清掉会把「暂时离线」误判成「被踢下线」，
  /// 用户被迫重新接入 —— 这是两种完全不同的失败，不能共用一个出口。
  Future<String?> _renew() async {
    final renew = tokenRenewer;
    if (renew == null) return null;
    try {
      return await renew();
    } on ApiError catch (e) {
      if (e.kind == ApiErrorKind.network) rethrow;
      return null;
    }
  }

  Future<http.Response> _dispatch(
    Future<http.BaseRequest> Function(String token) build,
    String token,
    Duration timeout,
  ) async {
    try {
      final streamed = await _client.send(await build(token)).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw ApiError(ApiErrorKind.network, '请求超时');
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError(ApiErrorKind.network, '网络不可达');
    }
  }

  Future<T> request<T>(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? data,
    List<FormFieldEntry>? formFields,
    bool auth = true,
    String? baseUrl,
    Duration timeout = const Duration(seconds: 20),
    T Function(dynamic rawData)? decoder,
  }) async {
    final config = configStore.config;
    if (auth && config == null) {
      throw ApiError(ApiErrorKind.unauthorized, '尚未接入', status: 401);
    }

    final resolvedBase = normalizeBaseUrl(baseUrl ?? config?.baseUrl ?? '');
    final uri = Uri.parse('$resolvedBase$path');
    final headers = <String, String>{'Accept': 'application/json'};

    List<int>? bodyBytes;
    if (formFields != null) {
      final boundary =
          '----LingXiForm${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      final buffer = StringBuffer();
      for (final entry in formFields) {
        final safe = entry.value.replaceAll(RegExp(r'\r?\n'), '\r\n');
        buffer
          ..write('--$boundary\r\n')
          ..write('Content-Disposition: form-data; name="${entry.name}"\r\n\r\n')
          ..write('$safe\r\n');
      }
      buffer.write('--$boundary--\r\n');
      headers['Content-Type'] = 'multipart/form-data; boundary=$boundary';
      bodyBytes = utf8.encode(buffer.toString());
    } else if (data != null) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
      bodyBytes = utf8.encode(jsonEncode(data));
    }

    final response = await _send((token) async {
      final req = http.Request(method, uri);
      req.headers.addAll(headers);
      if (token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $token';
      }
      if (bodyBytes != null) {
        req.bodyBytes = bodyBytes;
      }
      return req;
    }, auth: auth, timeout: timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiError(
        _classifyStatus(response.statusCode),
        'HTTP ${response.statusCode}',
        status: response.statusCode,
      );
    }

    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw ApiError(ApiErrorKind.unknown, '响应不是合法 JSON');
    }

    if (decoded is! Map<String, dynamic> || decoded['code'] != lxSuccessCode) {
      final errMsg = decoded is Map<String, dynamic> ? decoded['errMsg']?.toString() : null;
      throw ApiError(ApiErrorKind.business, '业务失败', rawMessage: errMsg);
    }

    final payloadData = decoded['data'];
    if (decoder != null) return decoder(payloadData);
    return payloadData as T;
  }

  /// 上传本地文件（multipart/form-data），草稿图片与会话附件两个通道共用。
  ///
  /// 必须显式写 Content-Type：multipart part 默认是 `application/octet-stream`，
  /// 后端按它判图片/文档类别，缺了就会被当成不认识的类型退回。
  ///
  /// @param contentType 调用方已知的 MIME；省略时按文件名后缀推断
  /// @param fileName    展示用文件名；省略时取路径末段
  Future<T> uploadFile<T>(
    String path,
    String filePath,
    String fieldName, {
    String? fileName,
    String? contentType,
    T Function(dynamic rawData)? decoder,
  }) async {
    final config = configStore.config;
    if (config == null) {
      throw ApiError(ApiErrorKind.unauthorized, '尚未接入', status: 401);
    }

    final uri = Uri.parse('${config.baseUrl}$path');
    final response = await _send(
      (token) async {
        final req = http.MultipartRequest('POST', uri)
          ..headers['Accept'] = 'application/json';
        if (token.isNotEmpty) {
          req.headers['Authorization'] = 'Bearer $token';
        }
        final resolved = contentType ?? lookupMimeType(filePath) ?? 'application/octet-stream';
        req.files.add(await http.MultipartFile.fromPath(
          fieldName,
          filePath,
          filename: fileName,
          contentType: MediaType.parse(resolved),
        ));
        return req;
      },
      auth: true,
      timeout: const Duration(seconds: 30),
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiError(
        _classifyStatus(response.statusCode),
        'HTTP ${response.statusCode}',
        status: response.statusCode,
      );
    }

    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw ApiError(ApiErrorKind.unknown, '响应不是合法 JSON');
    }
    if (decoded is! Map<String, dynamic> || decoded['code'] != lxSuccessCode) {
      final errMsg = decoded is Map<String, dynamic> ? decoded['errMsg']?.toString() : null;
      throw ApiError(ApiErrorKind.business, '业务失败', rawMessage: errMsg);
    }

    final payloadData = decoded['data'];
    if (decoder != null) return decoder(payloadData);
    return payloadData as T;
  }

  /// 拼接完整地址（用于图片组件等无法自定义请求头的场景）。
  String absoluteUrl(String path, {bool withToken = false}) {
    final config = configStore.config;
    final base = config?.baseUrl ?? '';
    final token = config?.token ?? '';
    if (path.startsWith('http://') || path.startsWith('https://')) {
      if (!withToken || token.isEmpty || path.contains('access_token=')) {
        return path;
      }
      final sep = path.contains('?') ? '&' : '?';
      return '$path${sep}access_token=${Uri.encodeQueryComponent(token)}';
    }
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    if (!withToken || token.isEmpty) return '$base$normalizedPath';
    final sep = normalizedPath.contains('?') ? '&' : '?';
    return '$base$normalizedPath${sep}access_token=${Uri.encodeQueryComponent(token)}';
  }
}
