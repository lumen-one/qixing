import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../../domain/logbook.dart';
import '../../domain/task.dart';
import '../app_controller.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/inline_note.dart';
import '../app_format.dart';

/// 当天详情（`docs/panels/app-home.md`『当天详情』）。
///
/// 入口是首页的今天摘要行或日行。**日签是这里唯一可写的字段**；任务只读，
/// 点一下去悬浮面板定位（`onTaskTap` 由壳接到 `expandOverlay`）。
class AppDayDetail extends StatelessWidget {
  final AppController controller;
  final DateTime day;
  final ValueChanged<Task> onTaskTap;

  const AppDayDetail({
    super.key,
    required this.controller,
    required this.day,
    required this.onTaskTap,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final muted = theme.colorScheme.onSurfaceVariant;
        final detail = buildDayDetail(
          book: controller.logBook,
          tasks: controller.tasks,
          day: day,
          now: DateTime.now(),
          todayView: controller.todayView,
        );

        return SingleChildScrollView(
          key: ValueKey('day-${detail.day}'),
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                dayTitle(detail.day),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: muted,
                ),
              ),
              const SizedBox(height: 4),
              InlineNote(
                initial: detail.note,
                placeholder: '写一句…',
                onSave: (text) =>
                    controller.setDailyNote(detail.day, text),
              ),
              const SizedBox(height: 16),
              _sectionTitle(theme, '完成的事'),
              if (detail.completed.isEmpty)
                _empty(theme, '没有完成的事')
              else
                for (final task in detail.completed)
                  _taskRow(
                    context,
                    theme,
                    task,
                    time: task.completedAt,
                    onTap: () => onTaskTap(task),
                  ),
              const SizedBox(height: 12),
              _sectionTitle(theme, '没做完的'),
              if (detail.unfinished.isEmpty)
                _empty(
                  theme,
                  detail.isToday ? '今天没有剩的' : '没有没做完的',
                )
              else
                for (final task in detail.unfinished)
                  _taskRow(
                    context,
                    theme,
                    task,
                    time: task.deadline,
                    onTap: () => onTaskTap(task),
                  ),
              if (detail.segments.isNotEmpty) ...[
                const SizedBox(height: 12),
                _sectionTitle(theme, '这一天的记录'),
                for (final segment in detail.segments)
                  _segmentCard(theme, segment),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _sectionTitle(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          text,
          style: theme.textTheme.labelMedium?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );

  Widget _empty(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 2),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );

  Widget _taskRow(
    BuildContext context,
    ThemeData theme,
    Task task, {
    DateTime? time,
    required VoidCallback onTap,
  }) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Text(
                task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
              ),
            ),
            if (time != null) ...[
              const SizedBox(width: 8),
              Text(
                fmtClock(context, time),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: muted,
                ),
              ),
            ],
            const SizedBox(width: 2),
            Icon(Icons.chevron_right, size: 16, color: muted),
          ],
        ),
      ),
    );
  }

  Widget _segmentCard(ThemeData theme, LogSegment segment) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final segments = controller.logBook.segmentsInOrder;
    // 按内容找（起止日 + 文字），不按对象身份：记录册每读一次盘就是一批新对象，
    // `identical` 会让所有段卡在那之后一起回落到 0 号色。
    final ref = LogSegmentRef.of(segment);
    final index = segments.indexWhere(ref.matches);
    final palette = AppColors.preset.bandsFor(theme.brightness);
    final band = palette[(index < 0 ? 0 : index) % palette.length];
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3,
              decoration: BoxDecoration(
                color: band,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    segmentRange(segment),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: muted,
                    ),
                  ),
                  if (segment.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        segment.text,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
