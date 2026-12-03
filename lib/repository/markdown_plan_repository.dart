import 'dart:io';

import '../domain/plan.dart';
import 'markdown_plan_codec.dart';
import 'plan_codec.dart';
import 'plan_repository.dart';

/// Markdown 实现：任务目录下的编排或每日记录时间轴（附录 B.7）。
class MarkdownPlanRepository implements PlanRepository {
  final String dirPath;
  final PlanCodec codec;
  final bool dailyRecord;
  final List<String> _warnings = [];
  final File _file;

  MarkdownPlanRepository(
    this.dirPath, {
    PlanCodec? codec,
    this.dailyRecord = false,
  })  : codec = codec ?? MarkdownPlanCodec(),
        _file = File(
          '$dirPath${Platform.pathSeparator}${dailyRecord ? '每日记录.md' : '编排.md'}',
        );

  @override
  List<String> get warnings => List.unmodifiable(_warnings);

  @override
  Future<PlanDocument> load() async {
    _warnings.clear();
    if (!_file.existsSync()) return PlanDocument();
    try {
      final raw = await _file.readAsString();
      final result = codec.decode(raw);
      _warnings.addAll(result.warnings);
      return dailyRecord
          ? PlanDocument(days: _recordDays(result.days))
          : PlanDocument(days: result.days, template: result.template);
    } catch (e) {
      _warnings.add('${_file.path}: $e');
      return PlanDocument();
    }
  }

  @override
  Future<void> save(PlanDocument doc) async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(
      dailyRecord
          ? codec.encode(_recordDays(doc.days))
          : codec.encode(doc.days, template: doc.template),
    );
  }

  List<DayPlan> _recordDays(List<DayPlan> days) => [
        for (final day in days)
          if (day.entries.isNotEmpty)
            DayPlan(day: day.day, entries: day.entries),
      ];
}
