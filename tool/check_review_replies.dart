import 'dart:convert';
import 'dart:io';

const _replyHeading = '## 提交者回复';
final _replyTime = RegExp(r'^核实时间[：:]\s*');

List<String> pendingReviewReplies(Directory directory) {
  if (!directory.existsSync()) return [];

  final pending = <String>[];
  for (final entry in directory.listSync(followLinks: false)) {
    if (entry is File &&
        entry.path.endsWith('.log') &&
        _needsReply(entry.readAsStringSync())) {
      pending.add(entry.path);
    }
  }
  return pending..sort();
}

bool _needsReply(String record) {
  final lines = const LineSplitter()
      .convert(record)
      .map((line) => line.trim())
      .toList();
  final metadataEnd = lines.indexOf('');
  if (metadataEnd == -1) return false;

  final report = lines.skip(metadataEnd + 1).where((line) => line.isNotEmpty);
  if (report.isEmpty || !report.first.startsWith('# 文档评审')) return false;

  final heading = lines.lastIndexOf(_replyHeading);
  if (heading <= metadataEnd) return true;

  final reply = lines.skip(heading + 1).where((line) => line.isNotEmpty);
  if (reply.isEmpty || !_replyTime.hasMatch(reply.first)) return true;

  final time = reply.first.replaceFirst(_replyTime, '');
  return DateTime.tryParse(time) == null ||
      !reply.skip(1).any((line) => !line.startsWith('#'));
}

String pendingReviewReplyMessage(List<String> pending) =>
    '以下 Pi 评审缺少回复。请在对应报告末尾追加 $_replyHeading，'
    '先写核实时间（例如“核实时间：2026-12-03T16:00:00+08:00”），'
    '再写处理结论。\n${pending.join('\n')}';

void main() {
  final directory = Directory.fromUri(
    Platform.script.resolve('../docs/pi-reviews/'),
  );
  final pending = pendingReviewReplies(directory);
  if (pending.isNotEmpty) {
    stderr.writeln(pendingReviewReplyMessage(pending));
    exitCode = 1;
  }
}
