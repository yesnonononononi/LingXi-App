import '../api/agent_api.dart';
import '../api/attachment_api.dart';
import '../api/device_identity.dart';
import '../api/draft_api.dart';
import '../api/http_client.dart';
import '../api/options_api.dart';
import '../api/remote_api.dart';
import '../api/session_api.dart';
import '../api/tool_call_api.dart';
import '../config/app_config.dart';
import 'remote_auth.dart';

/// 应用级服务容器：统一持有配置存储、设备身份与全部后端 API 客户端。
class LingXiServices {
  LingXiServices._({
    required this.configStore,
    required this.httpClient,
    required this.identityStore,
    required this.remoteAuth,
    required this.remoteApi,
    required this.sessionApi,
    required this.agentApi,
    required this.optionsApi,
    required this.draftApi,
    required this.attachmentApi,
    required this.toolCallApi,
  });

  final AppConfigStore configStore;
  final LxHttpClient httpClient;
  final DeviceIdentityStore identityStore;
  final RemoteAuthService remoteAuth;
  final RemoteApi remoteApi;
  final SessionApi sessionApi;
  final AgentApi agentApi;
  final OptionsApi optionsApi;
  final DraftApi draftApi;
  final AttachmentApi attachmentApi;
  final ToolCallApi toolCallApi;

  static Future<LingXiServices> initialize() async {
    final configStore = AppConfigStore();
    await configStore.init();
    final httpClient = LxHttpClient(configStore: configStore);
    final identityStore = DeviceIdentityStore();
    final remoteAuth = RemoteAuthService(
      http: httpClient,
      configStore: configStore,
      identityStore: identityStore,
    );
    // 401 的续期入口只装配一次：HTTP 层不做密码学，只负责在必要时叫它并重放一次。
    httpClient.tokenRenewer = remoteAuth.renewToken;

    final services = LingXiServices._(
      configStore: configStore,
      httpClient: httpClient,
      identityStore: identityStore,
      remoteAuth: remoteAuth,
      remoteApi: RemoteApi(httpClient),
      sessionApi: SessionApi(httpClient),
      agentApi: AgentApi(httpClient),
      optionsApi: OptionsApi(httpClient),
      draftApi: DraftApi(httpClient),
      attachmentApi: AttachmentApi(httpClient),
      toolCallApi: ToolCallApi(httpClient),
    );
    await remoteAuth.ensureFreshToken();
    return services;
  }
}
