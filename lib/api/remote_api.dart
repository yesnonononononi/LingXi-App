import 'http_client.dart';

/// 配对兑换结果（对应后端 `RemoteDeviceService.PairResult`）。
class PairResult {
  const PairResult({
    required this.deviceId,
    required this.name,
    required this.kind,
    required this.token,
  });

  final String deviceId;
  final String name;
  final String kind;
  final String token;

  factory PairResult.fromJson(Map<String, dynamic> json) {
    return PairResult(
      deviceId: json['deviceId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      kind: json['kind']?.toString() ?? '',
      token: json['token']?.toString() ?? '',
    );
  }
}

/// 远程设备配对接口（全链路唯一匿名接口）。
class RemoteApi {
  RemoteApi(this._http);

  final LxHttpClient _http;

  Future<PairResult> exchange({
    required String baseUrl,
    required String code,
    required String deviceName,
  }) {
    return _http.request<PairResult>(
      '/remote/pairing/exchange',
      method: 'POST',
      auth: false,
      baseUrl: baseUrl,
      data: {
        'code': code.trim(),
        'deviceName': deviceName.trim().isEmpty ? '手机' : deviceName.trim(),
      },
      decoder: (raw) => PairResult.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }
}
