import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../app_surface.dart';
import '../../domain/task.dart';
import '../panels/settings_panel.dart';
import '../widgets/reminder_listener.dart';
import 'app_day.dart';
import '../app_format.dart';
import '../motion.dart';
import 'app_home.dart';
import 'app_review.dart';

/// App 的四个屏（`docs/panels/app-home.md`）：首页 / 当天详情 / 月度回顾 / 设置。
///
/// 它**不是**面板那四页（灵感 / 今日 / 任务池 / 已完成）：两套共用同一个
/// `AppController` 与同一份数据，但入口与交互分开——四页只在系统级悬浮面板里。
enum _AppScreen { home, day, review, settings }

/// 安卓壳（§5.1 shells / ui-interaction.md §6 / app-home.md）：
/// - App 启动落**首页**；设置从首页顶栏那颗齿轮进，当天详情与月度回顾从页里进；
/// - 四页任务清单在**悬浮面板**里（页序见 `ui/panel_pages.dart`），App 内没有
///   第二套清单——面板起不来时只提示一句（`panelUnavailableNotice`）；
/// - **侧边栏本体只有系统级悬浮面板那一套**：贴屏把手恒开（`docs/panels/handle.md`），
///   **应用在前台也显示、也能拉开**（面板盖在应用上，收起回应用）。
class AndroidShell extends StatefulWidget {
  final AppController controller;

  const AndroidShell({super.key, required this.controller});

  @override
  State<AndroidShell> createState() => _AndroidShellState();
}

class _AndroidShellState extends State<AndroidShell>
    with WidgetsBindingObserver {
  _AppScreen _screen = _AppScreen.home;
  DateTime? _detailDay;
  DateTime? _indexMonth;

  /// 首页的"滚到某天"请求：月度回顾点某天后由壳写入，首页消费一次就清。
  final ValueNotifier<DateTime?> _homeScroll = ValueNotifier<DateTime?>(null);

  int _seenSettingsRequest = 0;

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _seenSettingsRequest = _c.settingsOpenRequest;
    // 面板的『设置』/『编辑规则』可能在 shell 建起来之前就发了（冷启动事件）：
    // 计数器已经 > 0 就直接落设置屏。
    if (_c.settingsOpenRequest > 0) _screen = _AppScreen.settings;
    _c.addListener(_onChange);
    // 冷启动时控制器手里可能已经攒着一条提示（原生事件先到、壳后建）。
    WidgetsBinding.instance.addPostFrameCallback((_) => _drainNotice());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.removeListener(_onChange);
    _homeScroll.dispose();
    super.dispose();
  }

  /// 回前台先把攒着的提示放出来：App 在后台时控制器照样会收到"面板起不来"
  /// 这类事件，那时候弹 snackbar 没人看得见。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _drainNotice();
  }

  /// 控制器把它当"事件总线"用：面板『设置』/『编辑规则』 → 落设置屏；
  /// 面板那边产生的提示（已删除 / 已定位 / 面板打不开） → toast。
  void _onChange() {
    if (!mounted) return;
    if (_c.settingsOpenRequest != _seenSettingsRequest) {
      _seenSettingsRequest = _c.settingsOpenRequest;
      _screen = _AppScreen.settings;
    }
    setState(() {});
    _drainNotice();
  }

  /// 提示是"读一次即清"的。**后台不读**：留着，回前台再弹（否则用户在后台
  /// 收到的提示会被静默吃掉）。放帧后弹：notify 可能发生在 build 途中。
  void _drainNotice() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      return;
    }
    final notice = _c.consumeNotice();
    if (notice == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(notice),
        // "面板打不开"要给出下一步：设置屏第一个区就是权限引导。
        action: notice == panelUnavailableNotice
            ? SnackBarAction(label: '去设置', onPressed: _openSettings)
            : null,
      ));
    });
  }

  // ------------------------------------------------------------- 四屏导航

  /// 换屏前先把输入焦点放掉：日签是原地编辑，失焦才落盘；不放的话
  /// 键盘会跟着盖在下一个屏上。
  void _unfocus() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _goHome() {
    if (_screen == _AppScreen.home) return;
    setState(() {
      _screen = _AppScreen.home;
      _detailDay = null;
    });
  }

  void _openSettings() {
    _unfocus();
    if (_screen == _AppScreen.settings) return;
    setState(() => _screen = _AppScreen.settings);
  }

  void _openDetail(DateTime day) {
    _unfocus();
    setState(() {
      _detailDay = day;
      _screen = _AppScreen.day;
    });
  }

  void _openReview(DateTime month) {
    _unfocus();
    setState(() {
      _indexMonth = month;
      _screen = _AppScreen.review;
    });
  }

  /// 月度回顾点某天：回首页并滚到那天（首页自己展开段 / 找最近一条）。
  void _onPickDay(DateTime day) {
    _unfocus();
    setState(() => _screen = _AppScreen.home);
    _homeScroll.value = day;
  }

  /// 当天详情里点任务：让悬浮面板展开并定位到那件。
  ///
  /// 面板起不来就是起不来——App 内没有第二套清单可退，只提示一句。
  Future<void> _openTask(Task task) async {
    if (await _c.expandOverlay(focusTaskId: task.id)) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text(panelUnavailableNotice)));
  }

  // ------------------------------------------------------------- 壳

  /// 首页不挂 AppBar：顶栏是 `AppHome` 自己画的那一行（`启行` + 齿轮，字号比
  /// AppBar 大，且跟着页面一起钉在顶上）。
  PreferredSizeWidget? _appBar(BuildContext context) {
    switch (_screen) {
      case _AppScreen.home:
        return null;
      case _AppScreen.day:
        return AppBar(
          title: Text(_detailDay == null ? '当天' : dayTitle(_detailDay!)),
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: _goHome,
          ),
        );
      case _AppScreen.review:
        return AppBar(
          title: const Text('回顾'),
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: _goHome,
          ),
        );
      case _AppScreen.settings:
        final theme = Theme.of(context);
        return AppBar(
          backgroundColor: AppSurface.page(theme),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleSpacing: 0,
          title: Text(
            '设置',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
              color: theme.colorScheme.onSurface,
            ),
          ),
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: _goHome,
          ),
        );
    }
  }

  Widget _screenBody(BuildContext context) {
    switch (_screen) {
      case _AppScreen.home:
        return const SizedBox.shrink();
      case _AppScreen.day:
        final day = _detailDay;
        if (day == null) return const SizedBox.shrink();
        return AppDayDetail(
          controller: _c,
          day: day,
          onTaskTap: _openTask,
        );
      case _AppScreen.review:
        return AppMonthReview(
          controller: _c,
          initialMonth: _indexMonth ?? DateTime.now(),
          onPickDay: _onPickDay,
        );
      case _AppScreen.settings:
        return ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: SettingsPanel(controller: _c),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ReminderListener(
      controller: _c,
      child: PopScope(
        // 详情 / 回顾 / 设置：系统返回先回首页，不一步退出应用。
        canPop: _screen == _AppScreen.home,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _screen != _AppScreen.home) _goHome();
        },
        child: Scaffold(
          appBar: _appBar(context),
          body: Stack(
            children: [
              // 首页常驻（Offstage 而不是按屏重建）：滚动位置、展开的段都留着。
              Positioned.fill(
                child: Offstage(
                  offstage: _screen != _AppScreen.home,
                  child: AppHome(
                    controller: _c,
                    scrollRequest: _homeScroll,
                    onOpenDetail: _openDetail,
                    onOpenIndex: _openReview,
                    onOpenSettings: _openSettings,
                  ),
                ),
              ),
              if (_screen != _AppScreen.home)
                Positioned.fill(
                  child: _ScreenEntrance(
                    key: ValueKey(_screen),
                    child: _screenBody(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 换屏时正文淡入并上浮 8dp（`enter`）。
///
/// 只动正文、不动顶栏与页框：AppBar 归 Scaffold 管，把栏也塞进转场就得把它从
/// Scaffold 里挪出来，状态栏内边距要自己算。回首页不播——首页一直在下面等着，
/// 翻出来就是"回到刚才那页"。
class _ScreenEntrance extends StatefulWidget {
  final Widget child;

  const _ScreenEntrance({super.key, required this.child});

  @override
  State<_ScreenEntrance> createState() => _ScreenEntranceState();
}

class _ScreenEntranceState extends State<_ScreenEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Motion.enter);

  @override
  void initState() {
    super.initState();
    // 时长被"移除动画"压成零时这里直接落到 1，不会留一帧空白。
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final t = Motion.standard.transform(_c.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
        );
      },
      child: widget.child,
    );
  }
}
