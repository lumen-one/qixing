import 'dart:io';

import 'doc_lint.dart';

/// 文档门禁的命令行外壳；检查规则在 `tool/doc_lint.dart`。
///
/// 平时用不着它——`flutter test` 会通过 `test/docs_test.dart` 自动检查。
/// 这个命令用在两种场合：只想查文档（比全量测试快），以及看明细。
///
/// - `--strict`：警告也算失败
/// - `--dump-chapters`：打印每份文档提取到的章节号（调规则时用）
void main(List<String> args) {
  exitCode = checkDocs(loadRepoDocs(), args, stdout);
}

int checkDocs(DocLint lint, List<String> args, StringSink output) {
  final paths = lint.paths;
  final missing = ['README.md', 'AGENTS.md', 'docs/AGENTS.md']
      .where((path) => !paths.contains(path))
      .toList();
  if (missing.isNotEmpty) {
    output.writeln('文档检查失败：缺少必需文档 ${missing.join('、')}。请从仓库内运行。');
    return 1;
  }
  final count = paths.length;

  if (args.contains('--dump-chapters')) {
    for (final path in paths) {
      output.writeln('$path: ${lint.chaptersOf(path)}');
    }
    return 0;
  }

  final problems = lint.run();

  if (problems.isEmpty) {
    output.writeln('文档检查通过：$count 个文件，无问题。');
    return 0;
  }

  var currentFile = '';
  for (final p in problems) {
    if (p.file != currentFile) {
      currentFile = p.file;
      output.writeln('\n$currentFile');
    }
    final tag = p.severity == LintSeverity.error ? '错误' : '警告';
    output.writeln('  ${p.line.toString().padLeft(4)}  $tag  ${p.message}');
  }

  final errors =
      problems.where((p) => p.severity == LintSeverity.error).length;
  final warnings = problems.length - errors;

  output.writeln('\n合计：$errors 个错误，$warnings 个警告（$count 个文件）。');
  return errors > 0 || (args.contains('--strict') && warnings > 0) ? 1 : 0;
}
