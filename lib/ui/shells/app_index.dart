import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../app_controller.dart';
import '../theme.dart';
import 'app_format.dart';

/// 索引页（`docs/panels/app-home.md`『索引页』）。
///
/// 全宽月历：段外日签一颗小实心点，记录段在格子下缘画一条细色带（与记录页
/// 同一套四色、按全册段序），今天淡圈。点某天 → 回首页滚到那天；空月整月灰着、
/// 点不动。月历下面留空。
class AppIndex extends StatefulWidget {
  final AppController controller;
  /// 从哪个月份节头进来就落哪个月；null = 最近一个有内容的月份（目前只有节头一个入口，
  /// 这个兜底是给以后别的入口留的）。
  final DateTime? initialMonth;
  final ValueChanged<DateTime> onPickDay;

  const AppIndex({
    super.key,
    required this.controller,
    required this.initialMonth,
    required this.onPickDay,
  });

  @override
  State<AppIndex> createState() => _AppIndexState();
}

class _AppIndexState extends State<AppIndex> {
  late DateTime _month = _startMonth();

  DateTime _startMonth() {
    final initial = widget.initialMonth;
    if (initial != null) return DateTime(initial.year, initial.month);
    final now = DateTime.now();
    for (var i = 0; i < 120; i++) {
      final month = DateTime(now.year, now.month - i);
      final data = buildIndexMonth(
        book: widget.controller.logBook,
        month: month,
        now: now,
      );
      if (data.hasContent) return month;
    }
    return DateTime(now.year, now.month);
  }

  @override
  void didUpdateWidget(covariant AppIndex oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialMonth != widget.initialMonth) {
      _month = _startMonth();
    }
  }

  void _shift(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
    });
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
          month: _month,
          now: now,
        );
        final bands = AppColors.preset.bandsFor(theme.brightness);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    '${monthLabel(_month)} · ${data.noteDays} 天',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: muted,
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
              const SizedBox(height: 4),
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
      key: ValueKey(
          'index-day-${date.year}-${date.month}-${date.day}'),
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
