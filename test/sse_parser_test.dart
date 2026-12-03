import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/api/sse_client.dart';

void main() {
  group('parseSseBlock', () {
    test('解析标准 event 与单行 data', () {
      final ev = parseSseBlock('event: PARTIAL_TEXT\ndata: {"content":"你好"}');
      expect(ev, isNotNull);
      expect(ev!.event, 'PARTIAL_TEXT');
      expect(ev.data?['content'], '你好');
    });

    test('忽略注释行并拼接多行 data', () {
      final ev = parseSseBlock(
        ': keepalive\nevent: AI_MESSAGE\ndata: {"text":\ndata: "hello"}',
      );
      expect(ev, isNotNull);
      expect(ev!.event, 'AI_MESSAGE');
      expect(ev.data?['text'], 'hello');
    });

    test('兼容 CRLF 并识别 READY / HEARTBEAT 信号', () {
      final ready = parseSseBlock('event: READY\r\ndata: {}');
      final hb = parseSseBlock('event: HEARTBEAT\r\ndata: {"ts":1}');
      expect(ready?.event, sseSignalReady);
      expect(hb?.event, sseSignalHeartbeat);
      expect(parseSseBlock(': only comment'), isNull);
    });
  });

  group('readSseByteStream', () {
    test('正确拼接跨 chunk 的 UTF-8 多字节中文和事件边界', () async {
      final payload = utf8.encode(
        ': keepalive\n\n'
        'event: READY\ndata: {}\n\n'
        'event: PARTIAL_TEXT\ndata: {"content":"你好世界🚀"}\r\n\r\n'
        'event: EXECUTION_COMPLETED\ndata: {"executionId":"1"}',
      );
      // 故意在多字节 UTF-8 字符中间切块（每 5 字节一帧）。
      final controller = StreamController<List<int>>();
      final events = <RawSseEvent>[];
      final future = readSseByteStream(controller.stream, onEvent: events.add);

      for (var i = 0; i < payload.length; i += 5) {
        final end = (i + 5 < payload.length) ? i + 5 : payload.length;
        controller.add(payload.sublist(i, end));
      }
      await controller.close();
      await future;

      expect(events.length, 3);
      expect(events[0].event, sseSignalReady);
      expect(events[1].event, 'PARTIAL_TEXT');
      expect(events[1].data?['content'], '你好世界🚀');
      expect(events[2].event, 'EXECUTION_COMPLETED');
    });
  });
}
