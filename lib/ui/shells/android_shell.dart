import 'dart:async';

import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../dialogs/calendar_dialog.dart';
import '../../domain/task.dart';
import '../panel_pages.dart';
import '../panels/completed_panel.dart';
import '../panels/notes_panel.dart';
import '../panels/pool_panel.dart';
import '../panels/side_panel.dart';
import '../panels/settings_panel.dart';
import '../panels/today_panel.dart';
import '../theme.dart';
import '../widgets/panel_dock.dart';
import '../widgets/reminder_listener.dart';
import '../widgets/task_selection.dart';
import 'app_day.dart';
import 'app_format.dart';
import 'app_home.dart';
import 'app_index.dart';

/// App 的四个屏（`docs/panels/app-home.md`）：首页时间流 / 当天详情 / 索引 / 设置。
///
/// 它**不是**面板那四页（灵感 / 今日 / 任务池 / 已完成）：两套共用同一个
/// `AppController` 与同一份数据，但入口与交互分开。抽屉只是"面板不可用"时的兜底。
enum _AppScreen { home, day, indexPage, settings }

/// 安卓壳（§5.1 shells / ui-interaction.md §6 / app-home.md）：
/// - App 启动落**首页时间流**；设置从右上角进，当天详情与索引从流里进；
/// - 四页任务清单在**悬浮面板**里（页序见 `ui/panel_pages.dart`）；抽屉只是面板
///   不可用时的兜底，不是并列的第二套清单；
/// - **侧边栏本体只有系统级悬浮面板那一套**：贴屏把手恒开（`docs/panels/handle.md`），
///   **应用在前台也显示、也能拉开**（面板盖在应用上，收起回应用）；
/// - 抽屉按 [AppController.canUsePanel] 条件化：有可用面板时没有菜单按钮、不接边缘
///   滑动，任务只能从把手拉出面板进；没有可用面板（没权限 / 本次运行展开失败过）时
///   才露出菜单。抽屉本体始终在树上——`expandOverlay` 失败的兜底要能程序化打开它，
///   定位到某一件（[AppController.focusPage]）。
class AndroidShell extends StatefulWidget {
  final AppController controller;

  const AndroidShell({super.key, required this.controller});

  @override
  State<AndroidShell> createState() => _AndroidShellState();
}

class _AndroidShellState extends State<AndroidShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  _AppScreen _screen = _AppScreen.home;
  DateTime? _detailDay;
  DateTime? _indexMonth;

  /// 首页的"滚到某天"请求：索引页点某天后由壳写入，首页消费一次就清。
  final ValueNotifier<DateTime?> _homeScroll = ValueNotifier<DateTime?>(null);

  int _seenSettingsRequest = 0;

  /// 抽屉的起手页（页序号）：平时 = 设置的默认页（§9 第 12 条），点通知定位 =
  /// 定位目标页。
  int _drawerPage = 0;

  /// 每开一次抽屉 +1：抽屉子树靠它换 key 重建，**每次开都从起手页开始**。
  int _drawerSeq = 0;

  // 装配点/原生把手的请求（AppController 计数器）：打开抽屉、关抽屉、开设置屏。
  int _seenOpenRequest = 0;
  int _seenCloseRequest = 0;

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _drawerPage = defaultPanelPageIndex(_c.settings);
    _seenSettingsRequest = _c.settingsOpenRequest;
    // 面板的『设置』/『编辑规则』可能在 shell 建起来之前就发了（冷启动事件）：
    // 计数器已经 > 0 就直接落设置屏。
    if (_c.settingsOpenRequest > 0) _screen = _AppScreen.settings;
    _c.addListener(_onChange);
    _seenOpenRequest = _c.panelOpenRequest;
    _seenCloseRequest = _c.panelCloseRequest;
  }

  @override
  void dispose() {
    _c.removeListener(_onChange);
    _homeScroll.dispose();
    super.dispose();
  }

  /// 控制器把它当"事件总线"用：原生把手的降级打开 / 点通知定位 → 开抽屉；
  /// 面板『设置』/『编辑规则』 → 落设置屏；通知按钮 → toast 反馈。
  void _onChange() {
    if (!mounted) return;
    setState(() {});
    if (_c.panelCloseRequest != _seenCloseRequest) {
      _seenCloseRequest = _c.panelCloseRequest;
      _closeDrawer();
    }
    if (_c.panelOpenRequest != _seenOpenRequest) {
      _seenOpenRequest = _c.panelOpenRequest;
      // 定位请求是一次性的；`focusedTaskId` 会一直留着给高亮，拿它判"这次是定位"
      // 会让此后每次打开都跳回上次那条。
      final locate = _c.consumeLocateRequest();
      _openDrawer(locate: locate);
    }
    if (_c.settingsOpenRequest != _seenSettingsRequest) {
      _seenSettingsRequest = _c.settingsOpenRequest;
      setState(() => _screen = _AppScreen.settings);
    }
    final notice = _c.consumeNotice();
    if (notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice)));
      });
    }
  }

  /// 打开抽屉。落哪一页：定位进来落目标页，其余落设置里的默认页（§9 第 12 条）
  /// ——点通知定位时按定位目标走，不被默认页盖掉。
  void _openDrawer({bool locate = false}) {
    _unfocus();
    final target =
        locate ? _c.focusPage : defaultPanelPageIndex(_c.settings);
    setState(() {
      _drawerPage = target;
      _drawerSeq++;
    });
    // 抽屉是 Scaffold 的：等这一帧把新的起手页装进树里再开。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scaffoldKey.currentState?.openDrawer();
    });
  }

  void _closeDrawer() {
    _unfocus();
    // 覆盖页开着就先收它（§6.9 / §6.11）：返回键不该一步把面板从覆盖页里抽走
    _c.closeMainline();
    // 速记先收（它盖在面板上，编辑态要先落盘——closeSpeedNote 自己会等）。
    unawaited(_c.closeSpeedNote());
    _c.closePlan();
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      // 直接关抽屉，不走 Navigator.pop：四屏的 PopScope 会把"返回"解释成回首页。
      _scaffoldKey.currentState?.closeDrawer();
    }
  }

  // ------------------------------------------------------------- 四屏导航

  /// 换屏 / 开抽屉前先把输入焦点放掉：日签是原地编辑，失焦才落盘；不放的话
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

  void _openIndex(DateTime month) {
    _unfocus();
    setState(() {
      _indexMonth = month;
      _screen = _AppScreen.indexPage;
    });
  }

  /// 索引页点某天：回首页并滚到那天（首页自己展开段 / 找最近一条）。
  void _onPickDay(DateTime day) {
    _unfocus();
    setState(() => _screen = _AppScreen.home);
    _homeScroll.value = day;
  }

  /// 当天详情里点任务：先让悬浮面板定位；没有可用面板才回落抽屉。
  Future<void> _openTask(Task task) async {
    if (await _c.expandOverlay(focusTaskId: task.id)) return;
    if (!mounted) return;
    setState(() => _screen = _AppScreen.home);
    _c.locateTask(task.id);
  }

  // ------------------------------------------------------------- 壳

  PreferredSizeWidget _appBar(BuildContext context) {
    final canUsePanel = _c.canUsePanel;
    switch (_screen) {
      case _AppScreen.home:
        return AppBar(
          title: const Text('启行'),
          // 不能让 AppBar 自己按"有 drawer"补一颗菜单：抽屉在面板可用时也要挂在
          // 树上（程序化兜底），但入口不该出现。leading 由这里显式决定。
          automaticallyImplyLeading: false,
          leading: canUsePanel
              ? null
              : IconButton(
                  tooltip: '菜单',
                  icon: const Icon(Icons.menu),
                  onPressed: _openDrawer,
                ),
          actions: [
            IconButton(
              tooltip: '设置',
              icon: const Icon(Icons.settings_outlined),
              onPressed: _openSettings,
            ),
          ],
        );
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
      case _AppScreen.indexPage:
        return AppBar(
          title: const Text('索引'),
          automaticallyImplyLeading: false,
          leading: IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: _goHome,
          ),
        );
      case _AppScreen.settings:
        return AppBar(
          title: const Text('设置'),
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
      case _AppScreen.indexPage:
        return AppIndex(
          controller: _c,
          initialMonth: _indexMonth,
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
    final canUsePanel = _c.canUsePanel;
    return ReminderListener(
      controller: _c,
      child: PopScope(
        // 详情 / 索引 / 设置：系统返回先回首页，不一步退出应用。
        canPop: _screen == _AppScreen.home,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _screen != _AppScreen.home) _goHome();
        },
        child: Scaffold(
          key: _scaffoldKey,
          appBar: _appBar(context),
          drawer: _DrawerFallback(
            key: ValueKey(_drawerSeq),
            controller: _c,
            initialPage: _drawerPage,
          ),
          // 面板可用 = 抽屉没有入口（菜单已隐藏），边缘滑动也关掉，免得成为第二条路。
          drawerEnableOpenDragGesture: !canUsePanel,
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
                    onOpenIndex: _openIndex,
                  ),
                ),
              ),
              if (_screen != _AppScreen.home)
                Positioned.fill(child: _screenBody(context)),
            ],
          ),
        ),
      ),
    );
  }
}

/// App 内的四页面板（§6 / §11 的兜底形态）：左侧滑或 AppBar 菜单呼出。
///
/// 有状态是因为多选（§10#23）：抽屉与悬浮面板是同一份功能的两条入口，
/// 选择模式也得有一份自己的临时态（保留到抽屉关掉为止——每次开都是新的一份）。
class _DrawerFallback extends StatefulWidget {
  final AppController controller;

  /// 起手页（页序号）：平时 = 设置的默认页，点通知定位 = 定位目标页。
  final int initialPage;

  const _DrawerFallback({
    super.key,
    required this.controller,
    required this.initialPage,
  });

  @override
  State<_DrawerFallback> createState() => _DrawerFallbackState();
}

class _DrawerFallbackState extends State<_DrawerFallback> {
  final TaskSelection _selection = TaskSelection();

  /// 抽屉里那个 [DefaultTabController] 的控制器（点页签、横滑都走它）。
  TabController? _tab;

  /// 上一次的页号：listener 在动画里也会响，只有真的换到另一页才动手。
  int _lastTab = 0;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    // 抽屉每次打开都是一份新 State：任务池的搜索态不跨这一趟（它过滤的是页面
    // 内容，重开时顶着上次的关键字只会让人以为任务少了）。
    if (controller.poolSearchOpen) controller.closePoolSearch();
  }

  @override
  void dispose() {
    _tab?.removeListener(_onTabChanged);
    _selection.dispose();
    super.dispose();
  }

  /// 离开任务池就收起搜索框（与 `SidePanel` 同一条规矩）。**只在离开时关**：
  /// 切回池子页那一下不该把刚要显示的那条也关掉。
  void _leavePoolIfNeeded(int index) {
    if (index != PanelPage.pool.index && controller.poolSearchOpen) {
      controller.closePoolSearch();
    }
  }

  void _onTabChanged() {
    final tab = _tab;
    if (tab == null || tab.index == _lastTab) return;
    _lastTab = tab.index;
    _leavePoolIfNeeded(tab.index);
  }

  /// 拿到抽屉自己的 TabController 并挂上 listener（它由 [DefaultTabController]
  /// 创建在下面一层，只能在 Builder 里取）。
  void _bindTab(BuildContext context) {
    final tab = DefaultTabController.of(context);
    if (identical(tab, _tab)) return;
    _tab?.removeListener(_onTabChanged);
    _tab = tab..addListener(_onTabChanged);
    _lastTab = tab.index;
  }

  @override
  Widget build(BuildContext context) {
    // 四页与悬浮面板同序同源（`ui/panel_pages.dart`），起手页由宿主给。
    final pages = PanelPage.values;
    return Drawer(
      // 与悬浮面板同一个宽度设置（`panel_width`，安装默认 240）
      width: panelWidthFor(
          controller.settings, MediaQuery.of(context).size.width),
      // 底色跟面板本体一个值（§8）：Drawer 默认吃 M3 的 `surfaceContainerLow`
      // （被种子色染过一层），而页面内容是纸白——SafeArea 露出的状态栏那条 +
      // `appBar` 槽里的页名条就压在抽屉底色上，与下面的内容区肉眼有色差
      // （真机截图确认：上 255,242,236 / 下 250,247,242）。
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      // 系统栏留白：抽屉里装的是**它自己的 Scaffold**，而 `appBar` 槽里塞的
      // 是裸 `TabBar`——那不是 AppBar，没人替它避让状态栏。之前不包这一层，
      // 四个页名直接压在状态栏的时钟与信号栏底下（OPPO 真机反馈：展开页与
      // 手机顶部栏重叠），页内容也跟着抬到最顶、右下角双钮压在导航栏上。
      child: SafeArea(
        child: DefaultTabController(
          length: pages.length,
          initialIndex: widget.initialPage.clamp(0, pages.length - 1),
          child: Builder(
            builder: (context) {
              _bindTab(context);
              return Scaffold(
                appBar: TabBar(
                  // 四页都是三到四个字，抽屉最窄可到 240dp：不滚动会让标签互相挤。
                  isScrollable: true,
                  // 左对齐页内容（§8）：可滚动标签的默认对齐是 `startOffset`——
                  // 那 52dp 是给 AppBar 左侧头像留位的，抽屉里没有头像，留着就是
                  // 页名条左边一截空当（比下面的日期行缩进 50dp 还多）。
                  tabAlignment: TabAlignment.start,
                  // 18dp = 四页页内容的左右留白：页名左缘与日期行/标题左缘对齐。
                  labelPadding: const EdgeInsets.symmetric(horizontal: 18),
                  tabs: [for (final page in pages) Tab(text: page.label)],
                  labelColor: AppColors.accent,
                ),
                body: TabBarView(
                  children: [
                    for (final page in pages)
                      _withActions(context, page, switch (page) {
                        PanelPage.notes => NotesPanel(controller: controller),
                        PanelPage.today =>
                          TodayPanel(controller: controller, selection: _selection),
                        PanelPage.pool =>
                          PoolPanel(controller: controller, selection: _selection),
                        PanelPage.completed => CompletedPanel(
                            controller: controller, selection: _selection),
                      }),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// 一页 = 页内容 + 右下角双钮（§6.1）：抽屉里也照摆一份，规则与面板一致
  /// （灵感页不摆、列表上滑藏钮）。
  ///
  /// Hero 标签带上页名——四页同时在 widget 树里（TabBarView 会保留相邻页），
  /// 同一棵树里不能有两个同标签的 Hero。
  Widget _withActions(BuildContext context, PanelPage page, Widget body) =>
      _DockPage(
        controller: controller,
        selection: _selection,
        onOpenCalendar: () => showCalendarDialog(context, controller),
        heroTagPrefix: 'drawer-${page.name}',
        withDock: page != PanelPage.notes,
        child: body,
      );
}

/// 抽屉里"一页 + 双钮"的组合：每页自己一份藏钮开关（TabBarView 四页同时活着，
/// 各自的滚动不能互相牵连）。
class _DockPage extends StatefulWidget {
  final AppController controller;
  final TaskSelection selection;
  final VoidCallback onOpenCalendar;
  final String heroTagPrefix;

  /// false = 这一页不摆双钮（灵感页）。
  final bool withDock;

  final Widget child;

  const _DockPage({
    required this.controller,
    required this.selection,
    required this.onOpenCalendar,
    required this.heroTagPrefix,
    required this.withDock,
    required this.child,
  });

  @override
  State<_DockPage> createState() => _DockPageState();
}

class _DockPageState extends State<_DockPage> {
  final ValueNotifier<bool> _dockHidden = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _dockHidden.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        DockScrollListener(hidden: _dockHidden, child: widget.child),
        if (widget.withDock)
          PanelDock(
            controller: widget.controller,
            selection: widget.selection,
            onOpenCalendar: widget.onOpenCalendar,
            heroTagPrefix: widget.heroTagPrefix,
            hidden: _dockHidden,
          ),
      ]);
}
