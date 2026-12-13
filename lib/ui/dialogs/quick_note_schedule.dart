import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/task.dart';
import '../widgets/month_calendar.dart';
import 'date_pick.dart';
import 'time_pick.dart';

typedef QuickNoteSchedule = ({TaskType type, DateTime? deadline});

Future<QuickNoteSchedule?> pickQuickNoteSchedule(
  BuildContext context,
  QuickNoteSchedule initial,
) {
  return showModalBottomSheet<QuickNoteSchedule>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _QuickNoteScheduleSheet(initial: initial),
  );
}

class _QuickNoteScheduleSheet extends StatefulWidget {
  final QuickNoteSchedule initial;

  const _QuickNoteScheduleSheet({required this.initial});

  @override
  State<_QuickNoteScheduleSheet> createState() =>
      _QuickNoteScheduleSheetState();
}

class _QuickNoteScheduleSheetState extends State<_QuickNoteScheduleSheet> {
  late TaskType _type = widget.initial.type;
  late DateTime? _day = widget.initial.deadline;

  Future<void> _pickDay(DateTime day) async {
    setState(() => _day = day);
    final kind = _type == TaskType.fixed ? '开始' : '截止';
    final time = await pickTime(
      context,
      initial: TimeOfDay.fromDateTime(
        widget.initial.deadline ?? atDefaultHour(day, _type),
      ),
      title: '${day.month}-${day.day} $kind时间',
    );
    if (!mounted || time == null) return;
    Navigator.of(context).pop<QuickNoteSchedule>((
      type: _type,
      deadline: DateTime(day.year, day.month, day.day, time.hour, time.minute),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '选择日期',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (widget.initial.deadline != null)
                        TextButton(
                          onPressed: () =>
                              Navigator.of(context).pop<QuickNoteSchedule>((
                                type: TaskType.flex,
                                deadline: null,
                              )),
                          child: const Text('不排期'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<TaskType>(
                    segments: const [
                      ButtonSegment(value: TaskType.flex, label: Text('截止型')),
                      ButtonSegment(value: TaskType.fixed, label: Text('开始型')),
                    ],
                    selected: {_type},
                    onSelectionChanged: (type) =>
                        setState(() => _type = type.single),
                  ),
                  MonthCalendar(
                    selected: _day,
                    gridMaxHeight: math.max(96, constraints.maxHeight - 170),
                    onPick: _pickDay,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
