import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/check_review_replies.dart';

const _metadata = '''
时间（UTC）：2026-12-03T07:55:27Z
评审目标：ef820b3
比较基线：第一父提交
模型：test/model

''';
const _report = '# 文档评审\n\n未发现可证实的问题。\n';
const _heading = '## 提交者回复';
const _time = '核实时间：2026-12-03 15:56:00 +08:00';

void main() {
  test('本地 Pi 评审报告均已回复', () {
    final pending = pendingReviewReplies(Directory('docs/pi-reviews'));
    expect(pending, isEmpty, reason: pendingReviewReplyMessage(pending));
  });

  group('评审回复检查', () {
    late Directory directory;

    setUp(() => directory = Directory.systemTemp.createTempSync('pi-review-'));
    tearDown(() => directory.deleteSync(recursive: true));

    File save(String name, String body) {
      final uri = directory.uri.resolve(name);
      return File.fromUri(uri)..writeAsStringSync(_metadata + body);
    }

    test('没有本地目录、只有失败摘要或无关文件时通过', () {
      final missing = Directory.fromUri(directory.uri.resolve('missing/'));
      expect(pendingReviewReplies(missing), isEmpty);

      save('failure.log', '文档评审未完成。Pi 超时。');
      save('notes.txt', _report);
      expect(pendingReviewReplies(directory), isEmpty);
    });

    test('每份成功报告都需要带时间和结论的回复', () {
      final missing = save('a.log', _report);
      final empty = save('b.log', '$_report\n$_heading\n');
      final wrongTime = save('c.log', '$_report\n$_heading\n核实时间：稍后\n结论。');
      final timeOnly = save('d.log', '$_report\n$_heading\n$_time\n');
      final wrongHeading = save('e.log', '$_report\n> $_heading\n$_time\n结论。');
      final completed = '$_report\n$_heading\n\n$_time\n\n无需后续修订。\n';
      final replied = save('f.log', completed);
      replied.writeAsStringSync(
        replied.readAsStringSync().replaceAll('\n', '\r\n'),
      );

      expect(pendingReviewReplies(directory), [
        missing.path,
        empty.path,
        wrongTime.path,
        timeOnly.path,
        wrongHeading.path,
      ]);
    });
  });
}
