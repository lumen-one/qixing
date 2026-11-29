import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../../application/today_view.dart' show dayMark;
import '../../domain/logbook.dart';
import '../app_controller.dart';
import '../theme.dart';
import '../widgets/inline_note.dart';
import '../app_format.dart';

/// App 首页：**时间流**（`docs/panels/app-home.md`『首页』）。
///
/// 平的条目表由 [buildTimeline] 算好，这里只渲染与两件交互：
/// - 点月节头 → 索引页那个月；
/// - 点日行 / 今天摘要 → 当天详情；段卡只展开/收起，段内日签行点进当天详情
///   （不点开的话，落在段里的历史日签就没有编辑入口）。
class AppHome extends StatefulWidget {
  final AppController controller;

  /// 索引页点某天后的"滚到那天"请求；首页消费一次就清空。
  final ValueNotifier<DateTime?> scrollRequest;

  final ValueChanged<DateTime> onOpenDetail;
  final ValueChanged<DateTime> onOpenIndex;

  const AppHome({
    super.key,
    required this.controller,
    required this.scrollRequest,
    required this.onOpenDetail,
    required this.onOpenIndex,
  });

  @override
  State<AppHome> createState() => _AppHomeState();
}

class _AppHomeState extends State<AppHome> {
  final ScrollController _scroll = ScrollController();
  final Set<String> _expanded = {};
  final Map<String, GlobalKey> _keys = {};

  Timeline? _timeline;

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    widget.scrollRequest.addListener(_onScrollRequest);
  }

  @override
  void didUpdateWidget(covariant AppHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollRequest != widget.scrollRequest) {
      oldWidget.scrollRequest.removeListener(_onScrollRequest);
      widget.scrollRequest.addListener(_onScrollRequest);
    }
  }

  @override
  void dispose() {
    widget.scrollRequest.removeListener(_onScrollRequest);
    _scroll.dispose();
    super.dispose();
  }

  void _onScrollRequest() {
    final day = widget.scrollRequest.value;
    if (day == null) return;
    widget.scrollRequest.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToDay(day);
    });
  }

  GlobalKey _key(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  String _itemKey(TimelineItem item) => switch (item) {
        TimelineMonthHeader h => 'month-${h.month.year}-${h.month.month}',
        TimelineToday _ => 'today',
        TimelineDay d => 'day-${dayMark(d.day)}',
        TimelineSegment s =>
          'seg-${dayMark(s.segment.start)}-${dayMark(s.segment.end)}',
      };

  String _segmentNoteKey(TimelineSegment s, DateTime day) =>
      '${_itemKey(s)}-${dayMark(day)}';

  void _scrollToDay(DateTime day) {
    final timeline = _timeline;
    if (timeline == null) return;

    // 今天永远滚今天块（即使某一段覆盖今天）。
    final todayItem = timeline.items.whereType<TimelineToday>().firstOrNull;
    if (todayItem != null && isSameDay(day, todayItem.day)) {
      _scrollToKey(_itemKey(todayItem));
      return;
    }

    // 那天的日行（段外日签、段内完成件都会出行）优先于段卡。
    final row = timeline.items
        .whereType<TimelineDay>()
        .where((r) => isSameDay(r.day, day))
        .firstOrNull;
    if (row != null) {
      _scrollToKey(_itemKey(row));
      return;
    }

    final segment = timeline.segmentCovering(day);
    if (segment != null) {
      final segKey = _itemKey(segment);
      final hasNote = segment.notes.any((n) => isSameDay(n.day, day));
      if (hasNote && !_expanded.contains(segKey)) {
        setState(() => _expanded.add(segKey));
      }
      _scrollToKey(hasNote ? _segmentNoteKey(segment, day) : segKey);
      return;
    }

    final nearest = timeline.nearestOnOrBefore(day);
    if (nearest != null) _scrollToKey(_itemKey(nearest));
  }

  void _scrollToKey(String key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _keys[key]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: 0.12,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final theme = Theme.of(context);
        final timeline = buildTimeline(
          book: _c.logBook,
          tasks: _c.tasks,
          now: DateTime.now(),
          todayRemaining: _c.todayView.count,
        );
        _timeline = timeline;
        return SingleChildScrollView(
          key: const PageStorageKey('app-home'),
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 4, bottom: 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in timeline.items)
                _buildItem(context, theme, item),
            ],
          ),
        );
      },
    );
  }

  Widget _buildItem(BuildContext context, ThemeData theme, TimelineItem item) =>
      switch (item) {
        TimelineMonthHeader h => _monthHeader(theme, h),
        TimelineToday t => _todayBlock(theme, t),
        TimelineDay d => _dayRow(theme, d),
        TimelineSegment s => _segmentCard(theme, s),
      };

  // ------------------------------------------------------------------ 月节头

  Widget _monthHeader(ThemeData theme, TimelineMonthHeader item) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      key: _key(_itemKey(item)),
      padding: const EdgeInsets.fromLTRB(18, 22, 8, 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(2),
        onTap: () => widget.onOpenIndex(item.month),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '${monthLabel(item.month)} · ${item.noteDays} 天',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: muted,
                  ),
                ),
                const Spacer(),
                Icon(Icons.chevron_right, size: 16, color: muted),
              ],
            ),
            if (item.monthNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 12),
                child: Text(
                  item.monthNote!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: muted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 今天块

  Widget _todayBlock(ThemeData theme, TimelineToday item) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      key: _key(_itemKey(item)),
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: dark ? 0.10 : 0.05),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '今天 · ${monthDayLabel(item.day)} ${weekdayLabel(item.day)}',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 11,
              color: muted,
            ),
          ),
          const SizedBox(height: 2),
          InlineNote(
            initial: item.note,
            placeholder: '今天一句话…',
            onSave: (text) => _c.setDailyNote(item.day, text),
          ),
          const SizedBox(height: 2),
          InkWell(
            borderRadius: BorderRadius.circular(2),
            onTap: () => widget.onOpenDetail(item.day),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Text(
                    '今天完成 ${item.completed} 件 · 还剩 ${item.remaining} 件',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 11,
                      color: muted,
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.chevron_right, size: 16, color: muted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------- 日行

  Widget _dayRow(ThemeData theme, TimelineDay item) {
    final muted = theme.colorScheme.onSurfaceVariant;
    return InkWell(
      key: _key(_itemKey(item)),
      onTap: () => widget.onOpenDetail(item.day),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${monthDayLabel(item.day)} · ${weekdayLabel(item.day)}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: muted,
              ),
            ),
            if (item.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  item.note,
                  style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  if (item.completed > 0)
                    Text(
                      '完成 ${item.completed} 件',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: muted,
                      ),
                    ),
                  const Spacer(),
                  Text(
                    '›',
                    style: TextStyle(fontSize: 14, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 段卡

  Widget _segmentCard(ThemeData theme, TimelineSegment item) {
    final muted = theme.colorScheme.onSurfaceVariant;
    final band = _band(theme, item.colorIndex);
    final key = _itemKey(item);
    final expanded = _expanded.contains(key);

    void toggle() {
      setState(() {
        if (expanded) {
          _expanded.remove(key);
        } else {
          _expanded.add(key);
        }
      });
    }

    return Padding(
      key: _key(key),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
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
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(2),
                    onTap: item.notes.isEmpty ? null : toggle,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              segmentRange(item.segment),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${item.count} 条',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                            if (item.ongoing) ...[
                              const SizedBox(width: 8),
                              Text(
                                '进行中',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                            const Spacer(),
                            if (item.notes.isNotEmpty)
                              Text(
                                expanded ? '收起' : '展开',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.primary,
                                ),
                              ),
                          ],
                        ),
                        if (item.segment.text.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              item.segment.text,
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (expanded)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Column(
                        children: [
                          for (final note in item.notes)
                            _segmentNote(theme, item, note, band, muted),
                        ],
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

  /// 段内展开的日签行：缩进一级、左侧一条淡色竖线。
  ///
  /// 规格原写"不做点击"，但那样落在段里的历史日签在 App 里就改不了（首页不
  /// 单独出行、记录页本期收回只读）。这里让它和日行一样点进当天详情——它本来就
  /// 是一天，不是段卡的第二个动作。
  Widget _segmentNote(
    ThemeData theme,
    TimelineSegment item,
    DailyNote note,
    Color band,
    Color muted,
  ) {
    return InkWell(
      key: _key(_segmentNoteKey(item, note.day)),
      onTap: () => widget.onOpenDetail(note.day),
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 1,
                color: band.withValues(alpha: 0.35),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${note.day.month}-${note.day.day.toString().padLeft(2, '0')}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: muted,
                      ),
                    ),
                    Text(
                      note.text,
                      style:
                          theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 工具

  Color _band(ThemeData theme, int index) {
    final bands = AppColors.preset.bandsFor(theme.brightness);
    return bands[index % bands.length];
  }
}
