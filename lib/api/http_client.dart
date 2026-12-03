import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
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
      return '设备未授权或凭证已失效，请重新配对';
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

/// 统一 HTTP 客户端封装：自动附带 Bearer 凭证、解包 `Result.data`、处理 401 失效。
class LxHttpClient {
  LxHttpClient({
    required this.configStore,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final AppConfigStore configStore;
  final http.Client _client;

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
      throw ApiError(ApiErrorKind.unauthorized, '尚未配对', status: 401);
    }

    final resolvedBase = normalizeBaseUrl(baseUrl ?? config?.baseUrl ?? '');
    final uri = Uri.parse('$resolvedBase$path');
    final headers = <String, String>{'Accept': 'application/json'};
    if (auth && config != null) {
      headers['Authorization'] = 'Bearer ${config.token}';
    }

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

    late final http.Response response;
    try {
      final req = http.Request(method, uri);
      req.headers.addAll(headers);
      if (bodyBytes != null) {
        req.bodyBytes = bodyBytes;
      }
      final streamed = await _client.send(req).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw ApiError(ApiErrorKind.network, '请求超时');
    } catch (_) {
      throw ApiError(ApiErrorKind.network, '网络不可达');
    }

    if (response.statusCode == 401) {
      await configStore.clearConfig();
    }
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

  /// 上传本地文件（multipart/form-data），与后端草稿图片接口一致。
  Future<T> uploadFile<T>(
    String path,
    String filePath,
    String fieldName, {
    T Function(dynamic rawData)? decoder,
  }) async {
    final config = configStore.config;
    if (config == null) {
      throw ApiError(ApiErrorKind.unauthorized, '尚未配对', status: 401);
    }

    final uri = Uri.parse('${config.baseUrl}$path');
    final req = http.MultipartRequest('POST', uri)
      ..headers['Authorization'] = 'Bearer ${config.token}'
      ..headers['Accept'] = 'application/json';
    req.files.add(await http.MultipartFile.fromPath(fieldName, filePath));

    late final http.Response response;
    try {
      final streamed = await _client.send(req).timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw ApiError(ApiErrorKind.network, '上传超时');
    } catch (_) {
      throw ApiError(ApiErrorKind.network, '上传失败，请检查网络');
    }

    if (response.statusCode == 401) {
      await configStore.clearConfig();
    }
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
    if (path.startsWith('http://') || path.startsWith('https://')) {
      if (!withToken || config == null || path.contains('access_token=')) {
        return path;
      }
      final sep = path.contains('?') ? '&' : '?';
      return '$path${sep}access_token=${Uri.encodeQueryComponent(config.token)}';
    }
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    if (!withToken || config == null) return '$base$normalizedPath';
    final sep = normalizedPath.contains('?') ? '&' : '?';
    return '$base$normalizedPath${sep}access_token=${Uri.encodeQueryComponent(config.token)}';
  }
}
