import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import 'http_client.dart';

/// 传输层信号事件名（不进业务消息状态机）。
const String sseSignalReady = 'READY';
const String sseSignalHeartbeat = 'HEARTBEAT';

/// SSE 连接健康状态，用于顶栏/提示条展示与重连入口。
enum StreamHealthState {
  idle,
  connecting,
  ready,
  reconnecting,
  failed,
}

/// 单条解析后的原始 SSE 事件。
class RawSseEvent {
  const RawSseEvent({
    required this.event,
    required this.data,
    required this.raw,
  });

  final String event;
  final Map<String, dynamic>? data;
  final String raw;
}

/// 解析单个 SSE 事件块（兼容 `\r\n` 与 `\n`）。
///
/// - `:` 开头的注释行忽略；
/// - `event:` 指定事件名，默认 `message`；
/// - 多行 `data:` 以 `\n` 拼接后再做 JSON 解析；
/// - 无 `data:` 行返回 `null`。
RawSseEvent? parseSseBlock(String block) {
  var eventName = 'message';
  final dataLines = <String>[];

  for (final rawLine in block.split('\n')) {
    final line = rawLine.endsWith('\r') ? rawLine.substring(0, rawLine.length - 1) : rawLine;
    if (line.isEmpty || line.startsWith(':')) continue;

    final colonIdx = line.indexOf(':');
    if (colonIdx == -1) continue;

    final field = line.substring(0, colonIdx);
    var value = line.substring(colonIdx + 1);
    if (value.startsWith(' ')) value = value.substring(1);

    if (field == 'event') {
      eventName = value;
    } else if (field == 'data') {
      dataLines.add(value);
    }
  }

  if (dataLines.isEmpty) return null;

  final raw = dataLines.join('\n');
  Map<String, dynamic>? parsedMap;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      parsedMap = decoded;
    } else if (decoded is Map) {
      parsedMap = Map<String, dynamic>.from(decoded);
    }
  } catch (_) {
    parsedMap = null;
  }
  return RawSseEvent(event: eventName, data: parsedMap, raw: raw);
}

/// 从字节流增量解析 SSE 事件（支持 UTF-8 多字节字符跨 chunk 拆分）。
Future<void> readSseByteStream(
  Stream<List<int>> byteStream, {
  required void Function(RawSseEvent event) onEvent,
  bool Function()? isCancelled,
}) async {
  var buffer = '';
  final blockSeparator = RegExp(r'\r?\n\r?\n');

  await for (final chunk in utf8.decoder.bind(byteStream)) {
    if (isCancelled?.call() == true) return;
    buffer += chunk;

    var searchFrom = 0;
    while (true) {
      final match = blockSeparator.firstMatch(buffer.substring(searchFrom));
      if (match == null) break;
      final splitEnd = searchFrom + match.start;
      final block = buffer.substring(0, splitEnd);
      buffer = buffer.substring(searchFrom + match.end);
      searchFrom = 0;

      final parsed = parseSseBlock(block);
      if (parsed != null) onEvent(parsed);
    }
  }

  if (isCancelled?.call() == true) return;
  final tail = buffer.trim();
  if (tail.isNotEmpty) {
    final parsed = parseSseBlock(tail);
    if (parsed != null) onEvent(parsed);
  }
}

/// 会话级实时事件流客户端（连接 `GET /a/completion/{sessionId}/events`）。
///
/// 负责：
/// - 单一连接；401 先试续期，凭证确实失效才清绑定停重试；
/// - 消费 `READY`（区分首次就绪与断线重连）与 `HEARTBEAT`；
/// - 60 秒无任何帧心跳看门狗主动重连；
/// - 有界退避重试（最多 5 次）与生命周期安全释放。
class SessionSseClient {
  SessionSseClient({
    required this.configStore,
    required this.sessionId,
    required this.onEvent,
    this.onResubscribed,
    this.onHealthChange,
    this.onUnauthorized,
    this.onConnectionClosed,
    this.tokenRenewer,
    http.Client Function()? clientFactory,
  }) : createClient = clientFactory ?? http.Client.new;

  static const int maxReconnectAttempts = 5;
  static const Duration heartbeatTimeout = Duration(seconds: 60);

  final AppConfigStore configStore;
  final String sessionId;
  final void Function(RawSseEvent event) onEvent;
  final void Function()? onResubscribed;
  final void Function(StreamHealthState state)? onHealthChange;
  final Future<void> Function()? onUnauthorized;
  final void Function()? onConnectionClosed;

  /// 换令牌回调，与 [LxHttpClient] 同一个（它需要本机私钥，本类不持有密码学）。
  final Future<String?> Function()? tokenRenewer;

  /// 创建底层连接；测试注入内存实现，生产用平台默认。
  final http.Client Function() createClient;

  http.Client? _activeClient;
  Timer? _retryTimer;
  Timer? _watchdogTimer;
  bool _disposed = false;
  bool _ready = false;
  bool _everReady = false;
  int _attempts = 0;
  int _generation = 0;

  /// 本轮重连周期内是否已经试过续期，避免「续期成功但令牌仍无效」时无限重连。
  bool _renewAttempted = false;
  DateTime _lastFrameAt = DateTime.now();
  StreamHealthState _health = StreamHealthState.idle;
  final List<Completer<bool>> _readyWaiters = [];

  StreamHealthState get health => _health;
  bool get isReady => _ready;

  /// 等待本次连接收到 `READY` 就绪握手；超时、断线或失败返回 `false`。
  Future<bool> waitUntilReady(Duration timeout) {
    if (_disposed || _health == StreamHealthState.failed) {
      return Future.value(false);
    }
    if (_ready) return Future.value(true);

    final completer = Completer<bool>();
    _readyWaiters.add(completer);
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        _readyWaiters.remove(completer);
        completer.complete(false);
      }
    });
    return completer.future.whenComplete(timer.cancel);
  }

  void _flushWaiters(bool ready) {
    if (_readyWaiters.isEmpty) return;
    final snapshot = List<Completer<bool>>.of(_readyWaiters);
    _readyWaiters.clear();
    for (final c in snapshot) {
      if (!c.isCompleted) c.complete(ready);
    }
  }

  void start() {
    if (_disposed) return;
    _attempts = 0;
    _renewAttempted = false;
    _connect();
  }

  void reconnect() {
    if (_disposed) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _attempts = 0;
    _renewAttempted = false;
    _ready = false;
    _flushWaiters(false);
    _closeActiveClient();
    _connect();
  }

  void close() {
    _disposed = true;
    _generation += 1;
    _ready = false;
    _flushWaiters(false);
    _retryTimer?.cancel();
    _retryTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _closeActiveClient();
  }

  void _setHealth(StreamHealthState next) {
    if (_health == next) return;
    _health = next;
    onHealthChange?.call(next);
  }

  void _closeActiveClient() {
    final client = _activeClient;
    _activeClient = null;
    client?.close();
  }

  /// 401 自愈：令牌过期可以用私钥换新，凭证真失效才清绑定。
  ///
  /// 长连接是第一个撞上令牌到期的请求：若这里直接清绑定，用户会莫名其妙被赶回接入页，
  /// 而后端台账里这台设备其实还是合法的。
  Future<void> _handleUnauthorized(int generation) async {
    final renew = tokenRenewer;
    if (renew != null && !_renewAttempted) {
      _renewAttempted = true;
      try {
        final token = await renew();
        if (_disposed || generation != _generation) return;
        if (token != null && token.isNotEmpty) {
          _attempts = 0;
          _connect();
          return;
        }
      } on ApiError catch (e) {
        if (e.kind == ApiErrorKind.network) {
          // 断网不是凭证失效：保留绑定，走常规退避重连。
          _scheduleRetry(generation);
          return;
        }
      }
      if (_disposed || generation != _generation) return;
    }

    await configStore.clearConfig();
    if (_disposed) return;
    _ready = false;
    _flushWaiters(false);
    _setHealth(StreamHealthState.failed);
    await onUnauthorized?.call();
  }

  void _armWatchdog(int generation) {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_disposed || generation != _generation) return;
      if (DateTime.now().difference(_lastFrameAt) > heartbeatTimeout) {
        _closeActiveClient();
      }
    });
  }

  Future<void> _connect() async {
    if (_disposed) return;
    final config = configStore.config;
    if (config == null || sessionId.isEmpty) {
      _ready = false;
      _flushWaiters(false);
      _setHealth(StreamHealthState.failed);
      return;
    }

    final generation = ++_generation;
    _ready = false;
    _setHealth(_attempts == 0 ? StreamHealthState.connecting : StreamHealthState.reconnecting);

    final client = createClient();
    _activeClient = client;
    _lastFrameAt = DateTime.now();
    _armWatchdog(generation);

    try {
      final uri = Uri.parse(
        '${config.baseUrl}/a/completion/${Uri.encodeComponent(sessionId)}/events',
      );
      final req = http.Request('GET', uri)
        ..headers['Accept'] = 'text/event-stream'
        ..headers['Cache-Control'] = 'no-cache';
      if (config.token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer ${config.token}';
      }

      final response = await client.send(req).timeout(const Duration(seconds: 15));
      if (_disposed || generation != _generation) return;

      if (response.statusCode == 401) {
        _closeActiveClient();
        await _handleUnauthorized(generation);
        return;
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        _scheduleRetry(generation);
        return;
      }

      await readSseByteStream(
        response.stream,
        isCancelled: () => _disposed || generation != _generation,
        onEvent: (rawEvent) {
          if (_disposed || generation != _generation) return;
          _lastFrameAt = DateTime.now();

          if (rawEvent.event == sseSignalReady) {
            final wasReadyBefore = _everReady;
            _ready = true;
            _everReady = true;
            _attempts = 0;
            _setHealth(StreamHealthState.ready);
            _flushWaiters(true);
            if (wasReadyBefore) {
              onResubscribed?.call();
            }
            return;
          }
          if (rawEvent.event == sseSignalHeartbeat) {
            return;
          }
          onEvent(rawEvent);
        },
      );

      if (!_disposed && generation == _generation) {
        onConnectionClosed?.call();
        _scheduleRetry(generation);
      }
    } catch (_) {
      if (!_disposed && generation == _generation) {
        onConnectionClosed?.call();
        _scheduleRetry(generation);
      }
    } finally {
      if (_activeClient == client) {
        _activeClient = null;
      }
      client.close();
    }
  }

  void _scheduleRetry(int generation) {
    if (_disposed || generation != _generation) return;
    _ready = false;
    _flushWaiters(false);
    _watchdogTimer?.cancel();
    _watchdogTimer = null;

    if (_attempts >= maxReconnectAttempts) {
      _setHealth(StreamHealthState.failed);
      return;
    }

    _attempts += 1;
    _setHealth(StreamHealthState.reconnecting);
    final delaySec = min(15, 1 << (_attempts - 1));
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: delaySec), () {
      if (!_disposed && generation == _generation) {
        _connect();
      }
    });
  }
}
