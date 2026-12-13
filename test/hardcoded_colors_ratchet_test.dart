import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// UI 层写死颜色的数量只能减少、不能增加。
///
/// 新代码请从 `context.tokens`（lib/app/theme/app_tokens.dart）或
/// `Theme.of(context).colorScheme` 取色。确实减少了写死颜色时，把下面的
/// 上限同步调低，锁住进度。
const _limits = <String, int>{
  'lib/pages': 122,
  'lib/components': 66,
};

final _patterns = [
  RegExp(r'Colors\.black\b'),
  RegExp(r'Colors\.white\b'),
  RegExp(r'Color\(0x[0-9A-Fa-f]{8}\)'),
];

int _countIn(String dir) {
  var total = 0;
  final files = Directory(dir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final file in files) {
    for (final line in file.readAsLinesSync()) {
      for (final pattern in _patterns) {
        total += pattern.allMatches(line).length;
      }
    }
  }
  return total;
}

void main() {
  for (final entry in _limits.entries) {
    test('${entry.key} 写死的颜色不超过 ${entry.value} 处', () {
      final count = _countIn(entry.key);
      expect(
        count,
        lessThanOrEqualTo(entry.value),
        reason: '${entry.key} 新增了写死的颜色，请改用设计令牌。',
      );
    });
  }
}
