import 'dart:convert';
import 'dart:io';

import '../application/day_history.dart';
import '../application/today_view.dart';

class FileDayHistoryPort implements DayHistoryPort {
  FileDayHistoryPort(String taskDir)
    : _dir = Directory.fromUri(
        Directory(taskDir).uri.resolve('.gtd/day-history/'),
      );

  final Directory _dir;

  @override
  Future<Map<DateTime, List<UnfinishedTask>>> load() async {
    final days = <DateTime, List<UnfinishedTask>>{};
    if (!await _dir.exists()) return days;
    await for (final entry in _dir.list(followLinks: false)) {
      if (entry is! File) continue;
      final day = _dateFromFile(entry);
      if (day == null) continue;
      try {
        final rows = jsonDecode(await entry.readAsString()) as List<Object?>;
        days[day] = List.unmodifiable(rows.map(_decodeTask));
      } on IOException {
        continue;
      } on FormatException {
        continue;
      } on TypeError {
        continue;
      }
    }
    return days;
  }

  static DateTime? _dateFromFile(File file) {
    final name = file.uri.pathSegments.last;
    if (!name.endsWith('.json')) return null;
    final day = DateTime.tryParse(name.substring(0, name.length - 5));
    return day != null && name == '${dayMark(day)}.json' ? day : null;
  }

  static UnfinishedTask _decodeTask(Object? row) {
    final task = row as Map<String, Object?>;
    final deadline = task['deadline'] as String?;
    return (
      id: task['id'] as String,
      title: task['title'] as String,
      deadline: deadline == null ? null : DateTime.parse(deadline),
    );
  }

  @override
  Future<void> save(DateTime day, List<UnfinishedTask> tasks) async {
    await _dir.create(recursive: true);
    final payload = jsonEncode([
      for (final task in tasks)
        {
          'id': task.id,
          'title': task.title,
          'deadline': task.deadline?.toIso8601String(),
        },
    ]);
    final target = File.fromUri(_dir.uri.resolve('${dayMark(day)}.json'));
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsString(payload, flush: true);
    await temporary.rename(target.path);
  }
}
