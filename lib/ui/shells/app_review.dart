import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../../domain/logbook.dart';
import '../../domain/plan.dart';
import '../app_controller.dart';
import '../app_format.dart';
import '../app_surface.dart';
import '../theme.dart';
import '../time_format.dart';

/// 月历和所选日期的回顾，同页编辑月记与日签。
class AppMonthReview extends StatefulWidget {
  final AppController controller;
  final DateTime initialMonth;
  final ValueChanged<DateTime> onLocateInHome;

  const AppMonthReview({
    super.key,
    required this.controller,
    required this.initialMonth,
    required this.onLocateInHome,
  });

  @override
  State<AppMonthReview> createState() => _AppMonthReviewState();
}

class _AppMonthReviewState extends State<AppMonthReview> {
  late DateTime _month = DateTime(
    widget.initialMonth.year,
    widget.initialMonth.month,
  );
  int? _pickedDay;

  @override
  void didUpdateWidget(covariant AppMonthReview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMonth.year != widget.initialMonth.year ||
        oldWidget.initialMonth.month != widget.initialMonth.month) {
      _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
      _pickedDay = null;
    }
  }

  void _showMonth(DateTime month) {
    setState(() {
      _month = DateTime(month.year, month.month);
      _pickedDay = null;
    });
  }

  Future<void> _editMonthNote() async {
    final month = _month;
    final current = widget.controller.logBook
        .monthNoteOf(month.year, month.month)
        ?.text;
    await showDialog<void>(
      context: context,
      builder: (_) => _NoteDialog(
        title: '${month.month} 月月记',
        initial: current ?? '',
        hint: '写一句月记',
        maxLines: 3,
        onSave: (text) =>
            widget.controller.setMonthNote(month.year, month.month, text),
      ),
    );
  }

  Future<void> _editDailyNote(DateTime day, String current) async {
    setState(() => _pickedDay = day.day);
    await showDialog<void>(
      context: context,
      builder: (_) => _NoteDialog(
        title: '${monthDayLabel(day)} · 日签',
        initial: current,
        hint: '写一句日签',
        maxLines: 1,
        onSave: (text) => widget.controller.setDailyNote(day, text),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final theme = Theme.of(context);
        final muted = AppSurface.muted(theme);
        final now = DateTime.now();
        final today = dayOf(now);
        final currentMonth = DateTime(today.year, today.month);
        final data = buildIndexMonth(
          book: controller.logBook,
          tasks: controller.tasks,
          month: _month,
          now: now,
        );
        final last = DateTime(_month.year, _month.month + 1, 0).day;
        final plans = <int, List<PlanEntry>>{};
        final records = <int, List<PlanEntry>>{};
        final unfinishedDays = <int>{};
        for (var day = 1; day <= last; day++) {
          final date = DateTime(_month.year, _month.month, day);
          if (date.isAfter(today)) break;
          final entries = controller.planEntriesFor(date);
          if (entries.isNotEmpty) plans[day] = entries;
          final recorded = controller.planEntriesFor(date, dailyRecord: true);
          if (recorded.isNotEmpty) records[day] = recorded;
          if (controller.dayHistory?.forDay(date)?.isNotEmpty ?? false) {
            unfinishedDays.add(day);
          }
        }
        final activity = {
          ...plans.keys,
          ...records.keys,
          ...unfinishedDays,
          ...data.noteDots,
          ...data.segmentBands.keys,
          ...data.completedByDay.keys,
        };
        final selectedDay = _month.isAfter(currentMonth)
            ? null
            : _pickedDay ??
                  (_month == currentMonth
                      ? today.day
                      : activity.fold<int?>(null, (latest, day) {
                              return latest == null || day > latest
                                  ? day
                                  : latest;
                            }) ??
                            last);
        final note = controller.logBook.monthNoteOf(_month.year, _month.month);
        final palette = AppColors.preset.bandsFor(theme.brightness);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_month.year} 年 ${_month.month} 月',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (_month != currentMonth)
                    IconButton(
                      tooltip: '返回本月',
                      onPressed: () => _showMonth(currentMonth),
                      icon: const Icon(Icons.today_outlined),
                    ),
                  IconButton(
                    key: const ValueKey('index-prev'),
                    tooltip: '上个月',
                    onPressed: () =>
                        _showMonth(DateTime(_month.year, _month.month - 1)),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    key: const ValueKey('index-next'),
                    tooltip: '下个月',
                    onPressed: () =>
                        _showMonth(DateTime(_month.year, _month.month + 1)),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              _card(
                theme,
                InkWell(
                  onTap: _editMonthNote,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '月记',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: muted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                note?.text ?? '写一句月记',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: note == null ? muted : null,
                                  fontWeight: note == null
                                      ? null
                                      : FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.edit_outlined, size: 18, color: muted),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  for (final summary in [
                    '编排 ${plans.length} 天',
                    '日签 ${data.noteDays} 天',
                    '记录 ${data.segmentCount} 段',
                    '完成 ${data.completedCount} 件',
                  ])
                    Text(
                      summary,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _card(
                theme,
                Padding(
                  padding: const EdgeInsets.fromLTRB(5, 9, 5, 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          for (final label in [
                            '一',
                            '二',
                            '三',
                            '四',
                            '五',
                            '六',
                            '日',
                          ])
                            Expanded(
                              child: Text(
                                label,
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      for (
                        var start = 2 - _month.weekday;
                        start <= last;
                        start += 7
                      )
                        Row(
                          children: [
                            for (var day = start; day < start + 7; day++)
                              Expanded(
                                child: day < 1 || day > last
                                    ? const SizedBox.shrink()
                                    : _dayCell(
                                        theme,
                                        DateTime(
                                          _month.year,
                                          _month.month,
                                          day,
                                        ),
                                        today: today,
                                        selected: day == selectedDay,
                                        hasPlan: plans.containsKey(day),
                                        hasNote: data.noteDots.contains(day),
                                        hasCompleted: data.completedByDay
                                            .containsKey(day),
                                        band: _band(
                                          data.segmentBands[day],
                                          palette,
                                        ),
                                      ),
                              ),
                          ],
                        ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 15,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          _legend(theme, _planMark(theme), '编排'),
                          _legend(theme, _noteMark(theme), '日签'),
                          _legend(theme, _completedMark(theme), '完成'),
                          _legend(theme, _segmentMark(muted), '记录段'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 13),
              if (selectedDay != null)
                _dailyReview(
                  context,
                  day: DateTime(_month.year, _month.month, selectedDay),
                  now: now,
                  plan: plans[selectedDay] ?? const [],
                  records: records[selectedDay] ?? const [],
                  band: _band(data.segmentBands[selectedDay], palette),
                )
              else
                Text(
                  '这个月还没开始',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
            ],
          ),
        );
      },
    );
  }

  Color? _band(int? index, List<Color> palette) =>
      index == null ? null : palette[index % palette.length];

  Widget _card(ThemeData theme, Widget child) => Material(
    color: AppSurface.card(theme),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: AppSurface.edge(theme)),
      borderRadius: BorderRadius.circular(18),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  Widget _dayCell(
    ThemeData theme,
    DateTime day, {
    required DateTime today,
    required bool selected,
    required bool hasPlan,
    required bool hasNote,
    required bool hasCompleted,
    required Color? band,
  }) {
    final future = day.isAfter(today);
    final isToday = day == today;
    final muted = AppSurface.muted(theme);
    final onTap = future ? null : () => setState(() => _pickedDay = day.day);
    return Semantics(
      key: ValueKey('index-day-${day.year}-${day.month}-${day.day}'),
      button: true,
      enabled: !future,
      selected: selected,
      label: [
        dayTitle(day, now: today),
        if (hasPlan) '有编排',
        if (hasNote) '有日签',
        if (hasCompleted) '有完成事项',
        if (band != null) '有记录段',
      ].join('，'),
      onTap: onTap,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 1),
        child: Ink(
          decoration: BoxDecoration(
            color: selected ? AppSurface.tint(theme) : null,
            borderRadius: BorderRadius.circular(10),
            border: isToday
                ? Border.all(color: AppColors.accent.withValues(alpha: 0.55))
                : null,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 3, 0, 5),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${day.day}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: future ? muted.withValues(alpha: 0.4) : null,
                          fontWeight: selected || isToday
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                      const SizedBox(height: 2),
                      SizedBox(
                        height: 12,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (hasPlan) _planMark(theme),
                            if (hasNote)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: _noteMark(theme),
                              ),
                            if (hasCompleted) _completedMark(theme),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (band != null)
                  Positioned(
                    bottom: 2,
                    left: 6,
                    right: 6,
                    child: _segmentMark(band),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _planMark(ThemeData theme) => Icon(
    Icons.short_text,
    size: 11,
    color: theme.colorScheme.onSurfaceVariant,
  );

  Widget _noteMark(ThemeData theme) =>
      Icon(Icons.circle, size: 5, color: AppColors.accent);

  Widget _completedMark(ThemeData theme) =>
      Icon(Icons.check, size: 11, color: theme.colorScheme.onSurfaceVariant);

  Widget _segmentMark(Color color) => Container(
    width: 12,
    height: 3,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(2),
    ),
  );

  Widget _legend(ThemeData theme, Widget mark, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(width: 14, child: Center(child: mark)),
      const SizedBox(width: 3),
      Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: AppSurface.muted(theme),
        ),
      ),
    ],
  );

  Widget _dailyReview(
    BuildContext context, {
    required DateTime day,
    required DateTime now,
    required List<PlanEntry> plan,
    required List<PlanEntry> records,
    required Color? band,
  }) {
    final theme = Theme.of(context);
    final controller = widget.controller;
    final detail = buildDayDetail(
      book: controller.logBook,
      tasks: controller.tasks,
      day: day,
      now: now,
      todayView: controller.todayView,
    );
    final hasUnfinishedHistory =
        controller.dayHistory?.forDay(day)?.isNotEmpty ?? false;
    final canLocate =
        detail.note.isNotEmpty ||
        detail.segments.isNotEmpty ||
        detail.completed.isNotEmpty ||
        hasUnfinishedHistory;
    return _card(
      theme,
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  dayTitle(day, now: now),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (canLocate)
                  TextButton(
                    onPressed: () => widget.onLocateInHome(day),
                    child: const Text('在首页定位'),
                  ),
              ],
            ),
            _dailyNoteRow(theme, day, detail.note),
            if (detail.segments.isNotEmpty)
              _section(theme, '段记录', [
                for (final segment in detail.segments)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: band ?? AppSurface.edge(theme),
                            width: 3,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              segmentRange(segment),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: AppSurface.muted(theme),
                              ),
                            ),
                            if (segment.text.trim().isNotEmpty)
                              Text(
                                segment.text.trim(),
                                style: theme.textTheme.bodyMedium,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ]),
            if (records.isNotEmpty)
              _section(theme, '每日记录', [
                for (final entry in records)
                  _entry(theme, entry.timeText ?? '—', entry.title),
              ]),
            if (plan.isNotEmpty)
              _section(theme, '每日编排', [
                for (final entry in plan)
                  _entry(theme, entry.timeText ?? '—', entry.title),
              ]),
            if (detail.completed.isNotEmpty)
              _section(theme, '完成的事', [
                for (final task in detail.completed)
                  _entry(
                    theme,
                    fmtClock(context, task.completedAt!),
                    task.title,
                  ),
              ]),
          ],
        ),
      ),
    );
  }

  Widget _dailyNoteRow(ThemeData theme, DateTime day, String note) {
    final empty = note.isEmpty;
    final color = empty ? theme.colorScheme.primary : AppSurface.muted(theme);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _editDailyNote(day, note),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              if (!empty) ...[
                Text(
                  '日签',
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  empty ? '添加日签' : note,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: empty ? color : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                empty ? Icons.add : Icons.edit_outlined,
                size: 18,
                color: color,
                semanticLabel: empty ? null : '编辑日签',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(ThemeData theme, String title, List<Widget> children) =>
      Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            ...children,
          ],
        ),
      );

  Widget _entry(ThemeData theme, String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 46),
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppSurface.muted(theme),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
      ],
    ),
  );
}

class _NoteDialog extends StatefulWidget {
  final String title;
  final String initial;
  final String hint;
  final int maxLines;
  final Future<void> Function(String text) onSave;

  const _NoteDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.maxLines,
    required this.onSave,
  });

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_ctrl.text.trim());
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '保存失败，请重试';
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _ctrl,
          autofocus: true,
          minLines: 1,
          maxLines: widget.maxLines,
          readOnly: _saving,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            hintText: widget.hint,
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}
