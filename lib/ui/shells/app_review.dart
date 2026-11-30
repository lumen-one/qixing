import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../app_controller.dart';
import '../theme.dart';
import '../app_format.dart';

/// 月度回顾（`docs/panels/app-home.md`『月度回顾』）。
///
/// 从首页的本月目标卡 / 往月分隔卡进来，只有这一个入口。上半区是这个月的目标
/// （= `记录.md` 的月记，可写）与三个数字，下半区是全宽月历：段外日签一颗小实心点，
/// 记录段在格子下缘画一条细色带（与记录页同一套四色、按全册段序），今天淡圈。
/// 点某天 → 回首页滚到那天；空月整月灰着、点不动。
class AppMonthReview extends StatefulWidget {
  final AppController controller;

  /// 从哪个月的卡进来就落哪个月（唯一入口是首页的目标卡）。
  final DateTime initialMonth;
  final ValueChanged<DateTime> onPickDay;

  const AppMonthReview({
    super.key,
    required this.controller,
    required this.initialMonth,
    required this.onPickDay,
  });

  @override
  State<AppMonthReview> createState() => _AppMonthReviewState();
}

class _AppMonthReviewState extends State<AppMonthReview> {
  late DateTime _month =
      DateTime(widget.initialMonth.year, widget.initialMonth.month);

  @override
  void didUpdateWidget(covariant AppMonthReview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMonth != widget.initialMonth) {
      _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
    }
  }

  void _shift(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
    });
  }

  /// 写 / 改这个月的目标。空 = 删掉那个月那条（`setMonthNote` 自己吞掉空串）。
  Future<void> _editGoal() async {
    final current =
        widget.controller.logBook.monthNoteOf(_month.year, _month.month)?.text ??
            '';
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _GoalDialog(
        title: '${monthLabel(_month)}目标',
        initial: current,
      ),
    );
    if (text == null) return;
    await widget.controller.setMonthNote(_month.year, _month.month, text);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final muted = theme.colorScheme.onSurfaceVariant;
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final data = buildIndexMonth(
          book: widget.controller.logBook,
          tasks: widget.controller.tasks,
          month: _month,
          now: now,
        );
        final goal =
            widget.controller.logBook.monthNoteOf(_month.year, _month.month)?.text ??
                '';
        final bands = AppColors.preset.bandsFor(theme.brightness);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    monthLabel(_month),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    key: const ValueKey('index-prev'),
                    tooltip: '上个月',
                    iconSize: 18,
                    onPressed: () => _shift(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    key: const ValueKey('index-next'),
                    tooltip: '下个月',
                    iconSize: 18,
                    onPressed: () => _shift(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _goalCard(theme, goal, muted),
              const SizedBox(height: 10),
              Text(
                '完成 ${data.completedCount} 件 · 记录 ${data.segmentCount} 段 · '
                '日签 ${data.noteDays} 天',
                style: theme.textTheme.bodySmall
                    ?.copyWith(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 12),
              _weekHeader(theme, muted),
              const SizedBox(height: 2),
              ..._weeks(
                theme: theme,
                data: data,
                today: today,
                muted: muted,
                bands: bands,
              ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  Widget _goalCard(ThemeData theme, String goal, Color muted) {
    final written = goal.isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Color.alphaBlend(
            theme.colorScheme.onSurface.withValues(alpha: 0.08),
            theme.cardTheme.color ?? theme.colorScheme.surface,
          ),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _editGoal,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_month.month} 月目标',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(fontSize: 12, color: muted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        written ? goal : '写一句这个月要做成的事',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 15,
                          fontWeight: written ? FontWeight.w600 : null,
                          color: written
                              ? theme.colorScheme.onSurface
                              : muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.edit_outlined, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _weekHeader(ThemeData theme, Color muted) {
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    return Row(
      children: [
        for (final label in labels)
          Expanded(
            child: Center(
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: muted,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 一周一行；周一起头。空格子用 SizedBox 占位，保证列宽一致。
  List<Widget> _weeks({
    required ThemeData theme,
    required IndexMonth data,
    required DateTime today,
    required Color muted,
    required List<Color> bands,
  }) {
    final first = DateTime(_month.year, _month.month);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = first.weekday - 1; // 周一 = 0
    final cells = <Widget>[];
    for (var i = 0; i < leading; i++) {
      cells.add(const Expanded(child: SizedBox(height: 46)));
    }
    for (var day = 1; day <= days; day++) {
      final date = DateTime(_month.year, _month.month, day);
      cells.add(Expanded(
        child: _dayCell(
          theme: theme,
          date: date,
          today: today,
          data: data,
          muted: muted,
          bands: bands,
        ),
      ));
    }
    while (cells.length % 7 != 0) {
      cells.add(const Expanded(child: SizedBox(height: 46)));
    }

    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(Row(children: cells.sublist(i, i + 7)));
    }
    return rows;
  }

  Widget _dayCell({
    required ThemeData theme,
    required DateTime date,
    required DateTime today,
    required IndexMonth data,
    required Color muted,
    required List<Color> bands,
  }) {
    final isToday = date.year == today.year &&
        date.month == today.month &&
        date.day == today.day;
    final future = date.isAfter(today);
    final enabled = data.hasContent && !future;
    final numberColor = data.hasContent && !future
        ? theme.colorScheme.onSurface
        : muted.withValues(alpha: 0.35);
    final bandIndex = data.segmentBands[date.day];
    final band = bandIndex == null ? null : bands[bandIndex % bands.length];
    final hasDot = data.noteDots.contains(date.day);

    return InkWell(
      key: ValueKey('index-day-${date.year}-${date.month}-${date.day}'),
      borderRadius: BorderRadius.circular(8),
      onTap: enabled ? () => widget.onPickDay(date) : null,
      child: SizedBox(
        height: 46,
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: Container(
                margin: const EdgeInsets.only(top: 4),
                width: 28,
                height: 28,
                decoration: isToday
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.accent.withValues(alpha: 0.55),
                        ),
                      )
                    : null,
                alignment: Alignment.center,
                child: Text(
                  '${date.day}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: numberColor,
                  ),
                ),
              ),
            ),
            if (hasDot)
              Positioned(
                top: 32,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            if (band != null)
              Positioned(
                left: 6,
                right: 6,
                bottom: 4,
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: band,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 写目标的框：一句话，空着保存等于删掉这个月那条。
class _GoalDialog extends StatefulWidget {
  final String title;
  final String initial;

  const _GoalDialog({required this.title, required this.initial});

  @override
  State<_GoalDialog> createState() => _GoalDialogState();
}

class _GoalDialogState extends State<_GoalDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        minLines: 1,
        maxLines: 3,
        decoration: const InputDecoration(
          hintText: '这个月要做成的那一件事',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text.trim()),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
