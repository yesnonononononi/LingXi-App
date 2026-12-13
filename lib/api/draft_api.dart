import 'http_client.dart';

class DraftImageVO {
  const DraftImageVO({required this.id, this.name});

  final String id;
  final String? name;

  factory DraftImageVO.fromJson(Map<String, dynamic> json) {
    return DraftImageVO(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString(),
    );
  }
}

/// 草稿图片附件接口。
class DraftApi {
  DraftApi(this._http);

  final LxHttpClient _http;

  Future<DraftImageVO> uploadDraftImage(String sessionId, String filePath, {String? fileName}) {
    return _http.uploadFile<DraftImageVO>(
      '/session/${Uri.encodeComponent(sessionId)}/draft/images',
      filePath,
      'image',
      fileName: fileName,
      decoder: (raw) => DraftImageVO.fromJson(Map<String, dynamic>.from(raw as Map)),
    );
  }

  String draftImageUrl(String sessionId, String imageId) {
    return _http.absoluteUrl(
      '/session/${Uri.encodeComponent(sessionId)}/draft/images/${Uri.encodeComponent(imageId)}',
      withToken: true,
    );
  }
}
