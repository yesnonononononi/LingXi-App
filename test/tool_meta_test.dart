import 'package:flutter_test/flutter_test.dart';
import 'package:lingxi_app/utils/tool_meta.dart';

void main() {
  group('resolveToolMeta', () {
    test('description 优先于 intention，path 排在 target 候选末尾', () {
      final meta = resolveToolMeta({
        'args': {
          'intention': '旧意图',
          'description': '搜索路由定义',
          'pattern': 'Router',
          'path': 'src/main.dart',
        },
      });
      expect(meta.intention, '搜索路由定义');
      expect(meta.target, 'Router');
    });

    test('缺少意图字段时回落到作用对象 target', () {
      final meta = resolveToolMeta({
        'args': {'path': 'lib/main.dart'},
      });
      expect(meta.target, 'lib/main.dart');
      expect(meta.intention, 'lib/main.dart');
    });
  });
}
