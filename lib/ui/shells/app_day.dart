import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../../domain/logbook.dart';
import '../app_controller.dart';
import '../app_format.dart';
import '../app_surface.dart';
import '../theme.dart';
import '../time_format.dart';
import '../widgets/inline_note.dart';

/// 当天详情（`docs/panels/app-home.md`『当天详情』）。
///
/// 入口是首页的今天摘要行或日行。**日签是这里唯一可写的字段**；任务只读，
/// 点一下去悬浮面板定位（`onTaskTap` 由壳接到 `expandOverlay`）。
///
/// 表面语言与首页同一套（[AppSurface]）：日签是一张强调色淡底的卡，任务按"完成 /
/// 没做完"各成一叠白卡，空态是虚线框。日期只在壳的顶栏出现一次。
class AppDayDetail extends StatelessWidget {
  final AppController controller;
  final DateTime day;
  final ValueChanged<String> onTaskTap;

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
        final today = controller.todayView;
        final detail = buildDayDetail(
          book: controller.logBook,
          tasks: controller.tasks,
          day: day,
          now: today.day,
          todayView: today,
          savedUnfinished: controller.dayHistory?.forDay(day),
        );

        return SingleChildScrollView(
          key: ValueKey('day-${detail.day}'),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _noteCard(theme, detail),
              const SizedBox(height: 20),
              _section(
                theme,
                title: '完成的事',
                count: detail.completed.length,
                child: detail.completed.isEmpty
                    ? _emptyCard(theme, '这天没有完成的事')
                    : _rowsCard(theme, [
                        for (final task in detail.completed)
                          _taskRow(context, theme, task.id, task.title,
                              time: task.completedAt, done: true),
                      ]),
              ),
              const SizedBox(height: 20),
              _section(
                theme,
                title: '没做完的',
                count: detail.unfinished.length,
                child: detail.unfinished.isEmpty
                    ? _emptyCard(
                        theme, detail.isToday ? '今天没有剩的' : '这天没有剩下的')
                    : _rowsCard(theme, [
                        for (final task in detail.unfinished)
                          _taskRow(context, theme, task.id, task.title,
                              time: task.deadline, done: false),
                      ]),
              ),
              if (detail.segments.isNotEmpty) ...[
                const SizedBox(height: 20),
                _section(
                  theme,
                  title: '这一天的记录',
                  child: _segmentCard(theme, detail.segments.first),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// 日签：整屏唯一带色的一块，和首页今天卡同一个来历。
  Widget _noteCard(ThemeData theme, DayDetail detail) {
    final muted = AppSurface.muted(theme);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: AppSurface.tint(theme),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '日签',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          InlineNote(
            initial: detail.note,
            placeholder: '写一句…',
            placeholderStyle: TextStyle(
              color: muted.withValues(alpha: 0.72),
              fontWeight: FontWeight.w400,
            ),
            maxLines: 3,
            style: TextStyle(
              fontSize: 17,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
            onSave: (text) => controller.setDailyNote(detail.day, text),
          ),
        ],
      ),
    );
  }

  Widget _section(
    ThemeData theme, {
    required String title,
    int? count,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (count != null && count > 0)
                Text(
                  '$count 件',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: AppSurface.muted(theme),
                  ),
                ),
            ],
          ),
        ),
        child,
      ],
    );
  }

  /// 一叠行：白卡、描边、极淡影，行间一条发丝线。
  Widget _rowsCard(ThemeData theme, List<Widget> rows) {
    return Container(
      decoration: BoxDecoration(
        color: AppSurface.card(theme),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppSurface.edge(theme)),
        boxShadow: AppSurface.cardShadow(theme),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Container(height: 1, color: AppSurface.hair(theme)),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  /// 空态：与首页"没写字的条目"同一种虚线框，不占卡片的重量。
  Widget _emptyCard(ThemeData theme, String text) {
    return CustomPaint(
      painter: DashedBorderPainter(color: AppSurface.hair(theme), radius: 18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12,
            color: AppSurface.muted(theme),
          ),
        ),
      ),
    );
  }

  Widget _taskRow(
    BuildContext context,
    ThemeData theme,
    String id,
    String title, {
    DateTime? time,
    required bool done,
  }) {
    final muted = AppSurface.muted(theme);
    return InkWell(
      onTap: () => onTaskTap(id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? AppColors.accent : Colors.transparent,
                border: done
                    ? null
                    : Border.all(
                        color: muted.withValues(alpha: 0.55),
                        width: 1.6,
                      ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
              ),
            ),
            if (time != null) ...[
              const SizedBox(width: 8),
              Text(
                fmtClock(context, time),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  color: muted,
                ),
              ),
            ],
            const SizedBox(width: 2),
            Icon(Icons.chevron_right, size: 18, color: muted),
          ],
        ),
      ),
    );
  }

  Widget _segmentCard(ThemeData theme, LogSegment segment) {
    final muted = AppSurface.muted(theme);
    final segments = controller.logBook.segmentsInOrder;
    // 按内容找（起止日 + 文字），不按对象身份：记录册每读一次盘就是一批新对象，
    // `identical` 会让所有段卡在那之后一起回落到 0 号色。
    final ref = LogSegmentRef.of(segment);
    final index = segments.indexWhere(ref.matches);
    final palette = AppColors.preset.bandsFor(theme.brightness);
    final band = palette[(index < 0 ? 0 : index) % palette.length];
    return Container(
      decoration: BoxDecoration(
        color: AppSurface.card(theme),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppSurface.edge(theme)),
        boxShadow: AppSurface.cardShadow(theme),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: band),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      segmentRange(segment),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: muted,
                      ),
                    ),
                    if (segment.text.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          segment.text.trim(),
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontSize: 14, height: 1.45),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
