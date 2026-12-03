import '../api/agent_api.dart';
import '../api/draft_api.dart';
import '../api/http_client.dart';
import '../api/options_api.dart';
import '../api/remote_api.dart';
import '../api/session_api.dart';
import '../api/tool_call_api.dart';
import '../config/app_config.dart';

/// 应用级服务容器：统一持有配置存储与全部后端 API 客户端。
class LingXiServices {
  LingXiServices._({
    required this.configStore,
    required this.httpClient,
    required this.remoteApi,
    required this.sessionApi,
    required this.agentApi,
    required this.optionsApi,
    required this.draftApi,
    required this.toolCallApi,
  });

  final AppConfigStore configStore;
  final LxHttpClient httpClient;
  final RemoteApi remoteApi;
  final SessionApi sessionApi;
  final AgentApi agentApi;
  final OptionsApi optionsApi;
  final DraftApi draftApi;
  final ToolCallApi toolCallApi;

  static Future<LingXiServices> initialize() async {
    final configStore = AppConfigStore();
    await configStore.init();
    final httpClient = LxHttpClient(configStore: configStore);
    return LingXiServices._(
      configStore: configStore,
      httpClient: httpClient,
      remoteApi: RemoteApi(httpClient),
      sessionApi: SessionApi(httpClient),
      agentApi: AgentApi(httpClient),
      optionsApi: OptionsApi(httpClient),
      draftApi: DraftApi(httpClient),
      toolCallApi: ToolCallApi(httpClient),
    );
  }
}
