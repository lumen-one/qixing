import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../../application/today_view.dart' show dayMark;
import '../../domain/logbook.dart';
import '../app_controller.dart';
import '../theme.dart';
import '../widgets/inline_note.dart';
import '../app_format.dart';

/// App 首页（`docs/panels/app-home.md`『首页』）：顶栏 + 本月卡 + 一条时间轴。
///
/// 平的条目表由 [buildTimeline] 算好，这里只渲染与三件交互：
/// - 点本月目标卡 / 往月分隔卡 → 那个月的月度回顾；
/// - 点今天卡那一行 / 日行 / 段内日签行 → 当天详情；段卡只展开与收起；
/// - 点齿轮 → 设置。
///
/// 首页只有一种彩色（强调色），四色轮只出现在月度回顾的月历上——理由见
/// `docs/decisions/2026-11-30-app-home-month-card.md`。
class AppHome extends StatefulWidget {
  final AppController controller;

  /// 月度回顾点某天后的"滚到那天"请求；首页消费一次就清空。
  final ValueNotifier<DateTime?> scrollRequest;

  final ValueChanged<DateTime> onOpenDetail;
  final ValueChanged<DateTime> onOpenIndex;
  final VoidCallback onOpenSettings;

  const AppHome({
    super.key,
    required this.controller,
    required this.scrollRequest,
    required this.onOpenDetail,
    required this.onOpenIndex,
    required this.onOpenSettings,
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
    // 只登记回调不会把帧排上（`pump`/下一帧都可能永远不来），显式要一帧。
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToDay(day);
    });
  }

  GlobalKey _key(String id) => _keys.putIfAbsent(id, () => GlobalKey());

  String _itemKey(TimelineItem item) => switch (item) {
        TimelineMonthCard c => 'month-${c.month.year}-${c.month.month}',
        TimelineMonthDivider d => 'div-${d.month.year}-${d.month.month}',
        TimelineDay d => 'day-${dayMark(d.day)}',
        TimelineSegment s =>
          'seg-${dayMark(s.segment.start)}-${dayMark(s.segment.end)}',
      };

  String _segmentNoteKey(TimelineSegment s, DateTime day) =>
      '${_itemKey(s)}-${dayMark(day)}';

  void _scrollToDay(DateTime day) {
    final timeline = _timeline;
    if (timeline == null) return;

    // 今天永远滚本月卡（即使某一段覆盖今天）。
    final card = timeline.items.whereType<TimelineMonthCard>().firstOrNull;
    if (card != null && isSameDay(day, card.today.day)) {
      _scrollToKey(_itemKey(card));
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
    // 只登记 post-frame 回调不会把帧排上（它会一直等下一帧），换了屏或刚展开段卡时
    // 这里可能正好没有别的动画在跑，所以显式要一帧。
    WidgetsBinding.instance.ensureVisualUpdate();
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

  // ------------------------------------------------------------------ 颜色

  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  Color _page(ThemeData t) => t.scaffoldBackgroundColor;

  Color _card(ThemeData t) => t.cardTheme.color ?? t.colorScheme.surface;

  /// 本月大卡：比页底浅一档，比卡片低一格（浅色下 55% 白叠在纸上）。
  Color _bigCard(ThemeData t) =>
      Color.alphaBlend(_card(t).withValues(alpha: 0.55), _page(t));

  /// 卡片描边：从卡片色往正文色压一点点，换主题、换明暗都跟着走。
  Color _edge(ThemeData t) =>
      Color.alphaBlend(t.colorScheme.onSurface.withValues(alpha: 0.08), _card(t));

  /// 发丝线与竖轴。比描边淡，压在页底上。
  Color _hair(ThemeData t) => t.colorScheme.onSurface
      .withValues(alpha: _dark ? 0.16 : 0.11);

  Color _muted(ThemeData t) => t.colorScheme.onSurfaceVariant;

  List<BoxShadow>? _cardShadow() => _dark
      ? null
      : const [
          BoxShadow(
            color: Color(0x0D46321E),
            blurRadius: 6,
            offset: Offset(0, 1),
          ),
        ];

  List<BoxShadow>? _bigShadow() => _dark
      ? null
      : const [
          BoxShadow(
            color: Color(0x1246321E),
            blurRadius: 24,
            offset: Offset(0, 6),
          ),
        ];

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
        final card = timeline.items.whereType<TimelineMonthCard>().firstOrNull;
        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(theme),
              Expanded(
                child: SingleChildScrollView(
                  key: const PageStorageKey('app-home'),
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (card != null) _monthCard(theme, card),
                      if (timeline.hasEntries) ...[
                        _activityHeader(theme),
                        _timelineList(theme, timeline.items),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------------ 顶栏

  Widget _header(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '启行',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              tooltip: '设置',
              onPressed: widget.onOpenSettings,
              padding: EdgeInsets.zero,
              iconSize: 24,
              color: theme.colorScheme.onSurface,
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ 本月卡

  Widget _monthCard(ThemeData theme, TimelineMonthCard item) {
    return Container(
      key: _key(_itemKey(item)),
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _bigCard(theme),
        borderRadius: BorderRadius.circular(26),
        // 暗色下大卡只比页底亮一点，描一道很淡的边才看得出是一张卡。
        border: _dark ? Border.all(color: _edge(theme)) : null,
        boxShadow: _bigShadow(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(
              '${item.month.month} 月',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _goalCard(theme, item),
          const SizedBox(height: 12),
          _todayCard(theme, item.today),
        ],
      ),
    );
  }

  Widget _goalCard(ThemeData theme, TimelineMonthCard item) {
    final accent = AppColors.accent;
    final muted = _muted(theme);
    final written = item.goal.isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: _card(theme),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _edge(theme)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onOpenIndex(item.month),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.month.month} 月目标',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(fontSize: 12, color: muted),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('剩',
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(fontSize: 14, color: muted)),
                    const SizedBox(width: 4),
                    Text(
                      '${item.daysLeft}',
                      style: TextStyle(
                        fontSize: 36,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '天',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  written ? item.goal : '写一句这个月要做成的事',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: written ? theme.colorScheme.onSurface : muted,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 28,
                  child: Row(
                    children: [
                      Expanded(child: _progressBar(theme, item.elapsed)),
                      const SizedBox(width: 12),
                      Text(
                        '月度回顾',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 16, color: muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _progressBar(ThemeData theme, double value) {
    final v = value.clamp(0.0, 1.0);
    return SizedBox(
      height: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(color: _hair(theme).withValues(alpha: 0.5)),
            ),
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: v,
                  heightFactor: 1,
                  child: ColoredBox(color: AppColors.accent),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _todayCard(ThemeData theme, TimelineToday today) {
    final muted = _muted(theme);
    final accent = AppColors.accent;
    final total = today.completed + today.remaining;
    final strong = theme.colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(accent.withValues(alpha: _dark ? 0.08 : 0.09),
            _card(theme)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '今天 · ${monthDayLabel(today.day)} ${weekdayLabel(today.day)}',
            style: theme.textTheme.bodySmall
                ?.copyWith(fontSize: 12, color: muted),
          ),
          const SizedBox(height: 6),
          InlineNote(
            initial: today.note,
            placeholder: '今天一句话…',
            maxLines: 3,
            style: TextStyle(
              fontSize: 17,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: strong,
            ),
            onSave: (text) => _c.setDailyNote(today.day, text),
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: _hair(theme).withValues(alpha: 0.7)),
          const SizedBox(height: 8),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => widget.onOpenDetail(today.day),
            child: SizedBox(
              height: 28,
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: '完成 '),
                          TextSpan(
                            text: '${today.completed}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const TextSpan(text: ' 件 · 还剩 '),
                          TextSpan(
                            text: '${today.remaining}',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                          const TextSpan(text: ' 件'),
                        ],
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: strong),
                ],
              ),
            ),
          ),
          if (total > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                for (var i = 0; i < total; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: i < today.completed
                            ? accent
                            : accent.withValues(alpha: _dark ? 0.22 : 0.18),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // -------------------------------------------------------------- 近期活动

  Widget _activityHeader(ThemeData theme) {
    final muted = _muted(theme);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        children: [
          Text(
            '近期活动',
            style: theme.textTheme.titleLarge?.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          _legend(theme, '有记录', AppColors.accent, 3),
          const SizedBox(width: 14),
          _legend(theme, '无记录', muted.withValues(alpha: 0.55), 2),
        ],
      ),
    );
  }

  Widget _legend(ThemeData theme, String label, Color color, double width) {
    return Row(
      children: [
        SizedBox(
          width: 10,
          height: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: width),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.bodySmall
              ?.copyWith(fontSize: 12, color: _muted(theme)),
        ),
      ],
    );
  }

  /// 竖轴 + 圆点 + 卡片。竖线画在条目后面，月份分隔用页底色盖住它。
  Widget _timelineList(ThemeData theme, List<TimelineItem> items) {
    final entries =
        items.where((i) => i is! TimelineMonthCard).toList(growable: false);
    return Stack(
      children: [
        Positioned(
          left: 30,
          top: 20,
          bottom: 20,
          width: 2,
          child: ColoredBox(color: _hair(theme).withValues(alpha: 0.55)),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in entries) _timelineItem(theme, item),
          ],
        ),
      ],
    );
  }

  Widget _timelineItem(ThemeData theme, TimelineItem item) => switch (item) {
        TimelineSegment s => _segmentItem(theme, s),
        TimelineDay d => _dayItem(theme, d),
        TimelineMonthDivider m => _monthDivider(theme, m),
        TimelineMonthCard c => _monthCard(theme, c),
      };

  /// 条目左侧的 64dp 槽位：只在上下留出圆点该在的位置，其余交给竖线透出来。
  Widget _gutter(ThemeData theme, {required bool hasRecord, double top = 20}) {
    return SizedBox(
      width: 64,
      child: Padding(
        padding: EdgeInsets.only(left: 24, top: top),
        child: SizedBox(
          width: 14,
          height: 14,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _page(theme),
              border: Border.all(
                color: hasRecord
                    ? AppColors.accent
                    : _muted(theme).withValues(alpha: 0.55),
                width: hasRecord ? 3 : 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _segmentItem(ThemeData theme, TimelineSegment item) {
    final muted = _muted(theme);
    final key = _itemKey(item);
    final expanded = _expanded.contains(key);
    final hasNotes = item.hasNotes;

    void toggle() {
      if (!hasNotes) return;
      setState(() {
        if (expanded) {
          _expanded.remove(key);
        } else {
          _expanded.add(key);
        }
      });
    }

    final head = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  segmentRange(item.segment),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (item.segment.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      item.segment.text.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        height: 1.4,
                        color: muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                if (hasNotes)
                  Text(
                    '共 ${item.count} 条',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontSize: 12, color: muted),
                  ),
                if (hasNotes)
                  Icon(expanded ? Icons.expand_less : Icons.expand_more,
                      size: 18, color: muted),
              ],
            ),
          ),
        ],
      ),
    );

    final card = hasNotes
        ? Container(
            decoration: BoxDecoration(
              color: _card(theme),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _edge(theme)),
              boxShadow: _cardShadow(),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Material(
                    color: Colors.transparent,
                    child: InkWell(onTap: toggle, child: head),
                  ),
                  if (expanded)
                    for (final note in item.notes)
                      _segmentNote(theme, item, note, muted),
                ],
              ),
            ),
          )
        : CustomPaint(
            painter: _DashedBorderPainter(
              color: _hair(theme),
              radius: 18,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: head),
                Padding(
                  padding: const EdgeInsets.only(top: 16, right: 16),
                  child: Text(
                    '暂无记录',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(fontSize: 12, color: muted),
                  ),
                ),
              ],
            ),
          );

    return Padding(
      key: _key(key),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gutter(theme, hasRecord: hasNotes),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: card,
            ),
          ),
        ],
      ),
    );
  }

  /// 段内的一天：小方点 + 日期与完成数 + 一句正文（如果有）。
  Widget _segmentNote(
    ThemeData theme,
    TimelineSegment item,
    SegmentNote note,
    Color muted,
  ) {
    return InkWell(
      key: _key(_segmentNoteKey(item, note.day)),
      onTap: () => widget.onOpenDetail(note.day),
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: _hair(theme), width: 1)),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _dayLine(note.day, note.completed),
                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
                  ),
                  if (note.text.trim().isNotEmpty)
                    Text(
                      note.text.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(fontSize: 14, color: muted),
                    ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: muted),
          ],
        ),
      ),
    );
  }

  Widget _dayItem(ThemeData theme, TimelineDay item) {
    final muted = _muted(theme);
    return Padding(
      key: _key(_itemKey(item)),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gutter(theme, hasRecord: item.note.isNotEmpty, top: 17),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  color: _card(theme),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _edge(theme)),
                  boxShadow: _cardShadow(),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => widget.onOpenDetail(item.day),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  _dayLine(item.day, item.completed),
                                  style: theme.textTheme.bodyMedium
                                      ?.copyWith(fontSize: 15),
                                ),
                                if (item.note.isNotEmpty)
                                  Text(
                                    item.note,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(
                                            fontSize: 14, color: muted),
                                  ),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, size: 18, color: muted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// `11 月 26 日 周四 · 完成 1 件`；没有完成件时只留日期。
  static String _dayLine(DateTime day, int completed) {
    final label = '${monthDayLabel(day)} ${weekdayLabel(day)}';
    return completed > 0 ? '$label · 完成 $completed 件' : label;
  }

  // ------------------------------------------------------------------ 往月

  Widget _monthDivider(ThemeData theme, TimelineMonthDivider item) {
    final muted = _muted(theme);
    return Padding(
      key: _key(_itemKey(item)),
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        // 铺页底色：把竖线在这一段挡住，读起来像翻到上一章。
        color: _page(theme),
        child: InkWell(
          onTap: () => widget.onOpenIndex(item.month),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 0, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      monthLabel(item.month),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(height: 1, color: _hair(theme)),
                    ),
                  ],
                ),
                if (item.goal.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12, right: 14),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      decoration: BoxDecoration(
                        color: _card(theme),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _edge(theme)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.month.month} 月目标',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 12, color: muted),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.goal,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (item.hasFacts) ...[
                            const SizedBox(width: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${item.segmentCount} 段 · '
                                '${item.completedCount} 件',
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(fontSize: 12, color: muted),
                              ),
                            ),
                          ],
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right, size: 18, color: muted),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 虚线圆角框：段内一条记录都没有时，段卡本身画成这样（`app-home.md`『首页』）。
class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;

  const _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(radius),
      ));
    for (final metric in path.computeMetrics()) {
      var at = 0.0;
      while (at < metric.length) {
        final end = (at + 5).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(at, end), paint);
        at = end + 4;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}
