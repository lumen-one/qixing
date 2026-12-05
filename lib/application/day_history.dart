import '../domain/task.dart';
import '../domain/time_context.dart';
import 'today_view.dart';

typedef UnfinishedTask = ({String id, String title, DateTime? deadline});

List<UnfinishedTask> unfinishedTasks(Iterable<Task> tasks) => [
  for (final task in tasks)
    (id: task.id, title: task.title, deadline: task.deadline),
];

abstract class DayHistoryPort {
  Future<Map<DateTime, List<UnfinishedTask>>> load();
  Future<void> save(DateTime day, List<UnfinishedTask> tasks);
}

/// Keeps the last observed numbered list for each local calendar day.
class DayHistory {
  DayHistory(this._port);

  final DayHistoryPort _port;
  final _days = <DateTime, List<UnfinishedTask>>{};
  final _pending = <DateTime>{};
  Future<void>? _writing;

  Future<void> load() async {
    _days.addAll(await _port.load());
  }

  List<UnfinishedTask>? forDay(DateTime day) => _days[dayOf(day)];

  Iterable<DateTime> get daysWithTasks =>
      _days.keys.where((day) => _days[day]!.isNotEmpty);

  Future<void> record(TodayView today) {
    final day = dayOf(today.day);
    final tasks = unfinishedTasks(today.numbered);
    final previous = _days[day];
    if (previous == null ||
        previous.length != tasks.length ||
        Iterable<int>.generate(
          tasks.length,
        ).any((i) => tasks[i] != previous[i])) {
      _days[day] = List.unmodifiable(tasks);
      _pending.add(day);
    }
    if (_pending.isEmpty) return _writing ?? Future.value();
    return _writing ??= _flush().whenComplete(() => _writing = null);
  }

  Future<void> _flush() async {
    final failed = <DateTime>{};
    while (_pending.isNotEmpty) {
      final day = _pending.first;
      _pending.remove(day);
      try {
        await _port.save(day, _days[day]!);
      } catch (_) {
        // Retry on the next observation, including after the date rolls over.
        failed.add(day);
      }
    }
    _pending.addAll(failed);
  }
}
