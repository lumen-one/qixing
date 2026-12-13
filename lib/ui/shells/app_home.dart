import 'package:flutter/material.dart';

import '../../application/timeline.dart';
import '../../application/today_view.dart' show dayMark;
import '../../domain/logbook.dart';
import '../app_controller.dart';
import '../app_surface.dart';
import '../motion.dart';
import '../theme.dart';
import '../widgets/inline_note.dart';
import '../app_format.dart';

/// App 首页（`docs/panels/app-home.md`『首页』）：顶栏 + 本月卡 + 一条时间轴。
///
/// 平的条目表由 [buildTimeline] 算好，这里只渲染与三件交互：
/// - 点本月月记卡 / 往月分隔卡 → 那个月的月度回顾；
/// - 点今天卡那一行 / 日行 / 段内日签行 → 当天详情；段卡只展开与收起；
/// - 点齿轮 → 设置。
///
/// 首页只有一种彩色（强调色），四色轮只出现在月度回顾的月历上——理由见
/// `docs/decisions/2026-11-30-app-home-month-card.md`。
class AppHome extends StatefulWidget {
  final AppController controller;

  /// 月度回顾「在首页定位」发出的请求；首页消费一次就清空。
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

class _AppHomeState extends State<AppHome> with TickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();
  final Set<String> _expanded = {};

  /// 由"回首页定位"触发的展开：那一次不做过渡，否则 `ensureVisible` 量的是展开前的位置。
  final Set<String> _instant = {};
  final Map<String, GlobalKey> _keys = {};

  /// 首帧入场与定位闪烁。前者只在 initState 播一次，后者由滚到某天触发。
  late final AnimationController _introCtrl;
  late final AnimationController _flash;

  /// 被闪烁的那张卡的 `_itemKey`；播完清空。
  String? _flashKey;

  /// 参与首帧错峰的项数（本月卡算第 0 项）。再往下本来就落在首屏之外。
  static const int _introSpan = 6;

  Timeline? _timeline;

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    widget.scrollRequest.addListener(_onScrollRequest);
    _introCtrl = AnimationController(vsync: this, value: 1);
    _flash = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && _flashKey != null && mounted) {
          setState(() => _flashKey = null);
        }
      });
    final total = _introTotal;
    if (total > Duration.zero) {
      _introCtrl.duration = total;
      _introCtrl.value = 0;
      _introCtrl.forward();
    }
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
    _introCtrl.dispose();
    _flash.dispose();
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

    // 有当天的行就优先定位到行，其次才是覆盖它的段卡。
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
      final hasRow = segment.notes.any((n) => isSameDay(n.day, day));
      if (hasRow && !_expanded.contains(segKey)) {
        setState(() {
          _instant.add(segKey);
          _expanded.add(segKey);
        });
      }
      // 落在段内的行时闪烁仍打在段卡上：行在卡里，卡才是"你在这一段"。
      _scrollToKey(
        hasRow ? _segmentNoteKey(segment, day) : segKey,
        flash: segKey,
      );
      return;
    }

    final nearest = timeline.nearestOnOrBefore(day);
    if (nearest != null) _scrollToKey(_itemKey(nearest));
  }

  void _scrollToKey(String key, {String? flash}) {
    // 只登记 post-frame 回调不会把帧排上（它会一直等下一帧），换了屏或刚展开段卡时
    // 这里可能正好没有别的动画在跑，所以显式要一帧。
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 定位触发的展开已经在上一帧落位，后面的重建照常走过渡。
      if (_instant.isNotEmpty) {
        _instant.clear();
        setState(() {});
      }
      final ctx = _keys[key]?.currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        duration: Motion.enter,
        curve: Motion.standard,
        alignment: 0.12,
      );
      _flashAt(flash ?? key);
    });
  }

  // ------------------------------------------------------------------ 动效

  /// 首帧入场的总长：六项错峰走完，最后一项再走一次 [Motion.enter]。
  Duration get _introTotal => Motion.enter + Motion.stagger * _introSpan;

  /// 第 [index] 项的首帧入场：淡入并从下方 14dp 落位。
  ///
  /// 只有一条控制器，错峰靠 [Interval] 算：时间流一天一变，条目自己存动画状态就得在
  /// 插入 / 删除时对账，反而是 bug 来源。整段走完后开销归零。
  Widget _intro(int index, Widget child) {
    final total = _introTotal.inMilliseconds;
    if (total == 0) return child;
    final span = _introSpan == 0 ? 1 : _introSpan;
    final i = index.clamp(0, span);
    final step = Motion.stagger.inMilliseconds;
    final start = i * step / total;
    final end = ((i * step + Motion.enter.inMilliseconds) / total).clamp(0.0, 1.0);
    final curve = Interval(start, end, curve: Motion.standard);
    return AnimatedBuilder(
      animation: _introCtrl,
      builder: (context, inner) {
        final t = curve.transform(_introCtrl.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: inner),
        );
      },
      child: child,
    );
  }

  /// 件数条一格的点亮程度：入场 50% 之后开始，逐格亮起，格子多时步长自动压小。
  double _cellLit(int index, double step) {
    if (_introCtrl.value >= 1) return 1;
    final t = (_introCtrl.value - 0.5 - step * index) / 0.18;
    return Motion.standard.transform(t.clamp(0.0, 1.0));
  }

  /// 从月度回顾滚过来的那张卡浮一层强调色淡底，一秒多磨掉（与今日页日签定位同一套）。
  void _flashAt(String key) {
    setState(() => _flashKey = key);
    _flash.value = 1;
    _flash.animateTo(0, duration: Motion.flash, curve: Motion.decay);
  }

  /// 卡片外面套一层会淡出强调色淡底。这一层常驻：按需增删父级会把卡里的编辑态
  /// （今天那句话）连元素一起掀掉，闪完那一秒正好落在编辑中途。
  Widget _withFlash(String key, Widget card, {double radius = 18}) {
    return Stack(
      children: [
        card,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _flash,
              builder: (context, _) {
                if (_flashKey != key || _flash.value == 0) {
                  return const SizedBox.shrink();
                }
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color:
                        AppColors.accent.withValues(alpha: 0.10 * _flash.value),
                    borderRadius: BorderRadius.circular(radius),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ 颜色

  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final theme = Theme.of(context);
        final today = _c.todayView;
        final timeline = buildTimeline(
          book: _c.logBook,
          tasks: _c.tasks,
          now: today.day,
          todayRemaining: today.count,
          unfinishedDays: _c.dayHistory?.daysWithTasks ?? const [],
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
                      if (card != null) _intro(0, _monthCard(theme, card)),
                      if (timeline.hasEntries) ...[
                        _intro(1, _activityHeader(theme)),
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
    final key = _itemKey(item);
    final card = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppSurface.bigCard(theme),
        borderRadius: BorderRadius.circular(26),
        // 暗色下大卡只比页底亮一点，描一道很淡的边才看得出是一张卡。
        border: _dark ? Border.all(color: AppSurface.edge(theme)) : null,
        boxShadow: AppSurface.bigShadow(theme),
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
    return Padding(
      key: _key(key),
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
      child: _withFlash(key, card, radius: 26),
    );
  }

  Widget _goalCard(ThemeData theme, TimelineMonthCard item) {
    final accent = AppColors.accent;
    final muted = AppSurface.muted(theme);
    final written = item.goal.isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        color: AppSurface.card(theme),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppSurface.edge(theme)),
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
                  '${item.month.month} 月月记',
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
                  written ? item.goal : '写一句月记',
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
              child: ColoredBox(color: AppSurface.hair(theme).withValues(alpha: 0.5)),
            ),
            Positioned.fill(
              child: Align(
                alignment: Alignment.centerLeft,
                // 入场时从 0 走到当前值，之后数值变了也走过渡（跨月或改了天数）。
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: v),
                  duration: Motion.settle,
                  curve: Motion.standard,
                  builder: (context, w, _) => FractionallySizedBox(
                    widthFactor: w,
                    heightFactor: 1,
                    child: ColoredBox(color: AppColors.accent),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _todayCard(ThemeData theme, TimelineToday today) {
    final muted = AppSurface.muted(theme);
    final accent = AppColors.accent;
    final total = today.completed + today.remaining;
    final strong = theme.colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppSurface.tint(theme),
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
            placeholderStyle: TextStyle(
              color: muted.withValues(alpha: 0.72),
              fontWeight: FontWeight.w400,
            ),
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
          Container(height: 1, color: AppSurface.hair(theme).withValues(alpha: 0.7)),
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
            // 入场后半段逐格点亮：卡片先落位，完成的部分再一格一格亮起来。
            AnimatedBuilder(
              animation: _introCtrl,
              builder: (context, _) {
                final rest = accent.withValues(alpha: _dark ? 0.22 : 0.18);
                final step = (0.35 / total).clamp(0.0, 0.035);
                return Row(
                  children: [
                    for (var i = 0; i < total; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: i < today.completed
                                ? Color.lerp(rest, accent, _cellLit(i, step))
                                : rest,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  // -------------------------------------------------------------- 近期活动

  Widget _activityHeader(ThemeData theme) {
    final muted = AppSurface.muted(theme);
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
              ?.copyWith(fontSize: 12, color: AppSurface.muted(theme)),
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
          child: ColoredBox(color: AppSurface.hair(theme).withValues(alpha: 0.55)),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 本月卡与"近期活动"标题占了第 0、1 项，条目从第 2 项开始错峰。
            for (final (i, item) in entries.indexed)
              _intro(2 + i, _timelineItem(theme, item)),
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
              color: AppSurface.page(theme),
              border: Border.all(
                color: hasRecord
                    ? AppColors.accent
                    : AppSurface.muted(theme).withValues(alpha: 0.55),
                width: hasRecord ? 3 : 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _segmentItem(ThemeData theme, TimelineSegment item) {
    final muted = AppSurface.muted(theme);
    final dayCountStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w300,
      color: muted,
    );
    final key = _itemKey(item);
    final expanded = _expanded.contains(key);
    final hasRows = item.hasRows;
    final hasWords = item.hasWords;

    void toggle() {
      if (!hasRows) return;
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
                Text.rich(
                  TextSpan(
                    text: segmentRange(item.segment),
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        style: dayCountStyle,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: Text(
                            '共 ${item.segment.dayCount} 天',
                            // WidgetSpan 已按系统字号缩放整个内联组件。
                            textScaler: TextScaler.noScaling,
                            style: dayCountStyle,
                          ),
                        ),
                      ),
                    ],
                  ),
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
          if (hasRows)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8, top: 2),
              child: AnimatedRotation(
                turns: expanded ? 0.5 : 0,
                duration: Motion.quick,
                curve: Motion.standard,
                child: Icon(Icons.expand_more, size: 18, color: muted),
              ),
            ),
        ],
      ),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(onTap: hasRows ? toggle : null, child: head),
        _Collapsible(
          expanded: expanded,
          animate: !_instant.contains(key),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final note in item.notes)
                _segmentNote(theme, item, note, muted),
            ],
          ),
        ),
      ],
    );

    // 深浅只认"有没有写下来的字"：完成件不算字，所以只干完几件的段仍是虚线卡。
    final card = hasWords
        ? Container(
            decoration: BoxDecoration(
              color: AppSurface.card(theme),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppSurface.edge(theme)),
              boxShadow: AppSurface.cardShadow(theme),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(color: Colors.transparent, child: body),
          )
        : CustomPaint(
            painter: DashedBorderPainter(color: AppSurface.hair(theme), radius: 18),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Material(color: Colors.transparent, child: body),
            ),
          );

    return Padding(
      key: _key(key),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gutter(theme, hasRecord: hasWords),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: _withFlash(key, card),
            ),
          ),
        ],
      ),
    );
  }

  /// 段内的一天：小圆点 + 日期与完成数 + 一句正文（那天写过日签才有）。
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
          border: Border(top: BorderSide(color: AppSurface.hair(theme), width: 1)),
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
    final muted = AppSurface.muted(theme);
    // 日行同一条判据：写了日签才铺卡片色。
    final hasWords = item.note.isNotEmpty;
    final inner = Padding(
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
                  style: theme.textTheme.bodyMedium?.copyWith(fontSize: 15),
                ),
                if (hasWords)
                  Text(
                    item.note,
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
    );

    final card = hasWords
        ? Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              color: AppSurface.card(theme),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppSurface.edge(theme)),
              boxShadow: AppSurface.cardShadow(theme),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => widget.onOpenDetail(item.day),
                child: inner,
              ),
            ),
          )
        : CustomPaint(
            painter: DashedBorderPainter(color: AppSurface.hair(theme), radius: 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => widget.onOpenDetail(item.day),
                    child: inner,
                  ),
                ),
              ),
            ),
          );

    return Padding(
      key: _key(_itemKey(item)),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _gutter(theme, hasRecord: hasWords, top: 17),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 14),
              child: _withFlash(_itemKey(item), card),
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
    final muted = AppSurface.muted(theme);
    return Padding(
      key: _key(_itemKey(item)),
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        // 铺页底色：把竖线在这一段挡住，读起来像翻到上一章。
        color: AppSurface.page(theme),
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
                      child: Container(height: 1, color: AppSurface.hair(theme)),
                    ),
                  ],
                ),
                if (item.goal.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12, right: 14),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      decoration: BoxDecoration(
                        color: AppSurface.card(theme),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppSurface.edge(theme)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${item.month.month} 月月记',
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

/// 段卡里的行：展开时撑开并淡入；收起时先留着行、等高度收完再摘掉——直接换掉子件
/// 的话，收起看起来是"一块空白在缩"。
class _Collapsible extends StatefulWidget {
  final bool expanded;

  /// 定位跳转触发的展开不做过渡：`ensureVisible` 要量的是展开后的位置。
  final bool animate;

  final Widget child;

  const _Collapsible({
    required this.expanded,
    required this.animate,
    required this.child,
  });

  @override
  State<_Collapsible> createState() => _CollapsibleState();
}

class _CollapsibleState extends State<_Collapsible>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.settle,
    value: widget.expanded ? 1 : 0,
  )..addStatusListener(_onStatus);

  late final Animation<double> _size =
      _c.drive(CurveTween(curve: Motion.standard));

  void _onStatus(AnimationStatus status) {
    // 收完了才把行摘掉（build 里看 isDismissed）。
    if (status == AnimationStatus.dismissed) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _Collapsible old) {
    super.didUpdateWidget(old);
    if (old.expanded == widget.expanded) return;
    if (!widget.animate) {
      _c.value = widget.expanded ? 1 : 0;
      setState(() {});
      return;
    }
    if (widget.expanded) {
      _c.forward();
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.expanded && _c.isDismissed) {
      return const SizedBox(width: double.infinity);
    }
    return SizeTransition(
      sizeFactor: _size,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: _size, child: widget.child),
    );
  }
}
