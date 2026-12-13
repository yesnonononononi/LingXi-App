import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/api/session_api.dart';
import 'package:lingxi_app/api/sse_client.dart';
import 'package:lingxi_app/state/chat_turn_store.dart';
import 'package:lingxi_app/utils/tool_display.dart';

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
        UserMessageRenderItem,
        AssistantTurnRenderItem,
      ]);

      store.applySseEvent(
        _ev('EXECUTION_STARTED', {
          'metaData': {'sessionId': sid, 'turnId': tid},
        }),
        sid,
      );

      // Step 1: responseId=100 的思考 + 工具调用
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
          'args': '{"command":"git status","description":"查看 git 状态"}',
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

      // Step 2: responseId=200 新一轮思考 + 流式正文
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
      final midAssistant = midItems.whereType<AssistantTurnRenderItem>().single;
      final midThoughts = midAssistant.processSteps.whereType<ThoughtProcessStep>().toList();
      expect(midThoughts.length, 2);
      expect(midThoughts[0].text, '先查仓库');
      expect(midThoughts[0].streaming, isFalse);
      expect(midThoughts[1].text, '结果出来了');
      expect(midThoughts[1].streaming, isTrue);

      // 未包 `args` 层的直播参数也能被 tool_meta 提取出意图。
      final midTool = midAssistant.processSteps.whereType<ToolProcessStep>().single;
      expect((midTool.toolCall.rawInput as Map)['args']?['description'], '查看 git 状态');

      // 终态 TURN_SNAPSHOT 携带 userMessage 并标记 isBody=true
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
      expect(finalItems.length, 2);
      final userItem = finalItems[0] as UserMessageRenderItem;
      final aiItem = finalItems[1] as AssistantTurnRenderItem;
      expect(userItem.message.text, '查一下状态');
      expect(aiItem.processSteps.length, 3);
      expect((aiItem.processSteps[0] as ThoughtProcessStep).text, '先查仓库');
      expect((aiItem.processSteps[1] as ToolProcessStep).toolCall.id, 'call_1');
      expect((aiItem.processSteps[2] as ThoughtProcessStep).text, '结果出来了');
      expect(aiItem.bodyText, '一切正常');
      expect(aiItem.isTerminal, isTrue);
      expect(store.runStatus, 'IDLE');
    });

    test('只有附件的提问不会消失：userAttachments 透传到用户消息，图片与文件分开判定', () {
      final store = ChatTurnStore();
      const sid = '10';
      const tid = '21';

      store.applySseEvent(
        _ev('TURN_SNAPSHOT', {
          'sessionId': sid,
          'turnId': tid,
          'viewVersion': '1',
          'view': {
            'sessionId': sid,
            'turnId': tid,
            'status': 'RUNNING',
            'viewVersion': '1',
            'userMessage': '',
            'userAttachments': [
              {
                'id': 'a1',
                'name': 'spec.pdf',
                'extension': 'pdf',
                'kind': 'document',
                'mime': 'application/pdf',
                'sizeBytes': 1638,
              },
              {
                'id': 'a2',
                'name': 'shot.png',
                'extension': 'png',
                'kind': 'image',
                'mime': 'image/png',
                'sizeBytes': 2048,
              },
            ],
            'blocks': [],
          },
        }),
        sid,
      );

      final user = store.buildRenderItems().first as UserMessageRenderItem;
      expect(user.message.text, '');
      expect(user.message.attachments.map((a) => a.name).toList(), ['spec.pdf', 'shot.png']);
      expect(user.message.attachments.first.isImage, isFalse);
      expect(user.message.attachments.last.isImage, isTrue);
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
      expect((store.buildRenderItems().first as UserMessageRenderItem).message.text, 'hi');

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
      final ai = store.buildRenderItems().whereType<AssistantTurnRenderItem>().single;
      final tool = ai.processSteps.whereType<ToolProcessStep>().single.toolCall;
      expect(tool.status, 'completed');
    });

    test('后置非正文块留在 processSteps 且 isBody=true 正文保持独立正文位并透传 turns 元信息', () {
      final store = ChatTurnStore();
      store.applyMessagePage(
        SessionMessagePageVO.fromJson({
          'records': [],
          'hasMore': false,
          'turns': {
            '9': {
              'turnId': '9',
              'status': 'COMPLETED',
              'totalTokens': 1540,
              'elapsedMs': 4200,
              'startedAt': '2026-12-03T10:00:00Z',
            },
          },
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
      expect(items.length, 4);
      final ai1 = items[1] as AssistantTurnRenderItem;
      expect(ai1.bodyText, '正式回答');
      expect(ai1.processSteps.length, 2);
      expect((ai1.processSteps[0] as ToolProcessStep).toolCall.toolName, 'write_wiki');
      expect((ai1.processSteps[1] as TextProcessStep).text, '已顺手记入 wiki');
      expect(ai1.turnMeta?.totalTokens, 1540);
      expect(ai1.turnMeta?.elapsedMs, 4200);
      expect((items[2] as UserMessageRenderItem).message.text, '问题2');
      expect((items[3] as AssistantTurnRenderItem).bodyText, '第二轮回答');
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
