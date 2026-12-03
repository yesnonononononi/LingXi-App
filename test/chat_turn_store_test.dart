import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/api/session_api.dart';
import 'package:lingxi_app/api/sse_client.dart';
import 'package:lingxi_app/state/chat_turn_store.dart';

RawSseEvent _ev(String name, Map<String, dynamic> data) {
  return RawSseEvent(event: name, data: data, raw: '');
}

void main() {
  group('ChatTurnStore', () {
    test('多步工具轮次按 responseId/order 递增且跨工具步不重复思考与正文', () {
      final store = ChatTurnStore();
      const sid = '100';
      const tid = '200';

      store.addOptimisticUserMessage(commandId: 'cmd1', text: '查一下状态');
      expect(store.buildRenderItems().map((e) => e.runtimeType).toList(), [
        MessageRenderItem, // 乐观用户消息
        MessageRenderItem, // 等待占位
      ]);

      store.applySseEvent(
        _ev('EXECUTION_STARTED', {
          'metaData': {'sessionId': sid, 'turnId': tid},
        }),
        sid,
      );

      // Step 1: responseId=100 的思考 + 工具准备/调用
      store.applySseEvent(
        _ev('PARTIAL_THINKING', {
          'metaData': {'sessionId': sid, 'turnId': tid},
          'responseId': '100',
          'offset': 0,
          'order': 0,
          'content': '先查仓库',
        }),
        sid,
      );
      store.applySseEvent(
        _ev('AI_MESSAGE', {
          'metaData': {'sessionId': sid, 'turnId': tid},
          'responseId': '100',
          'thinking': '先查仓库',
          'text': '',
          'order': 1,
          'thinkingOrder': 0,
        }),
        sid,
      );
      store.applySseEvent(
        _ev('TOOL_CALL', {
          'metaData': {'sessionId': sid, 'turnId': tid},
          'responseId': '100',
          'requestIndex': 0,
          'requestId': 'call_1',
          'toolName': 'execute_command',
          'args': '{"command":"git status"}',
        }),
        sid,
      );
      store.applySseEvent(
        _ev('TOOL_COMPLETED', {
          'metaData': {'sessionId': sid, 'turnId': tid},
          'responseId': '100',
          'requestIndex': 0,
          'requestId': 'call_1',
          'toolName': 'execute_command',
          'resultStatus': 'COMPLETED',
        }),
        sid,
      );

      // Step 2: responseId=200 新一轮思考（绝不能把 responseId=100 的思考重复挂在底部）
      store.applySseEvent(
        _ev('PARTIAL_THINKING', {
          'metaData': {'sessionId': sid, 'turnId': tid},
          'responseId': '200',
          'offset': 0,
          'order': 0,
          'content': '结果出来了',
        }),
        sid,
      );
      store.applySseEvent(
        _ev('PARTIAL_TEXT', {
          'metaData': {'sessionId': sid, 'turnId': tid},
          'responseId': '200',
          'offset': 0,
          'order': 1,
          'content': '一切正常',
        }),
        sid,
      );

      final midItems = store.buildRenderItems();
      final thinkings = midItems.whereType<ThinkingRenderItem>().toList();
      expect(thinkings.length, 2);
      expect(thinkings[0].text, '先查仓库');
      expect(thinkings[0].streaming, isFalse);
      expect(thinkings[1].text, '结果出来了');
      expect(thinkings[1].streaming, isTrue);

      // 终态 TURN_SNAPSHOT 携带 userMessage 并标记 isBody=true，自动替换乐观气泡并锁定顺序
      store.applySseEvent(
        _ev('TURN_SNAPSHOT', {
          'sessionId': sid,
          'turnId': tid,
          'viewVersion': '3',
          'view': {
            'sessionId': sid,
            'turnId': tid,
            'status': 'COMPLETED',
            'viewVersion': '3',
            'userMessage': '查一下状态',
            'blocks': [
              {
                'blockId': 'thinking:100',
                'type': 'THINKING',
                'responseId': '100',
                'order': 0,
                'status': 'COMPLETE',
                'text': '先查仓库',
              },
              {
                'blockId': 'tool:call_1',
                'type': 'TOOL',
                'responseId': '100',
                'order': 2,
                'status': 'COMPLETED',
                'toolCallId': 'call_1',
                'toolName': 'execute_command',
              },
              {
                'blockId': 'thinking:200',
                'type': 'THINKING',
                'responseId': '200',
                'order': 0,
                'status': 'COMPLETE',
                'text': '结果出来了',
              },
              {
                'blockId': 'text:200',
                'type': 'TEXT',
                'responseId': '200',
                'order': 1,
                'status': 'COMPLETE',
                'isBody': true,
                'text': '一切正常',
              },
            ],
          },
        }),
        sid,
      );

      final finalItems = store.buildRenderItems();
      expect(finalItems.length, 5);
      expect((finalItems[0] as MessageRenderItem).message.type, 'USER');
      expect((finalItems[1] as ThinkingRenderItem).text, '先查仓库');
      expect((finalItems[2] as ToolRenderItem).toolCall.id, 'call_1');
      expect((finalItems[3] as ThinkingRenderItem).text, '结果出来了');
      expect((finalItems[4] as MessageRenderItem).message.text, '一切正常');
      expect(store.runStatus, 'IDLE');
    });

    test('viewVersion 按数值比较("10" > "9")并丢弃乱序旧快照，BLOCK_UPSERT 同版本仍更新', () {
      final store = ChatTurnStore();
      const sid = '10';
      const tid = '20';

      store.applySseEvent(
        _ev('TURN_SNAPSHOT', {
          'sessionId': sid,
          'turnId': tid,
          'viewVersion': '10',
          'view': {
            'sessionId': sid,
            'turnId': tid,
            'status': 'RUNNING',
            'viewVersion': '10',
            'userMessage': 'hi',
            'blocks': [
              {
                'blockId': 'tool:c1',
                'type': 'TOOL',
                'responseId': '50',
                'order': 2,
                'status': 'STARTED',
                'toolCallId': 'c1',
                'toolName': 'read_file',
              },
            ],
          },
        }),
        sid,
      );

      // 较旧的 viewVersion=9 快照到达，应被丢弃（不得用字典序误判 "9" > "10"）
      store.applySseEvent(
        _ev('TURN_SNAPSHOT', {
          'sessionId': sid,
          'turnId': tid,
          'viewVersion': '9',
          'view': {
            'sessionId': sid,
            'turnId': tid,
            'status': 'RUNNING',
            'viewVersion': '9',
            'userMessage': 'stale',
            'blocks': [],
          },
        }),
        sid,
      );
      expect(
        (store.buildRenderItems().first as MessageRenderItem).message.text,
        'hi',
      );

      // 同版本 viewVersion=10 的 BLOCK_UPSERT 仍需生效，把工具更新为 COMPLETED
      store.applySseEvent(
        _ev('BLOCK_UPSERT', {
          'sessionId': sid,
          'turnId': tid,
          'viewVersion': '10',
          'view': {
            'sessionId': sid,
            'turnId': tid,
            'status': 'RUNNING',
            'viewVersion': '10',
            'blocks': [
              {
                'blockId': 'tool:c1',
                'type': 'TOOL',
                'responseId': '50',
                'order': 2,
                'status': 'COMPLETED',
                'toolCallId': 'c1',
                'toolName': 'read_file',
              },
            ],
          },
        }),
        sid,
      );
      final tool = store.buildRenderItems().whereType<ToolRenderItem>().single.toolCall;
      expect(tool.status, 'completed');
    });

    test('后置非正文块(如 wiki 沉淀)不抢占 isBody=true 正式回复的末尾位置', () {
      final store = ChatTurnStore();
      store.applyMessagePage(
        SessionMessagePageVO.fromJson({
          'records': [],
          'hasMore': false,
          'turnViews': {
            '9': {
              'sessionId': '1',
              'turnId': '9',
              'status': 'COMPLETED',
              'viewVersion': '5',
              'userMessage': '问题1',
              'blocks': [
                {
                  'blockId': 'text:100',
                  'type': 'TEXT',
                  'responseId': '100',
                  'order': 1,
                  'status': 'COMPLETE',
                  'isBody': true,
                  'text': '正式回答',
                },
                {
                  'blockId': 'tool:w1',
                  'type': 'TOOL',
                  'responseId': '200',
                  'order': 2,
                  'status': 'COMPLETED',
                  'toolCallId': 'w1',
                  'toolName': 'write_wiki',
                },
                {
                  'blockId': 'text:300',
                  'type': 'TEXT',
                  'responseId': '300',
                  'order': 1,
                  'status': 'COMPLETE',
                  'isBody': false,
                  'text': '已顺手记入 wiki',
                },
              ],
            },
            '10': {
              'sessionId': '1',
              'turnId': '10',
              'status': 'COMPLETED',
              'viewVersion': '1',
              'userMessage': '问题2',
              'blocks': [
                {
                  'blockId': 'text:400',
                  'type': 'TEXT',
                  'responseId': '400',
                  'order': 1,
                  'status': 'COMPLETE',
                  'isBody': true,
                  'text': '第二轮回答',
                },
              ],
            },
          },
        }),
      );

      final items = store.buildRenderItems();
      // 验证 turn 9 在 turn 10 之前（数值 9 < 10），且 turn 9 末尾是「正式回答」
      expect((items[0] as MessageRenderItem).message.text, '问题1');
      expect((items[1] as ToolRenderItem).toolCall.toolName, 'write_wiki');
      expect((items[2] as MessageRenderItem).message.text, '已顺手记入 wiki');
      expect((items[3] as MessageRenderItem).message.text, '正式回答');
      expect((items[4] as MessageRenderItem).message.text, '问题2');
      expect((items[5] as MessageRenderItem).message.text, '第二轮回答');
    });

    test('严格按 sessionId 过滤，忽略子会话 SSE 事件', () {
      final store = ChatTurnStore();
      store.applySseEvent(
        _ev('PARTIAL_TEXT', {
          'metaData': {'sessionId': '999', 'turnId': '888'},
          'responseId': '100',
          'content': '子会话文本不应混入主界面',
        }),
        '100',
      );
      expect(store.buildRenderItems(), isEmpty);
    });
  });
}
