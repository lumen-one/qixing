import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;

import '../application/branch_service.dart';
import '../application/day_history.dart';
import '../application/delivery.dart';
import '../application/logbook_service.dart';
import '../application/mainline_service.dart';
import '../application/notification_window.dart';
import '../application/notes_reader.dart';
import '../application/plan_service.dart';
import '../application/routine_service.dart';
import '../application/speednote_service.dart';
import '../application/settings.dart';
import '../application/shell_capabilities.dart';
import '../application/sync.dart';
import '../application/task_service.dart';
import '../application/today_view.dart';
import '../domain/branch.dart';
import '../domain/event.dart';
import '../domain/logbook.dart';
import '../domain/mainline.dart';
import '../domain/plan.dart';
import '../domain/routine.dart';
import '../domain/schedule.dart';
import '../domain/speednote.dart';
import '../domain/task.dart';
import '../domain/time_context.dart';
import '../domain/trash.dart';
import 'panel_pages.dart';
import 'theme.dart';

/// 编排那块覆盖页的两个视图（ui-interaction.md §6.11 / §6.12）。
///
/// 覆盖页的三个视图。今日页到顶下拉打开编排，日期行按钮打开支线。
enum ArrangeView { plan, dailyRecord, branch }

/// 面板起不来时唯一的那句话（`docs/ui-interaction.md` §10）。
///
/// App 内没有第二套清单可退：四页只在悬浮面板里，所以点任务行、点提醒里的
/// 『看今日清单』都落到这一句。
const String panelUnavailableNotice = '面板打不开：去设置里开悬浮窗权限';

/// ui/ 层内的薄门面（§5.2）：
/// - 对上：UI 的唯一入口——UI 只看见这里的命令/查询，不透传 TaskService；
/// - 对下：转发命令给 TaskService / RoutineService；领域事件与通知回流
///   → notifyListeners。
/// 它不是架构层，是 ui/ 的内部构件；不出现在核心任何一层。
class AppController extends ChangeNotifier {
  final TaskService service;
  final RoutineService? routineService;

  /// 主线服务（ui-interaction.md §6.9；null = 未装配，顶栏不显示主线那一行）。
  ///
  /// 与 [service] 完全并列、互不依赖：行为链步骤不是任务，主线不参与调度。
  final MainlineService? mainlineService;

  /// 记录册服务（panels/record.md；null = 未装配，记录页读空册子）。
  ///
  /// 与 [mainlineService] **互不依赖**：记录不是主线的附属，没有主线也照写。
  final LogBookService? logBookService;
  final DayHistory? dayHistory;
  DateTime? _dayHistoryDate;

  /// 编排服务（ui-interaction.md §6.11；null = 未装配，下拉不进）。
  ///
  /// 与 [service] 并列，编排条目仅用于时间轴与到点提醒。
  final PlanService? planService;

  /// 每日记录使用独立的时间轴服务。
  final PlanService? dailyRecordService;

  /// 支线服务（ui-interaction.md §6.12；null = 未装配，日期行那颗按钮不出现）。
  ///
  /// 第五份数据（`支线.md`），与 [service] / 主线 / 编排都不相交：条目是任务的
  /// id 引用，但服务本身不认识任务——标题由 [BranchService.titleOf] 注入。
  final BranchService? branchService;

  /// 速记服务（panels/speednote.md §6.13；null = 未装配，灵感页的下拉与图标都不接）。
  ///
  /// 第六份数据（`速记.md`），与任务、周期、主线、编排、支线都不相交：一条速记既不
  /// 产生任务，也不参与调度。
  final SpeedNoteService? speedNoteService;

  final String taskDir;

  /// 灵感端口（读写那篇 Markdown 的正文段；null = 未装配，UI 显示未接入）。
  /// 由装配点在构造后赋值（路径 getter 依赖本实例的设置）。
  NotesPort? notesPort;

  /// 设置存取端口（null = 未装配，全部用默认值）。
  final SettingsPort? settingsPort;

  /// 引导配置端口（任务目录选择用；null = 不可改目录）。
  final BootstrapPort? bootstrapPort;

  /// 权限插座（设置页"权限引导"用；null = 未装配，桌面视为已授予）。
  final PermissionPort? permissions;

  /// 目录选择插座（null = 平台不支持）。
  final FolderPickerPort? folderPicker;

  /// 壳能力表（§9 开头）：设置页据此裁掉"这套壳没有的东西"。
  ///
  /// 默认 [ShellCapabilities.overlayShell]——沿用能力俱全的那一侧，免得测试与
  /// 未来的新宿主在没填表时少看到几项；桌面由组装点显式传 `plainWindow`。
  final ShellCapabilities caps;

  /// 同步插座（§4.4；null = 未装配，设置页"同步"区显示未接入）。
  SyncPort? _sync;
  String _deviceName = '这台设备';

  /// 装配点注入的回调：通知时间段变化时同步给 ReminderDispatcher（§4.3）。
  final void Function(NotificationWindowRule rule)? onWindowsChanged;

  /// 装配点注入的回调：响铃时长变化时同步给 ReminderDispatcher（§7.2）。
  /// 『新任务默认开闹钟』不走这里——它只影响新建表单的初值，不碰已挂的闹钟。
  final void Function(int seconds)? onRingSecondsChanged;

  /// 装配点注入的回调：调度模式（标准 / 无排序）变化时同步给 TaskService
  /// （v1.9 / D15 / 决议 43）。它改的是调度入参与查询口径——重锚之后
  /// "下一站会响的提醒"与清单顺序随之变，任务数据一行不动。
  final void Function(ScheduleMode scheduleMode)? onScheduleModeChanged;

  /// 装配点注入的回调：**工时日历**变化时同步给 TaskService（v1.26）。
  /// 它是 slack 的分母，改完要把锚点表整张作废——所以只能在指纹真的变了时调，
  /// 不能跟着每次设置保存都推一遍。
  final void Function(WorkTimeRule rule)? onWorkRuleChanged;

  /// 装配点注入的回调：**每日收尾提醒**的开关/时刻变化时同步给 ReminderDispatcher
  /// （决定卡 2026-11-26）。它只改站点表里那一站，不动任务数据。
  final void Function(bool enabled, int minutes)? onDailyReminderChanged;

  /// 同上，**每天一句话（日签）提醒**那一站（决定卡 2026-11-28）。
  final void Function(bool enabled, int minutes)? onNoteReminderChanged;

  /// 最近一次要弹出来的提醒。**存整个回流对象**（不只是事件）：编排条目的 id
  /// 不是任务，UI 查不到人，只能照草案的标题渲染（`ShownNotification.draft`）。
  ShownNotification? _lastReminder;
  StreamSubscription<DomainEvent>? _sub;
  StreamSubscription<DomainEvent>? _routineSub;
  StreamSubscription<void>? _dailyRecordSub;
  StreamSubscription<ShownNotification>? _notifSub;
  Timer? _timer;
  bool _ticking = false;

  /// 上一次 tick 时"日签那一行该不该出现"。只在跨过设定时刻那一下补一次重建——
  /// 面板开着过 22:00，行得自己冒出来。
  bool? _noteRowShown;

  AppSettings _settings = AppSettings.defaults;
  bool _settingsLoaded = false;
  List<TrashEntry> _trash = const [];
  NotesReadResult? _notes;
  bool _notesLoading = false;
  String? _lastGenerationMark;

  /// 通知按钮 / 点通知定位（§7.2 定位边界）产生的待办提示与定位请求。
  String? _pendingNotice;
  String? _focusedTaskId;
  int _focusPage = 0;
  String? _settingsFocusRoutineId;

  /// App 内"打开设置屏"的请求计数器（面板『设置』/『编辑规则』）。
  int _settingsOpenRequest = 0;

  /// 面板"翻到某页"的请求计数器（桌面左栏消费；悬浮壳自己读 [focusPage]）。
  int _panelPageRequest = 0;

  /// 面板里要聚焦的日签日期（`yyyy-MM-dd`）；TodayPanel 高亮一次后清掉。
  String? _focusedNoteDay;

  ShownNotification? get lastReminder => _lastReminder;

  AppSettings get settings => _settings;

  bool get settingsLoaded => _settingsLoaded;

  /// 同步状态（设置页"同步"区消费；未装配 = 未开启）。
  SyncState get syncState => _sync?.state ?? const SyncState.idle();

  /// 装配同步插座并订阅状态变化（main() 调；测试里不装）。
  /// [deviceName] = 本机名（进 UDP 广播与冲突存档文件名，由装配点从 dart:io 取）。
  void attachSync(SyncPort port, String deviceName) {
    _sync = port;
    _deviceName = deviceName;
    port.changes.listen((_) => notifyListeners());
  }

  /// 当主机（设备名进 UDP 广播与冲突存档文件名）。
  Future<void> startSyncHost() async {
    await _sync?.startHost(_deviceName);
    notifyListeners();
  }

  /// 扫局域网内的主机（设置页"同步"区的手动发现按钮）。
  Future<List<SyncPeer>> discoverSyncHosts() =>
      _sync?.discover() ?? Future.value(const []);

  /// 接入主机并立即同步一轮。
  Future<SyncOutcome> connectSyncHost(SyncPeer peer) async {
    final out = await _sync?.connectTo(peer, _deviceName) ??
        const SyncOutcome(error: '同步未装配');
    notifyListeners();
    return out;
  }

  /// 手动同步一轮（主机 = 无从机截止型时是无操作；从机 = 拉 + 推）。
  Future<SyncOutcome> syncNow() async {
    final out = await _sync?.syncNow() ?? const SyncOutcome();
    notifyListeners();
    return out;
  }

  /// 停止同步（下播 / 断开）。
  Future<void> stopSync() async {
    await _sync?.stop();
    notifyListeners();
  }

  /// 回收站清单（按删除时刻倒序，回收站页消费）。
  List<TrashEntry> get trashEntries => _trash;

  NotesReadResult? get notes => _notes;

  /// 主题预设（§8/§9 第 7 条）。
  AppThemePreset get themePreset => AppThemePreset.fromId(_settings.themePreset);

  /// 明暗模式（§8/§9 第 7 条）→ MaterialApp 的 themeMode。
  /// 缺省跟随系统（设置缺键 / 值不认识时）。
  ThemeMode get themeMode => AppThemeMode.fromId(_settings.themeMode).themeMode;

  /// 待消费的提示（一次性 toast）。
  String? get pendingNotice => _pendingNotice;

  /// 需要高亮定位的任务 id（消费后清空）。
  String? get focusedTaskId => _focusedTaskId;

  /// 定位请求应翻到哪一页（页序号，页序见 `ui/panel_pages.dart`）。
  int get focusPage => _focusPage;

  /// 面板里要聚焦的日签（`yyyy-MM-dd`）；null = 不聚焦。
  ///
  /// **跨日自动过期**：那条通知是昨天的，今天这一行不该亮。读取时判一次，
  /// 不必靠某个界面在 build 里回头清状态。
  String? get focusedNoteDay {
    final mark = _focusedNoteDay;
    if (mark == null) return null;
    return mark == dayMark(DateTime.now()) ? mark : null;
  }

  /// 展开后默认停在哪一页（设置项 `default_page`；缺键 / 认不出的 id 回落今日清单）。
  PanelPage get defaultPanelPage => panelPageFromId(_settings.defaultPage);

  /// 设置页选『展开后默认页面』（§9 第 12 条）：只落设置，不改当前这一页
  /// ——用户可能正看着某一页，改设置不必当场跳走。
  Future<void> setDefaultPage(PanelPage page) async {
    if (page.name == _settings.defaultPage) return;
    await updateSettings(_settings.copyWith(defaultPage: page.name));
  }

  /// App 内打开设置屏的请求计数器（增量为"请求打开"）。
  int get settingsOpenRequest => _settingsOpenRequest;

  /// 面板翻页请求计数器（增量为"请求翻到 [focusPage]"）。
  int get panelPageRequest => _panelPageRequest;

  /// 主线覆盖页是否打开（§6.9）。
  ///
  /// 状态放控制器而不是覆盖页自己的 State 里：两个宿主（安卓壳 / 悬浮窗壳）都
  /// 挂了 `PopScope` 处理返回键，覆盖页再挂一个的话，返回键会**同时**触发两个
  /// 回调（同一条路由上的 PopScope 全部收到通知），面板会跟着一起收起。
  /// 所以统一由宿主问一句"主线开着吗"来裁决。
  bool _mainlineOpen = false;

  bool get mainlineOpen => _mainlineOpen;

  void openMainline() {
    if (_mainlineOpen) return;
    _mainlineOpen = true;
    notifyListeners();
  }

  /// 覆盖页注入的"能不能直接关"（编辑态要先问一句再说）。返回 false = 先别关。
  Future<bool> Function()? mainlineCloseGuard;

  /// 上滑退出的跟手行程（逻辑像素 = 从"全开"往上推掉了多少）。
  ///
  /// 与编排那对 notifier 同一套：拖动时每帧在变，不能走 [notifyListeners]
  /// （会把整棵面板包括行为链一起重建）。
  final ValueNotifier<double> mainlineExit = ValueNotifier<double>(0);

  /// 手指还按着（false = 已松手，该补满或弹回）。
  final ValueNotifier<bool> mainlineExiting = ValueNotifier<bool>(false);

  void pullMainlineExit(double px) {
    if (!_mainlineOpen || px <= 0) return;
    mainlineExiting.value = true;
    mainlineExit.value = (mainlineExit.value + px).clamp(0.0, 4000.0);
  }

  /// 松手：推过阈值或向上快甩（dy < −500 px/s）才关，否则弹回。
  Future<void> settleMainlineExit(double velocityY) async {
    if (!mainlineExiting.value) return;
    final enough = mainlineExit.value >= planPullThreshold || velocityY < -500;
    mainlineExiting.value = false;
    if (enough) await closeMainline();
    // 关成了由覆盖层的退场动画接手；没关成（编辑态守卫拦下）就弹回原位。
    if (_mainlineOpen) mainlineExit.value = 0;
  }

  /// 关掉覆盖页。宿主（返回键 / 收起面板）与覆盖页自己的『返回』都走这里，
  /// 编辑态由 [mainlineCloseGuard] 决定留不留。
  Future<void> closeMainline() async {
    if (!_mainlineOpen) return;
    final guard = mainlineCloseGuard;
    if (guard != null && !await guard()) return;
    _mainlineOpen = false;
    mainlineExit.value = 0;
    mainlineExiting.value = false;
    notifyListeners();
  }

  // ---- 今日编排（§6.11）----

  /// 编排覆盖页开着吗。与 [mainlineOpen] 同一套理由：状态在控制器，宿主的返回键
  /// 与覆盖页自己都问这一句（同一条路由上两个 `PopScope` 会各收一次）。
  bool _planOpen = false;

  bool get planOpen => _planOpen;

  /// 这次打开落在哪个视图（页头切换会改它；关闭后保留，下次打开由入口重设）。
  ArrangeView _arrangeView = ArrangeView.plan;

  ArrangeView get arrangeView => _arrangeView;

  /// 页头切换只更新显示的视图。
  void showArrangeView(ArrangeView view) {
    if (_arrangeView == view ||
        (view == ArrangeView.dailyRecord && !hasDailyRecords)) {
      return;
    }
    _arrangeView = view;
    notifyListeners();
  }

  /// 这次打开要不要跳过进场动画（= 面板自己正滑进来，覆盖页得第一帧就在）。
  ///
  /// 只有"面板展开即落编排"要跳过：那时底下露着今日清单，播 200ms 动画就成了
  /// "先给清单、再切成编排"。点日期行按钮打开支线是另一回事——面板早已在屏幕上，
  /// 不播动画等于凭空出现。
  bool _planEnterInstant = false;

  bool get planEnterInstant => _planEnterInstant;

  /// 下拉跟手的行程（逻辑像素，0 = 完全藏起来）。**单独一个 notifier**：拖动时
  /// 每帧都在变，走 [notifyListeners] 会把整棵面板（含可能很长的清单）一起重建。
  final ValueNotifier<double> planPull = ValueNotifier<double>(0);

  /// 手指还按着（false = 已松手，覆盖页该补满或弹回）。
  final ValueNotifier<bool> planDragging = ValueNotifier<bool>(false);

  /// 上滑退出的跟手行程（= 从"全开"往上推掉了多少），与 [planPull] 同一个轴：
  /// 进是露出量增加，出是露出量减少，两边共用 `_PlanReveal` 的同一个进度。
  final ValueNotifier<double> planExit = ValueNotifier<double>(0);

  /// 手指还按着（false = 已松手，该补满或弹回）。
  final ValueNotifier<bool> planExiting = ValueNotifier<bool>(false);

  /// 拉到多少算数（与把手的阈值同一个数字，§6.0）。
  static const double planPullThreshold = 72;

  /// 今日页在顶部继续下拉时喂进来的行程（只加正的）。
  void pullPlan(double px) {
    if (_planOpen || px <= 0) return;
    planDragging.value = true;
    planPull.value = (planPull.value + px).clamp(0.0, 4000.0);
  }

  /// 松手：拉过阈值、或向下快甩（dy > 500 px/s，与把手同档）就补满，否则弹回。
  void settlePlan(double velocityY) {
    // 普通滚动结束也会走到这里（每次 ScrollEndNotification）：没在拉就直接走开。
    if (!planDragging.value && planPull.value == 0) return;
    final enough = planPull.value >= planPullThreshold || velocityY > 500;
    planDragging.value = false;
    if (enough) {
      openPlan();
    } else {
      planPull.value = 0;
    }
  }

  void openPlan() {
    if (_planOpen) {
      planPull.value = 0;
      planDragging.value = false;
      // 开在支线视图上时，"落编排"就是切回来。
      if (_arrangeView != ArrangeView.plan) {
        _arrangeView = ArrangeView.plan;
        notifyListeners();
      }
      return;
    }
    // 先立旗再松手：`_PlanReveal` 在"松手"的那一刻决定往哪边补。
    _arrangeView = ArrangeView.plan;
    _planEnterInstant = true;
    _planOpen = true;
    planPull.value = 0;
    planDragging.value = false;
    notifyListeners();
    // 每天固定生成的那一份落在"打开这一刻"：面板立起来了才补内容，第一帧就是生成后
    // 的样子（幂等，别处已经生成过就什么都不做）。
    unawaited(ensurePlanRepeat());
  }

  /// 从今日页日期行打开支线视图（§6.12）：与 [openPlan] 共用同一块覆盖页，
  /// 只是落在另一个视图。面板早已在屏幕上，所以**不跳过进场动画**——不然那
  /// 一整页是凭空出现的。
  void openBranch() {
    if (branchService == null) return;
    _arrangeView = ArrangeView.branch;
    if (_planOpen) {
      notifyListeners();
      return;
    }
    _planEnterInstant = false;
    _planOpen = true;
    planPull.value = 0;
    planDragging.value = false;
    notifyListeners();
  }

  void closePlan() {
    if (!_planOpen) {
      planPull.value = 0;
      planDragging.value = false;
      planExit.value = 0;
      planExiting.value = false;
      return;
    }
    _planOpen = false;
    planPull.value = 0;
    planDragging.value = false;
    planExit.value = 0;
    planExiting.value = false;
    notifyListeners();
  }

  /// 编排页时间轴滚到底后继续上滑（逻辑像素，只加正的）。
  void pullPlanExit(double px) {
    if (!_planOpen || px <= 0) return;
    planExiting.value = true;
    planExit.value = (planExit.value + px).clamp(0.0, 4000.0);
  }

  /// 松手：推过阈值或向上快甩（dy < −500 px/s）就关，否则弹回。
  void settlePlanExit(double velocityY) {
    if (!planExiting.value) return;
    final enough = planExit.value >= planPullThreshold || velocityY < -500;
    planExiting.value = false;
    if (enough) {
      closePlan();
    } else {
      planExit.value = 0;
    }
  }

  /// 今天已经有编排就直接展开它（§6.11）——等于替用户把"到顶再下拉"做了一遍。
  /// 返回是否展开（测试与宿主都读它）。
  ///
  /// **调用时机是"开面板之前"**：宿主要先调它、再让面板露面。反过来（面板先开、
  /// 帧后再亮）露出的第一帧是今日清单，随后才被覆盖页盖住——看着就是"先给清单、
  /// 再切成编排"。跟手拉开那一路同理，起手那一拍就得调。
  ///
  /// 三个条件缺一不可：装配了编排、**设置里的默认页就是今日清单**（默认页是别的
  /// 页时不触发，那一页才是打开面板要看的东西）、今天确实有条目。空的一天不进：
  /// 那正是要去写的时候，先盖一层空轴只会挡路。
  ///
  /// **每次展开只亮一次**：亮过之后 `planOpen` 就是 true，同一轮里再调直接返回；
  /// 收起面板会 [closePlan]，下次拉出来再亮一遍。不需要额外记"今天亮过没有"。
  bool landOnPlanForToday({DateTime? today}) {
    if (_planOpen || planService == null) return false;
    if (defaultPanelPage != PanelPage.today) return false;
    if (planEntriesFor(today ?? DateTime.now()).isEmpty) return false;
    openPlan();
    return true;
  }

  // ---- 速记（§6.13）----

  /// 速记覆盖页开着吗。与 [planOpen] 同一套理由：状态在控制器，宿主的返回键
  /// 与覆盖页自己都问这一句。
  bool _speedNoteOpen = false;

  bool get speedNoteOpen => _speedNoteOpen;

  /// 这次打开要不要跳过进场动画。下拉进来的那一路是 true（面板正被手指拉着），
  /// 点功能栏图标进来是 false（面板早已在屏幕上，凭空出现才是怪事）。
  bool _speedNoteEnterInstant = true;

  bool get speedNoteEnterInstant => _speedNoteEnterInstant;

  /// 下拉跟手的行程（逻辑像素，0 = 完全藏起来）。
  final ValueNotifier<double> speedNotePull = ValueNotifier<double>(0);

  /// 手指还按着（false = 松手，覆盖页该补满或弹回）。
  final ValueNotifier<bool> speedNoteDragging = ValueNotifier<bool>(false);

  /// 上滑退出的跟手行程。
  final ValueNotifier<double> speedNoteExit = ValueNotifier<double>(0);

  /// 手指还按着（false = 该补满或弹回）。
  final ValueNotifier<bool> speedNoteExiting = ValueNotifier<bool>(false);

  /// 当前选中的标签（速记 id）。**跨次打开保留**——切到第三条再退出，回来还在第三条；
  /// 它不落盘（文件里没有"打开哪个标签"这一项）。
  String? _speedNoteTab;

  String? get speedNoteTabId => _speedNoteTab;

  List<SpeedNote> get speedNotes => speedNoteService?.notes ?? const [];

  /// 当前标签那条；标签失效（被删 / 还没选）时退回第一条。
  SpeedNote? get currentSpeedNote {
    final svc = speedNoteService;
    if (svc == null || svc.notes.isEmpty) return null;
    return svc.byId(_speedNoteTab) ?? svc.notes.first;
  }

  /// 各页的"收拾动作"：落盘、退编辑态、放下焦点。
  ///
  /// 面板收起 / 覆盖页关闭之前统一跑一遍。**键盘只认输入法连接被关掉**，而那件事
  /// 发生在输入框装卸时：覆盖页退场要 200ms，悬浮面板收起来更是先摘窗口、后跑动画，
  /// 等"页面被卸载"来收键盘就等不到。页面在 `initState` 注册、`dispose` 注销。
  final List<Future<void> Function()> _pageTeardowns = [];

  void addPageTeardown(Future<void> Function() teardown) =>
      _pageTeardowns.add(teardown);

  void removePageTeardown(Future<void> Function() teardown) =>
      _pageTeardowns.remove(teardown);

  /// 挨个跑一遍收拾动作。某一页出错不拦住别的页，也不拦住关页本身
  /// （速记写盘失败时字还在输入框里，下次进来仍在）。
  Future<void> tearDownPages() async {
    for (final teardown in List<Future<void> Function()>.of(_pageTeardowns)) {
      try {
        await teardown();
      } catch (_) {
        // 单页收拾失败不影响别的页与关页。
      }
    }
  }

  /// 灵感页在顶部继续下拉时喂进来的行程（只加正的）。
  void pullSpeedNote(double px) {
    if (_speedNoteOpen || px <= 0) return;
    speedNoteDragging.value = true;
    speedNotePull.value = (speedNotePull.value + px).clamp(0.0, 4000.0);
  }

  /// 松手：拉过阈值或向下快甩（dy > 500 px/s）就补满，否则弹回。
  void settleSpeedNote(double velocityY) {
    if (!speedNoteDragging.value && speedNotePull.value == 0) return;
    final enough = speedNotePull.value >= planPullThreshold || velocityY > 500;
    speedNoteDragging.value = false;
    if (enough) {
      openSpeedNote();
    } else {
      speedNotePull.value = 0;
    }
  }

  void openSpeedNote({bool instant = true}) {
    final svc = speedNoteService;
    if (svc == null) return;
    speedNotePull.value = 0;
    speedNoteDragging.value = false;
    if (_speedNoteOpen) {
      notifyListeners();
      return;
    }
    _speedNoteEnterInstant = instant;
    _speedNoteOpen = true;
    notifyListeners();
    // 打开这一刻读一遍盘：另一个引擎（悬浮窗）可能刚写过。
    unawaited(refreshSpeedNotes());
  }

  /// 关掉覆盖页。宿主的返回键 / 收起面板 / 覆盖页自己的『返回』都走这里。
  ///
  /// 它同时是"面板要收起"的统一出口（悬浮壳调它），所以**不管覆盖页开没开**，
  /// 都先跑一遍各页的收拾动作——收起面板时灵感页可能正在编辑，那点字与焦点归它自己管。
  Future<void> closeSpeedNote() async {
    await tearDownPages();
    if (!_speedNoteOpen) {
      speedNotePull.value = 0;
      speedNoteDragging.value = false;
      speedNoteExit.value = 0;
      speedNoteExiting.value = false;
      return;
    }
    _speedNoteOpen = false;
    speedNotePull.value = 0;
    speedNoteDragging.value = false;
    speedNoteExit.value = 0;
    speedNoteExiting.value = false;
    notifyListeners();
  }

  /// 正文滚到底后继续上滑（逻辑像素，只加正的）。
  void pullSpeedNoteExit(double px) {
    if (!_speedNoteOpen || px <= 0) return;
    speedNoteExiting.value = true;
    speedNoteExit.value = (speedNoteExit.value + px).clamp(0.0, 4000.0);
  }

  void settleSpeedNoteExit(double velocityY) {
    if (!speedNoteExiting.value) return;
    final enough = speedNoteExit.value >= planPullThreshold || velocityY < -500;
    speedNoteExiting.value = false;
    if (enough) {
      unawaited(closeSpeedNote());
    } else {
      speedNoteExit.value = 0;
    }
  }

  Future<void> refreshSpeedNotes() async {
    final svc = speedNoteService;
    if (svc == null) return;
    await svc.load();
    // 选中的那条被别人删了 / 首次进来还没选：落到第一条。
    final tab = svc.byId(_speedNoteTab);
    if (tab == null) _speedNoteTab = svc.notes.isEmpty ? null : svc.notes.first.id;
    notifyListeners();
  }

  /// 切标签（同一块面板里换一条速记，不涉及进出）。
  void selectSpeedNote(String id) {
    if (_speedNoteTab == id) return;
    _speedNoteTab = id;
    notifyListeners();
  }

  /// 新建一条并切过去。返回新那条（写盘失败时返回 null）。
  Future<SpeedNote?> addSpeedNote() async {
    final svc = speedNoteService;
    if (svc == null) return null;
    try {
      final note = await svc.create();
      _speedNoteTab = note.id;
      notifyListeners();
      return note;
    } catch (_) {
      return null;
    }
  }

  /// 删一条。删的若是当前标签，落到左边那条（没有就往右挪）。
  Future<void> removeSpeedNote(String id) async {
    final svc = speedNoteService;
    if (svc == null) return;
    final at = svc.notes.indexWhere((n) => n.id == id);
    await svc.delete(id);
    if (_speedNoteTab == id) {
      final rest = svc.notes;
      _speedNoteTab = rest.isEmpty ? null : rest[(at <= 0 ? 0 : at - 1)].id;
    }
    notifyListeners();
  }

  /// 撤销删除：按原位置插回。
  Future<void> restoreSpeedNote(SpeedNote note, {int? index}) async {
    final svc = speedNoteService;
    if (svc == null) return;
    await svc.restore(note, index: index);
    _speedNoteTab = note.id;
    notifyListeners();
  }

  Future<void> renameSpeedNote(String id, String title) async {
    final svc = speedNoteService;
    if (svc == null) return;
    await svc.rename(id, title);
    notifyListeners();
  }

  /// 自动保存正文。
  Future<void> saveSpeedNoteBody(String id, String body) async {
    final svc = speedNoteService;
    if (svc == null) return;
    await svc.saveBody(id, body);
    notifyListeners();
  }

  // ---- 任务池搜索（§6.3）----

  /// 任务池顶部那条搜索框开着吗。
  ///
  /// 它不像四个覆盖页那样盖住面板，但开合照样放控制器：宿主的返回键要问它
  /// （收起顺序是"先收搜索框，再收面板"），换页也要靠它复位。
  bool _poolSearchOpen = false;

  bool get poolSearchOpen => _poolSearchOpen;

  /// 下拉跟手的行程（逻辑像素，0 = 搜索框完全藏起来）。单独一个 notifier：
  /// 拖动时每帧都在变，走 [notifyListeners] 会把整棵面板一起重建。
  final ValueNotifier<double> poolSearchPull = ValueNotifier<double>(0);

  /// 手指还按着（false = 已松手，搜索框该补满或弹回）。
  final ValueNotifier<bool> poolSearchDragging = ValueNotifier<bool>(false);

  /// 任务池在顶部继续下拉时喂进来的行程（只加正的）。
  void pullPoolSearch(double px) {
    if (_poolSearchOpen || px <= 0) return;
    poolSearchDragging.value = true;
    poolSearchPull.value = (poolSearchPull.value + px).clamp(0.0, 4000.0);
  }

  /// 松手：拉过阈值、或向下快甩（dy > 500 px/s）就补满，否则弹回。
  void settlePoolSearch(double velocityY) {
    // 普通滚动结束也会走到这里（每次 ScrollEndNotification）：没在拉就直接走开。
    if (!poolSearchDragging.value && poolSearchPull.value == 0) return;
    final enough = poolSearchPull.value >= planPullThreshold || velocityY > 500;
    if (enough) {
      openPoolSearch();
    } else {
      poolSearchDragging.value = false;
      poolSearchPull.value = 0;
    }
  }

  void openPoolSearch() {
    if (_poolSearchOpen) {
      poolSearchPull.value = 0;
      poolSearchDragging.value = false;
      return;
    }
    // 先立旗再松手：搜索条在"松手"那一刻就该知道往哪边补。
    _poolSearchOpen = true;
    notifyListeners();
    poolSearchPull.value = 0;
    poolSearchDragging.value = false;
  }

  /// 收起搜索框。关键字由页面自己清（它持有输入框），这里只管开合。
  void closePoolSearch() {
    if (_poolSearchOpen) {
      _poolSearchOpen = false;
      notifyListeners();
    }
    poolSearchPull.value = 0;
    poolSearchDragging.value = false;
  }

  // ---- 回收站（§6.14）----

  /// 回收站覆盖页开着吗。与 [planOpen] 同一套理由：状态在控制器，宿主的返回键
  /// 与覆盖页自己都问这一句。
  bool _trashOpen = false;

  bool get trashOpen => _trashOpen;

  /// 这次打开要不要跳过进场动画（下拉进来的那一路是 true）。
  bool _trashEnterInstant = true;

  bool get trashEnterInstant => _trashEnterInstant;

  /// 下拉跟手的行程（逻辑像素，0 = 完全藏起来）。
  final ValueNotifier<double> trashPull = ValueNotifier<double>(0);

  /// 手指还按着（false = 松手，覆盖页该补满或弹回）。
  final ValueNotifier<bool> trashDragging = ValueNotifier<bool>(false);

  /// 上滑退出的跟手行程。
  final ValueNotifier<double> trashExit = ValueNotifier<double>(0);

  /// 手指还按着（false = 该补满或弹回）。
  final ValueNotifier<bool> trashExiting = ValueNotifier<bool>(false);

  /// 已完成页在顶部继续下拉时喂进来的行程（只加正的）。
  void pullTrash(double px) {
    if (_trashOpen || px <= 0) return;
    trashDragging.value = true;
    trashPull.value = (trashPull.value + px).clamp(0.0, 4000.0);
  }

  /// 松手：拉过阈值或向下快甩（dy > 500 px/s）就补满，否则弹回。
  void settleTrash(double velocityY) {
    if (!trashDragging.value && trashPull.value == 0) return;
    final enough = trashPull.value >= planPullThreshold || velocityY > 500;
    trashDragging.value = false;
    if (enough) {
      openTrash();
    } else {
      trashPull.value = 0;
    }
  }

  void openTrash({bool instant = true}) {
    trashPull.value = 0;
    trashDragging.value = false;
    if (_trashOpen) {
      unawaited(refreshTrash());
      return;
    }
    _trashEnterInstant = instant;
    _trashOpen = true;
    notifyListeners();
    // 打开这一刻读一遍盘：另一个引擎（悬浮窗）可能刚删过东西。
    unawaited(refreshTrash());
  }

  /// 关掉覆盖页。宿主的返回键与页头『返回』走这里。
  void closeTrash() {
    if (!_trashOpen) {
      trashPull.value = 0;
      trashDragging.value = false;
      trashExit.value = 0;
      trashExiting.value = false;
      return;
    }
    _trashOpen = false;
    trashPull.value = 0;
    trashDragging.value = false;
    trashExit.value = 0;
    trashExiting.value = false;
    notifyListeners();
  }

  /// 清单滚到底后继续上滑（逻辑像素，只加正的）。
  void pullTrashExit(double px) {
    if (!_trashOpen || px <= 0) return;
    trashExiting.value = true;
    trashExit.value = (trashExit.value + px).clamp(0.0, 4000.0);
  }

  void settleTrashExit(double velocityY) {
    if (!trashExiting.value) return;
    final enough = trashExit.value >= planPullThreshold || velocityY < -500;
    trashExiting.value = false;
    if (enough) {
      closeTrash();
    } else {
      trashExit.value = 0;
    }
  }

  /// 定位到设置页某条周期规则（决议 23：实例菜单的『编辑规则』）。
  String? get settingsFocusRoutineId => _settingsFocusRoutineId;

  // ---- 关于（ui-interaction.md §9 第 14 条）----

  String? _appVersion;

  /// 形如 `1.2.0 (4)`；还没读到 → null（界面显示占位）。
  String? get appVersion => _appVersion;

  /// 装配点注入：读**安装包自己的版本**（安卓原生 `PackageManager`）。
  /// null = 这套壳不读（桌面那张关于卡整块不摆，也不去问平台）。
  ///
  /// 回的是 (versionName, versionCode) 两截事实；拼成 `1.2.0 (4)` 的规则留在
  /// [loadAppVersion]——格式属于界面，不散到原生去。
  Future<({String version, String build})?> Function()? appVersionReader;

  /// 从**安装包自己的元数据**读版本号（安卓 `versionName` / `versionCode`）。它由
  /// `flutter build` 从 `pubspec.yaml` 的 `version:` 灌进包里，所以源码里不写死版本号，
  /// 也不会出现"界面写着 1.2.0、装的是 1.3.0"。
  ///
  /// **不走 `package_info_plus`**：那个插件的安卓 Gradle 脚本自己 apply 了 Kotlin
  /// Gradle Plugin，而 AGP 9 起 Kotlin 内置、Flutter 往后会禁掉这条路（构建时也会
  /// 打一条 KGP 警告）。版本号本来就是我们自己原生里的几行，不值得为它引一个插件。
  ///
  /// 幂等：读到一次就不再问平台。没接插座的壳（桌面 / 测试）与读失败都留 null，
  /// 界面显示占位——不算错误。
  Future<void> loadAppVersion() async {
    if (_appVersion != null) return;
    final read = appVersionReader;
    if (read == null) return;
    try {
      final info = await read();
      if (info == null || info.version.isEmpty) return;
      final build = info.build.trim();
      _appVersion = build.isEmpty ? info.version : '${info.version} ($build)';
      notifyListeners();
    } catch (_) {
      // 原生没实现（老版本 / 误装配）：留 null，界面显示占位。
    }
  }

  AppController({
    required this.service,
    required this.taskDir,
    this.routineService,
    this.mainlineService,
    this.logBookService,
    this.dayHistory,
    this.planService,
    this.dailyRecordService,
    this.branchService,
    this.speedNoteService,
    this.settingsPort,
    this.bootstrapPort,
    this.permissions,
    this.folderPicker,
    this.caps = ShellCapabilities.overlayShell,
    this.onWindowsChanged,
    this.onRingSecondsChanged,
    this.onScheduleModeChanged,
    this.onWorkRuleChanged,
    this.onDailyReminderChanged,
    this.onNoteReminderChanged,
    Stream<ShownNotification>? notificationSurface,
  }) {
    _sub = service.events.listen((event) {
      if (_dayHistoryDate != null &&
          event.type == DomainEventType.scheduleReanchored) {
        unawaited(_recordDayHistory());
      }
      notifyListeners();
    });
    _routineSub = routineService?.events.listen((_) => notifyListeners());
    _dailyRecordSub = dailyRecordService?.changes.listen((_) => notifyListeners());
    // 桌面：NotificationPort 的"托盘"就是本应用窗口，回流渲染成弹窗。
    _notifSub = notificationSurface?.listen((shown) {
      _lastReminder = shown;
      notifyListeners();
    });
  }

  /// 由 main() 调用（测试里不启动，避免挂起 Timer 干扰测试）。
  void startTicking() {
    _timer?.cancel();
    _noteRowShown = noteRowVisible;
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _tick());
  }

  /// 启动时装配：读设置 + 周期实例生成 + 挂起件回挂 + 定期挑（system 订阅者语义）。
  Future<void> bootstrap() async {
    await _loadSettings();
    await syncRoutineInstances();
    await service.resumeDailyInProgress(); // 隔了一夜才启动：挂起件回挂（决议 47）
    await maybePickForToday();
    final history = dayHistory;
    if (history != null && _dayHistoryDate == null) {
      try {
        await history.load();
      } catch (_) {
        // 读取失败不阻塞启动，当日清单仍可保存。
      }
      _dayHistoryDate = dayOf(service.now());
      await _recordDayHistory();
    }
    try {
      await mainlineService?.load();
    } catch (_) {
      // 主线读失败不阻塞启动：顶栏显示『＋ 新建主线』，下次 refresh 再试
    }
    try {
      await logBookService?.load();
    } catch (_) {
      // 记录读失败不阻塞启动：记录页先空着，下次 refresh 再试
    }
    try {
      await planService?.load();
    } catch (_) {
      // 编排读失败不阻塞启动：今日页照样能下拉，只是时间轴先空着
    }
    await _loadDailyRecords();
    try {
      await branchService?.load();
    } catch (_) {
      // 支线读失败不阻塞启动：日期行按钮照常，列表先空着
    }
  }

  /// 回到前台：SAF 无文件监听时靠它回流（附录 B），同时补当天的实例。
  Future<void> onResumed() async {
    await refresh();
    await syncRoutineInstances();
    await syncNow(); // 回前台补一轮同步（§4.4；未接入主机时是无操作）
  }

  Future<void> _loadSettings() async {
    final port = settingsPort;
    if (port == null) return;
    try {
      _settings = await port.load();
    } catch (_) {
      _settings = AppSettings.defaults;
    }
    _settingsLoaded = true;
    // 调度模式来自设置：装载完就同步给 TaskService（新装默认无排序 = 不排也不响）。
    onScheduleModeChanged?.call(_settings.scheduleMode);
    // 工时日历同理：装配时用的是默认规则，这里换成用户设置的那份。
    onWorkRuleChanged?.call(_settings.workRule);
    // 无排序档的提醒提前量：随设置一起落到 service，下一次重锚就按它算。
    service.manualLeadMinutes = _settings.manualLeadMinutes;
    service.askImportance = _settings.askImportance;
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings next) async {
    final previous = _settings;
    _settings = next;
    AppColors.applyPreset(AppThemePreset.fromId(next.themePreset));
    notifyListeners();
    try {
      await settingsPort?.save(next);
    } catch (_) {
      // 设置写盘失败：内存态继续生效，下次保存再试
    }
    onWindowsChanged?.call(notificationWindowRule);
    if (next.alarmRingSeconds != previous.alarmRingSeconds) {
      onRingSecondsChanged?.call(next.alarmRingSeconds);
    }
    onScheduleModeChanged?.call(next.scheduleMode);
    // 『问重要度』改的是排序乘数：交给 service 重算一次（不动任何任务数据）。
    if (next.askImportance != previous.askImportance) {
      await service.updateAskImportance(next.askImportance);
    }
    // 提前量改了要重挂闹钟（它直接决定无排序档那一次提醒的时刻）。
    if (next.manualLeadMinutes != previous.manualLeadMinutes) {
      await service.updateManualLead(next.manualLeadMinutes);
    }
    // 工时只在指纹变了时推：它会清空锚点表，跟着每次保存都推等于把提醒全部重排
    if (next.workSignature != previous.workSignature) {
      onWorkRuleChanged?.call(next.workRule);
    }
    // 收尾提醒改的是站点表里那一站：开关或时刻一变就重挂一次。
    if (next.dailyReminderEnabled != previous.dailyReminderEnabled ||
        next.dailyReminderMinutes != previous.dailyReminderMinutes) {
      onDailyReminderChanged?.call(
          next.dailyReminderEnabled, next.dailyReminderMinutes);
    }
    // 日签提醒同理：开关、时刻都决定那一站挂不挂、几点挂。
    if (next.noteReminderEnabled != previous.noteReminderEnabled ||
        next.noteReminderMinutes != previous.noteReminderMinutes) {
      onNoteReminderChanged?.call(
          next.noteReminderEnabled, next.noteReminderMinutes);
    }
  }

  /// 调度模式（决议 43）：标准 / 无排序（新装默认）。
  ScheduleMode get scheduleMode => _settings.scheduleMode;

  /// 『问重要度』开关（§7.0，默认关）：新建与编辑表单要不要出现重要度那一行、
  /// 排序要不要乘它。**新建与编辑同源**——关掉的是整个维度，不是一个控件的可见性。
  bool get askImportance => _settings.askImportance;

  /// 无排序 = 关掉算法排序（顺序全手动拖）。UI 用它决定拖拽是"定序"还是"插队"。
  bool get isManualSort => _settings.scheduleMode.isManual;

  /// 无排序档的提醒提前量（分钟，§7.1）：设置页的文案用（详情卡已不显示提醒细节）。
  int get manualLeadMinutes => _settings.manualLeadMinutes;

  /// §4.3：当前送达策略（默认 9:00–21:00 一段；空 = 不限制）。
  NotificationWindowRule get notificationWindowRule => NotificationWindowRule(
      _settings.notificationWindows
          .map((w) => NotificationWindow(w[0], w[1]))
          .toList());

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _routineSub?.cancel();
    _dailyRecordSub?.cancel();
    _notifSub?.cancel();
    planPull.dispose();
    planDragging.dispose();
    planExit.dispose();
    planExiting.dispose();
    speedNotePull.dispose();
    speedNoteDragging.dispose();
    speedNoteExit.dispose();
    speedNoteExiting.dispose();
    poolSearchPull.dispose();
    poolSearchDragging.dispose();
    trashPull.dispose();
    trashDragging.dispose();
    trashExit.dispose();
    trashExiting.dispose();
    mainlineExit.dispose();
    mainlineExiting.dispose();
    super.dispose();
  }

  /// 周期 tick：只做提醒轮询与跨日检查（C2：内部到点才会重锚）。
  Future<void> _tick() async {
    if (_ticking) return;
    _ticking = true;
    try {
      await syncRoutineInstancesIfNewDay();
      // 每日循环：跨过零点后"今天"还没有段，照模板落一份（明天那份也顺手补上）。
      // 幂等，不生成时零写盘。
      await ensurePlanRepeat();
      // 跨日回挂（决议 47）：挂起是"每天做一点"，换了一天就重新挂上。同一天里点掉
      // 再重启不会跳回来（`in_progress_daily` 记着"今天做过"），所以这个调用是无状态
      // 的幂等判断，值得每 tick 都问一次；真挂了件会发事件，界面照事件刷新。
      await service.resumeDailyInProgress();
      final event = await service.pollReminder();
      if (event != null) {
        _lastReminder = ShownNotification(event: event);
        notifyListeners();
      }
      await _recordDayHistory();
      // 日签那一行按钟点出现：面板开着跨过设定时刻时，替它补一次重建。
      final noteShown = noteRowVisible;
      if (_noteRowShown != noteShown) {
        _noteRowShown = noteShown;
        notifyListeners();
      }
    } finally {
      _ticking = false;
    }
  }

  Future<void> _recordDayHistory() async {
    final history = dayHistory;
    if (history == null || _dayHistoryDate == null) return;
    final view = _todayViewAt(service.now());
    final date = dayOf(view.day);
    final changedDay = date != _dayHistoryDate;
    _dayHistoryDate = date;
    final saving = history.record(view);
    if (changedDay) notifyListeners();
    await saving;
  }

  // ---- 今日清单 / 任务池聚合查询（D12：UI 只消费查询结果）----

  TodayView get todayView => _todayViewAt(DateTime.now());

  TodayView _todayViewAt(DateTime now) => buildTodayView(
        tasks: service.tasks,
        schedule: service.lastSchedule,
        now: now,
        scheduleMode: _settings.scheduleMode,
      );

  PoolView get poolView => buildPoolView(
        tasks: service.tasks,
        now: DateTime.now(),
        routineOccurrences: upcomingOccurrences(),
        routineShowInPool: _settings.routineShowInPool,
        // 无排序档散件按 `loose_home` 分家：池子只收搬过来的那些。
        splitLoose: _settings.scheduleMode.isManual,
      );

  /// 已完成归档（ui 文档 §6.7 已完成页）：今天/昨天/更早三组。
  /// 与调度模式无关（存档不参与排序），所以这里不传 scheduleMode。
  CompletedView get completedView => buildCompletedView(
        tasks: service.tasks,
        now: DateTime.now(),
      );

  /// 计划段/日历要用的周期发生（决议 24/27）。
  ///
  /// 计划段只需要**每条规则的下一次发生**（决议 27 的"下一次发生日期"；
  /// 每日规则若展开 30 天会把池子冲垮），且不含当天（当天实例归今日清单）。
  List<RoutineOccurrence> upcomingOccurrences() {
    final rs = routineService;
    if (rs == null) return const [];
    final now = DateTime.now();
    final out = <RoutineOccurrence>[];
    for (final r in rs.routines) {
      if (!r.enabled) continue;
      final at = r.nextOccurrence(now, includeToday: false);
      if (at != null) out.add(RoutineOccurrence(routine: r, at: at));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// 日历打点用：某一天有哪些周期发生（含当天）。
  List<RoutineOccurrence> occurrencesOn(DateTime day) =>
      routineService?.occurrences(from: day, days: 1) ?? const [];

  /// 回收站清单（查询后缓存到 _trash）。
  Future<void> refreshTrash() async {
    try {
      _trash = await service.loadTrash();
    } catch (_) {
      _trash = const [];
    }
    notifyListeners();
  }

  /// 灵感正文（读；状态里带编辑初值与可编辑标记）。
  Future<void> refreshNotes() async {
    final port = notesPort;
    if (port == null) {
      _notes = const NotesReadResult(NotesStatus.notConfigured);
      notifyListeners();
      return;
    }
    if (_notesLoading) return;
    _notesLoading = true;
    try {
      _notes = await port.read();
    } catch (_) {
      _notes = const NotesReadResult(NotesStatus.notFound);
    } finally {
      _notesLoading = false;
      notifyListeners();
    }
  }

  /// 保存灵感正文（§6.2）：只换正文段，frontmatter 与其他段落不动。
  /// 返回 true = 真落盘；false 时由调用方给提示（UI 只知道"没存上"）。
  Future<bool> saveNotes(String body) async {
    final port = notesPort;
    if (port == null) return false;
    final status = await port.write(body);
    // 无论成败都重读：失败时页面也不能停在"看起来存了"的旧内容上。
    await refreshNotes();
    return status == NotesWriteStatus.ok;
  }

  // ---- 主线（ui-interaction.md §6.9）----

  /// 主线是否接入（未装配的宿主 / 老测试为 false：顶栏不渲染第二行）。
  bool get hasMainline => mainlineService != null;

  List<Mainline> get mainlines => mainlineService?.mainlines ?? const [];

  /// 当前在跑的那一条（顶栏第二行显示的就是它）；没有 → null。
  Mainline? get activeMainline => mainlineService?.active;

  Mainline? mainlineById(String id) => mainlineService?.byId(id);

  List<Mainline> get archivedMainlines => mainlineService?.archived ?? const [];

  /// 新建主线（创建后自动成为"当前主线"）。
  Future<Mainline?> createMainline(
    String title, {
    List<String> steps = const [],
  }) async {
    final svc = mainlineService;
    if (svc == null) return null;
    final created = await svc.create(title: title, steps: steps);
    notifyListeners();
    return created;
  }

  Future<void> renameMainline(String id, String title) =>
      _mainlineCommand((svc) => svc.rename(id, title));

  /// 编辑态一次保存整条行为链（改名 + 顺序 + 步骤文字一起写）。
  Future<void> setMainlineSteps(String id, List<MainlineStep> steps) =>
      _mainlineCommand((svc) => svc.setSteps(id, steps));

  Future<void> toggleMainlineStep(String id, int index, {required bool done}) =>
      _mainlineCommand((svc) => svc.toggleStep(id, index, done: done));

  Future<void> updateMainlineStep(
    String id,
    int index, {
    String? title,
    String? note,
  }) =>
      _mainlineCommand(
          (svc) => svc.updateStep(id, index, title: title, note: note));

  Future<void> addMainlineStep(String id, String title) =>
      _mainlineCommand((svc) => svc.addStep(id, title));

  /// 归档（行为链必须全勾完；没勾完会抛 StateError，由 UI 提示）。
  Future<void> completeMainline(String id) =>
      _mainlineCommand((svc) => svc.complete(id));

  /// 废弃归档：不要求勾完，只改状态（`docs/decisions/2026-11-07-mainline-abandon.md`）。
  Future<void> abandonMainline(String id) =>
      _mainlineCommand((svc) => svc.abandon(id));

  Future<void> _mainlineCommand(
      Future<void> Function(MainlineService svc) op) async {
    final svc = mainlineService;
    if (svc == null) return;
    await op(svc);
    notifyListeners();
  }

  // ---- 记录册（panels/record.md）----
  //
  // 与主线各走各的：这些命令没有一条要主线 id，也不问主线在不在跑——记录页没有
  // "只读"这回事。

  /// 记录册是否接入（未装配的宿主 / 老测试为 false：记录页读空册子）。
  bool get hasLogBook => logBookService != null;

  /// 当前这一份记录册（不可变快照）；未装配 → 空册子。
  LogBook get logBook => logBookService?.book ?? LogBook.empty;

  /// 记录段：拖选一段连续日期后写文字；撞上已有段会抛错，由界面提示。
  Future<void> addLog({
    required DateTime start,
    required DateTime end,
    String text = '',
  }) =>
      _logBookCommand((svc) => svc.add(start: start, end: end, text: text));

  /// 改一段记录：按内容（起止日 + 原文）定位，不传下标——中间多一条别人的记录就
  /// 会改错（见 `LogSegmentRef`）。已经不在时会抛错，由界面提示。
  Future<void> updateLog(
    LogSegmentRef ref, {
    DateTime? start,
    DateTime? end,
    String? text,
  }) =>
      _logBookCommand(
          (svc) => svc.update(ref, start: start, end: end, text: text));

  Future<void> removeLog(LogSegmentRef ref) =>
      _logBookCommand((svc) => svc.remove(ref));

  /// 月记：一个月一句（记录页切到月视图时写；空文本 = 删掉这个月那条）。
  Future<void> setMonthNote(int year, int month, String text) =>
      _logBookCommand((svc) => svc.setMonthNote(year, month, text));

  /// 某一天的日签；没写 → 空串。
  String noteTextOf(DateTime day) => logBook.noteOf(day)?.text ?? '';

  /// 今天的日签（面板那一行与 App 首页都读它）。
  String get dailyNoteToday => noteTextOf(DateTime.now());

  /// 面板上"日期行下面那一行"今天该不该出现：提醒开着、且已过设定时刻。
  /// **只看时刻**，不看写没写——写完仍要能看见、能改（决定卡 2026-11-28）。
  bool get noteRowVisible {
    if (!_settings.noteReminderEnabled) return false;
    final now = DateTime.now();
    return now.hour * 60 + now.minute >= _settings.noteReminderMinutes;
  }

  /// 写 / 改某一天的日签；空文本 = 删掉这一天那条。
  Future<void> setDailyNote(DateTime day, String text) =>
      _logBookCommand((svc) => svc.setDailyNote(day, text));

  Future<void> _logBookCommand(
      Future<void> Function(LogBookService svc) op) async {
    final svc = logBookService;
    if (svc == null) return;
    await op(svc);
    notifyListeners();
  }

  // ---- 今日编排（§6.11）----

  bool get hasPlan => planService != null;
  bool get hasDailyRecords => dailyRecordService != null;

  bool hasDailyRecordFor(DateTime day) =>
      dailyRecordService?.hasDay(day) ?? false;

  Future<void> initializeDailyRecord(DateTime day, List<PlanEntry> entries) =>
      _timelineCommand(true, (svc) => svc.initializeDay(day, entries));

  /// 某一天的时间轴条目，按文件行序返回。
  List<PlanEntry> planEntriesFor(DateTime day, {bool dailyRecord = false}) =>
      _timelineService(dailyRecord)?.entriesFor(day) ?? const [];

  Future<void> addPlanEntry(
    DateTime day,
    PlanEntry entry, {
    bool dailyRecord = false,
  }) =>
      _timelineCommand(dailyRecord, (svc) => svc.addEntry(day, entry));

  Future<void> updatePlanEntry(
    DateTime day,
    int index,
    PlanEntry next, {
    bool dailyRecord = false,
  }) =>
      _timelineCommand(dailyRecord, (svc) => svc.updateEntry(day, index, next));

  Future<void> removePlanEntry(
    DateTime day,
    int index, {
    bool dailyRecord = false,
  }) =>
      _timelineCommand(dailyRecord, (svc) => svc.removeEntry(day, index));

  /// 整日重写（拖动改顺序）。
  Future<void> setPlanEntries(
    DateTime day,
    List<PlanEntry> entries, {
    bool dailyRecord = false,
  }) =>
      _timelineCommand(dailyRecord, (svc) => svc.setEntries(day, entries));

  /// 每日循环的模板；空 = 没开（panels/plan.md『每日循环』）。
  List<PlanEntry> get planRepeatTemplate =>
      planService?.repeatTemplate ?? const [];

  bool get planRepeatEnabled => planRepeatTemplate.isNotEmpty;

  /// 开启循环 / 用今天这份更新循环——同一个动作：把那天整份存成模板。
  ///
  /// 返回 false = 那天没排东西（模板里没有内容，"每天固定"就固定了一个空）。
  Future<bool> setPlanRepeatFrom(DateTime day) async {
    final svc = planService;
    if (svc == null) return false;
    final ok = await svc.setRepeatFrom(day);
    if (!ok) return false;
    // 新模板立刻对"明天"生效（它还没有段就补一份）；今天那一份本来就在。
    await ensurePlanRepeat(now: day);
    notifyListeners();
    return true;
  }

  /// 关掉循环：模板段删掉，已有的日子一条不动，只抹掉循环记号。
  Future<void> clearPlanRepeat() async {
    final svc = planService;
    if (svc == null) return;
    await svc.clearRepeat();
    notifyListeners();
  }

  /// 今天和明天没有段就照着模板落一份。幂等且便宜（内存里已有那两天就不读盘），
  /// 启动 / 跨日 tick / 打开编排页三处随便调。
  Future<void> ensurePlanRepeat({DateTime? now}) async {
    final svc = planService;
    if (svc == null) return;
    final created = await svc.ensureRepeatAround(planDay(now ?? DateTime.now()));
    if (created > 0) notifyListeners();
  }

  PlanService? _timelineService(bool dailyRecord) =>
      dailyRecord ? dailyRecordService : planService;

  Future<void> _timelineCommand(
    bool dailyRecord,
    Future<void> Function(PlanService svc) op,
  ) async {
    final svc = _timelineService(dailyRecord);
    if (svc == null) return;
    await op(svc);
    if (!dailyRecord) notifyListeners();
  }

  Future<void> _loadDailyRecords() async {
    try {
      await dailyRecordService?.load();
    } catch (_) {
      // 读失败时保留上一次加载的记录。
    }
  }

  // ---- 支线（§6.12）----

  /// 支线是否接入（未装配 → 日期行那颗按钮不出现）。
  bool get hasBranches => branchService != null;

  List<Branch> get branches => branchService?.branches ?? const [];

  /// 某条支线里的条目（文件里的行序；已完成的不在这儿沉底——那是渲染的事）。
  List<BranchEntry> branchEntries(int index) {
    final list = branches;
    if (index < 0 || index >= list.length) return const [];
    return list[index].entries;
  }

  /// 这条支线里的任务；查不到的 id 给 null（界面按失效引用显示，不删行）。
  List<Task?> branchTasks(int index) => [
        for (final e in branchEntries(index)) taskById(e.taskId),
      ];

  /// 这件任务挂在哪几条支线上（候选框右侧标注用；可以有好几条）。
  List<String> branchNamesOf(String taskId) => [
        for (final b in branches)
          if (b.contains(taskId)) b.name,
      ];

  Future<void> addBranch(String name) =>
      _branchCommand((svc) => svc.addBranch(name));

  Future<void> renameBranch(int index, String name) =>
      _branchCommand((svc) => svc.renameBranch(index, name));

  /// 删一条支线：只删分组，任务一件都不动。
  Future<void> removeBranch(int index) =>
      _branchCommand((svc) => svc.removeBranch(index));

  Future<void> addTaskToBranch(int index, String taskId,
          {String? expectedName}) =>
      _branchCommand(
          (svc) => svc.addTask(index, taskId, expectedName: expectedName));

  Future<void> removeTaskFromBranch(int index, String taskId) =>
      _branchCommand((svc) => svc.removeTask(index, taskId));

  /// 整段重写（拖动改顺序）。
  Future<void> setBranchEntries(int index, List<BranchEntry> entries) =>
      _branchCommand((svc) => svc.setEntries(index, entries));

  Future<void> _branchCommand(
      Future<void> Function(BranchService svc) op) async {
    final svc = branchService;
    if (svc == null) return;
    await op(svc);
    notifyListeners();
  }

  // ---- 周期任务（决议 5/12/23）----

  List<Routine> get routines => routineService?.routines ?? const [];

  Routine? routineById(String id) => routineService?.byId(id);

  /// 每天零点生成当天实例（决议 5）；幂等，启动/回到前台/跨日都可调。
  Future<void> syncRoutineInstances() async {
    final rs = routineService;
    if (rs == null) return;
    _lastGenerationMark = dayMark(DateTime.now());
    try {
      await rs.generateTodayInstances();
    } catch (_) {
      // 生成失败不阻塞启动；下一次 tick 会再试
    }
  }

  /// tick 里的跨日检查：日期变了才生成（不做无谓的写盘）。
  Future<void> syncRoutineInstancesIfNewDay() async {
    final mark = dayMark(DateTime.now());
    if (_lastGenerationMark == mark) return;
    await syncRoutineInstances();
    notifyListeners();
  }

  Future<void> addRoutine(Routine draft) async {
    await routineService?.create(
      title: draft.title,
      description: draft.description,
      frequency: draft.frequency,
      weekdays: draft.weekdays,
      minuteOfDay: draft.minuteOfDay,
      remind: draft.remind,
      enabled: draft.enabled,
    );
  }

  Future<void> updateRoutine(String id, Routine next) async {
    await routineService?.update(
      id,
      title: next.title,
      description: next.description,
      frequency: next.frequency,
      weekdays: next.weekdays,
      minuteOfDay: next.minuteOfDay,
      clearTime: !next.hasTime,
      remind: next.remind,
      enabled: next.enabled,
    );
  }

  Future<void> deleteRoutine(String id) => routineService?.delete(id) ?? Future.value();

  Future<void> setRoutineEnabled(String id, bool enabled) =>
      routineService?.setEnabled(id, enabled) ?? Future.value();

  /// 例行实例"跳过今天"（决议 23：不完成、今日不再显示）。
  Future<void> skipRoutineToday(String instanceId) =>
      service.skipRoutineToday(instanceId);

  // ---- 设置页：权限与任务目录 ----

  Future<bool> permissionGranted(PermissionKind kind) async =>
      await permissions?.granted(kind) ?? true;

  /// 申请一项权限；返回申请后的状态（被拒 = false，UI 按 §11 降级）。
  Future<bool> ensurePermission(PermissionKind kind) async {
    final ok = await permissions?.ensure(kind) ?? true;
    notifyListeners();
    return ok;
  }

  /// 装配点注入：跳厂商的后台保活设置页（安卓原生；桌面无此能力 = null）。
  Future<bool> Function()? backgroundSettingsOpener;

  /// OPPO / ColorOS 的自启动、允许后台运行、关联启动、耗电保护没有标准 API，
  /// 应用既查不准也改不了，只能把人带到系统设置页手动放行。
  Future<bool> openBackgroundSettings() async =>
      await backgroundSettingsOpener?.call() ?? false;

  /// 选择任务目录：写 bootstrap.json，提示重启生效（仓储在装配时绑定目录）。
  Future<String?> pickTaskDir() async {
    final picked = await folderPicker?.pickDirectory();
    if (picked == null || picked.trim().isEmpty) return null;
    await bootstrapPort?.save(BootstrapConfig(taskDir: picked));
    return picked;
  }

  /// 直接指定任务目录（手输路径，无选择器时的兜底）。
  Future<void> setTaskDir(String dir) async {
    await bootstrapPort?.save(BootstrapConfig(taskDir: dir));
  }

  /// 灵感文件（§6.2）：系统选择器挑一个 Markdown；取消/平台不支持 → null，
  /// 此时设置页保留手输兜底。
  Future<String?> pickNotesFile() async {
    final port = folderPicker;
    if (port == null) return null;
    return port.pickFile(
      dialogTitle: '选择灵感文件（Markdown）',
      allowedExtensions: const ['md', 'markdown'],
    );
  }

  /// 系统级贴屏把手**恒开**（ui-interaction.md §6.0）：启动时、"授予悬浮窗权限"
  /// 之后各拉一次，设置页里**没有开关**。
  ///
  /// 返回 false = 没权限 / 系统拒绝拉起前台服务——此时 App 内没有可翻的清单，
  /// 调用方（`main`）留一句提示；权限引导那一区自己也会显示状态。
  Future<bool> ensureOverlayHandle() async =>
      await overlayHandleControl?.call(true) ?? false;

  /// 装配点注入：应用 → 面板的反向通道（安卓原生；桌面 / 测试 null = 永远 false）。
  ///
  /// application 层不认识 platform：这里只留一个函数位，实现在组装点接。
  Future<bool> Function({
    String? focusTaskId,
    String? focusNoteDay,
    String? page,
  })? panelExpander;

  /// 把面板展开并定位（`docs/sockets/delivery.md` 的反向通道）。
  ///
  /// 返回 false = **没有可用面板**（没权限 / 原生拉起失败 / 这套壳根本没有面板）；
  /// 返回 true 只代表"请求已受理"，面板是否真的可见要看随后的 `openAndFocus`。
  /// 失败时调用方自己决定提示（[reportPanelUnavailable] 或留在原地），这里不记账
  /// ——App 内没有"降级清单"要露。
  Future<bool> expandOverlay({
    String? focusTaskId,
    String? focusNoteDay,
    String? page,
  }) async {
    final expand = panelExpander;
    if (expand == null) return false;
    return expand(
      focusTaskId: focusTaskId,
      focusNoteDay: focusNoteDay,
      page: page,
    );
  }

  /// 面板打不开时给用户的一句提示（壳与提醒弹窗共用同一句）。
  ///
  /// 只负责把话放进 [pendingNotice]，由宿主弹出来——壳在后台时不必自己开 toast。
  void reportPanelUnavailable() {
    _pendingNotice = panelUnavailableNotice;
    notifyListeners();
  }

  /// 装配点注入：把手位置上锁（安卓原生；桌面无此能力 = null）。
  Future<bool> Function(bool locked)? handleLockControl;

  /// 把手位置上锁（§6.0）：锁上后竖向拖动不再改变把手高度。
  ///
  /// 先推给原生（系统级把手），再落 settings.json——两边都写：原生自己管把手位置，
  /// 服务可能在 Dart 起来之前就被拉起，不能只靠通道补投。
  Future<void> setHandleLocked(bool locked) async {
    await handleLockControl?.call(locked);
    await updateSettings(_settings.copyWith(handleLocked: locked));
  }

  /// 固定侧边栏大小（§6.0 / §9 第 11 条）：把此刻生效的宽高冻成数字一起落盘。
  ///
  /// 宽高由 UI 层算好传进来——只有它知道当前屏宽与可用高度，冻的才是"此刻
  /// 看到的那块"；锁上后换屏宽、横竖屏都不再按默认公式变。纯 Dart 侧的事：
  /// 悬浮窗是全屏透明窗口、面板尺寸由 [ResizablePanel] 自持，不必过通道。
  Future<void> lockPanelSize({required double width, required double height}) =>
      updateSettings(_settings.copyWith(
        panelWidth: width,
        panelHeight: height,
        panelSizeLocked: true,
      ));

  /// 解锁面板尺寸：只清开关，冻住的数值留着——解锁后还能从那个尺寸接着拖。
  Future<void> unlockPanelSize() =>
      updateSettings(_settings.copyWith(panelSizeLocked: false));

  /// 装配点注入：把手热区宽度（安卓原生；桌面无此能力 = null）。
  Future<bool> Function(int widthDp)? handleHotWidthControl;

  /// 把手热区宽度（§6.0 / §9 第 10 条）：与 [setHandleLocked] 同一套路——先推给
  /// 原生（系统级把手的窗口宽度和手势排除区都要跟着改），再落 settings.json。
  /// 应用内把手不需要通道：它就在这个 isolate 里读设置重建。
  Future<void> setHandleHotWidth(int widthDp) async {
    await handleHotWidthControl?.call(widthDp);
    await updateSettings(_settings.copyWith(handleHotWidth: widthDp));
  }

  /// 装配点注入：把手开关（安卓原生；桌面无此能力 = null）。
  Future<bool> Function(bool enabled)? overlayHandleControl;

  // ---- 定期挑（决议 8：每天独立随机；手动挑过的日子自动挑让位）----

  Future<void> maybePickForToday() async {
    final s = _settings;
    if (!s.pickEnabled) return;
    // 无排序档不跑：散件本来就整段在今日页 ⑥，再挑一件只是同一堆里换个位置。
    // 不记 `last_pick_date`——切回标准档时按间隔照常挑（不会因为"这几周
    // 没挑过"而记账错乱）。
    if (s.scheduleMode.isManual) return;
    final mark = dayMark(DateTime.now());
    if (s.lastPickDate != null) {
      final last = DateTime.tryParse('${s.lastPickDate!}T00:00:00');
      if (last != null) {
        final elapsed =
            DateTime.tryParse('${mark}T00:00:00')!.difference(last).inDays;
        if (elapsed < s.pickIntervalDays) return;
      }
    }
    // 今日已有被挑件（手动挑过）→ 自动挑让位，只记账。
    final already =
        service.tasks.any((t) => !t.isCompleted && t.pickedForDate == mark);
    if (already) {
      await updateSettings(s.copyWith(lastPickDate: mark));
      return;
    }
    final pool = service.tasks
        .where((t) =>
            !t.isCompleted &&
            t.type == TaskType.flex &&
            t.deadline == null &&
            // 挂起中的件已经在今日页最顶（决议 47），再挑一件等于当天的挑次白费：
            // 它不会出现在 ⑤，而别的散件也没被挑上来。
            !t.isInProgress)
        .toList();
    if (pool.isEmpty) return;
    final pick = pool[Random().nextInt(pool.length)];
    await service.pickForToday(pick.id, origin: EventOrigin.system);
    await updateSettings(_settings.copyWith(lastPickDate: mark));
  }

  // ---- 只读查询 ----

  ScheduleResult? get schedule => service.lastSchedule;

  List<Task> get tasks => service.tasks;

  Task? taskById(String id) => service.byId(id);

  WorkTimeRule get workRule => service.workRule;

  List<String> get warnings => service.warnings;

  String? get nextTaskTitle {
    final id = service.lastSchedule?.nextTaskId;
    return id == null ? null : service.byId(id)?.title;
  }

  int get infeasibleCount => service.lastSchedule?.infeasibleTaskIds.length ?? 0;

  // ---- 命令（转发；UI 刷新由领域事件驱动）----

  Future<void> refresh() async {
    // 主线也在这条通路上重读：文件监听只知道"目录里有 .md 变了"，
    // 主引擎与悬浮引擎都靠它把 `主线.md` 的改动捞回来。
    try {
      await mainlineService?.load();
    } catch (_) {
      // 读失败保留上次内存态（顶栏宁可不更新，也别闪成空）
    }
    try {
      await logBookService?.load();
    } catch (_) {
      // 记录同理：读失败保留上次内存态（记录页宁可不更新，也别闪成空）
    }
    // 编排同理（`编排.md` 与 `主线.md` 是同一类：整份由应用维护）。
    try {
      await planService?.load();
    } catch (_) {
      // 读失败保留上次内存态
    }
    await _loadDailyRecords();
    // 支线同理（`支线.md` 也是整份由应用维护的那一类）。
    try {
      await branchService?.load();
    } catch (_) {
      // 读失败保留上次内存态
    }
    await service.refreshSchedule();
    await _recordDayHistory();
  }

  Future<void> complete(String id) => service.completeTask(id);

  /// 恢复未完成（撤销一次完成；已完成页的兜底动作，ui 文档 §6.7）。
  Future<void> reopenTask(String id) => service.reopenTask(id);

  Future<void> snooze(String id, {required int minutes}) =>
      service.snoozeTask(id, minutes: minutes);

  /// 绝对档位推迟（明早 9 点 / 自选；决议 26：原样响）。
  Future<void> snoozeUntil(String id, {required DateTime until}) =>
      service.snoozeUntil(id, until: until);

  Future<void> snoozeToNextWindow(String id) =>
      service.snoozeToNextWindow(id);

  Future<void> logWork(String id, {required int minutes}) =>
      service.logWork(id, minutes: minutes);

  Future<void> pinToTop(String id) => service.pinToTop(id);

  /// 逐任务闹钟开关（§7.0）：这一件的时点提醒要不要升级成全屏持续响铃。
  Future<void> setTaskAlarm(String id, {required bool enabled}) =>
      service.setTaskAlarm(id, enabled: enabled);

  Future<void> pickForToday(String id) => service.pickForToday(id);

  Future<void> returnToPool(String id) => service.returnToPool(id);

  /// 散件的家（无排序档）：`pool` = 搬到池子散件段，`false` = 搬回今日页 ⑥。
  Future<void> setLooseHome(String id, {required bool pool}) =>
      service.setLooseHome(id, pool: pool);

  /// 池子拖拽后的整段重排（决议 14：顺序持久化）。批量落盘 + 一次重锚——
  /// 逐条写会让中间态被渲染出来，表现为清单闪动。
  Future<void> setPoolOrders(List<String> orderedIds) =>
      service.setPoolOrders(orderedIds);

  /// 今日截止型组拖拽落位（标准档，决议 9）：整段重写插队时刻，一次落盘。
  Future<void> setPinnedStack(List<String> orderedIds) =>
      service.setPinnedStack(orderedIds);

  /// 挂起进行开关（v1.18 决议 47）：长期散件顶置今日页最顶的挂起组。
  /// `false` = **今天做过**（今天这一挂结束，次日自动挂回来，见 [stopDailyInProgress]）。
  Future<void> setInProgress(String id, {required bool enabled}) =>
      service.setInProgress(id, enabled: enabled);

  /// 『不再每日挂起』（决议 47）：彻底退出挂起组，明天也不回来。
  Future<void> stopDailyInProgress(String id) =>
      service.stopDailyInProgress(id);

  /// 挂起组拖拽后的整段重排（决议 47）：整段重写挂起时刻，一次落盘。
  Future<void> setInProgressStack(List<String> orderedIds) =>
      service.setInProgressStack(orderedIds);

  /// 无排序模式下的拖动定序（决议 43）：整段重编 manual_order，重启保留；
  /// 自动模式下这些序号原样保留、只是不生效。
  Future<void> setManualOrder(List<String> orderedIds) =>
      service.setManualOrder(orderedIds);

  List<Task> get abandonedTasks => service.abandonedTasks;

  Future<void> abandonTasks(List<String> ids) => service.abandonTasks(ids);

  Future<void> restoreAbandonedTasks(List<String> ids, {bool undo = false}) =>
      service.restoreAbandonedTasks(ids, undo: undo);

  Future<void> deleteTask(String id) => service.deleteTask(id);

  /// 批量命令（多选，ui 文档 §10#23）：一次落盘一个事件一次重算，
  /// 不逐条转发单条命令（那会让清单一条条闪）。
  Future<void> completeTasks(List<String> ids) => service.completeTasks(ids);

  Future<void> restoreTask(String id) async {
    await service.restoreTask(id);
    await refreshTrash();
  }

  Future<void> purgeTrash() async {
    await service.purgeTrash();
    await refreshTrash();
  }

  /// 彻底删除回收站里的某一条（真删，不可恢复）。
  Future<void> purgeTask(String id) async {
    await service.purgeTask(id);
    await refreshTrash();
  }

  /// 整理内核属性目录，返回删掉的孤儿副本数（设置页按钮用）。
  Future<int> pruneKernelFiles() => service.pruneKernelFiles();

  Future<Task> createTask({
    required String title,
    TaskType type = TaskType.flex,
    DateTime? deadline,
    int? estimatedWorkMinutes,
    int importance = 3,
    String description = '',
  }) {
    return service.createTask(
      title: title,
      type: type,
      deadline: deadline,
      estimatedWorkMinutes: estimatedWorkMinutes,
      importance: importance,
      description: description,
    );
  }

  Future<Task> updateTask(
    String id, {
    String? title,
    DateTime? deadline,
    bool clearDeadline = false,
    int? estimatedWorkMinutes,
    int? importance,
    String? description,
    TaskType? type,
    bool clearWork = false,
  }) {
    return service.updateTask(
      id,
      title: title,
      deadline: deadline,
      clearDeadline: clearDeadline,
      estimatedWorkMinutes: estimatedWorkMinutes,
      importance: importance,
      description: description,
      type: type,
      clearWork: clearWork,
    );
  }

  void clearReminder() {
    _lastReminder = null;
    notifyListeners();
  }

  /// 通知上的"完成"等快捷动作（§7.2；安卓按钮/被杀后补做都走这里）。
  Future<void> handleReminderAction(String actionId, String taskId) async {
    final task = service.byId(taskId, includeAbandoned: true);
    if (task == null || task.isAbandoned) {
      _pendingNotice = task == null ? '已删除，可在回收找回' : '任务已废弃，可在已完成页恢复';
      notifyListeners();
      return;
    }
    switch (actionId) {
      case 'done':
        await complete(task.id);
        _pendingNotice = '已从通知完成「${task.title}」';
      case 'snooze1h':
        await snooze(task.id, minutes: 60);
        _pendingNotice = '已推迟 1 小时「${task.title}」';
    }
    notifyListeners();
  }

  /// 定位到一件任务（§7.2 定位边界：今日高亮 / 池子高亮 / 已完成页高亮 /
  /// 已删除 toast）。宿主是悬浮面板壳（`_applyFocus` 读 [focusPage]）与
  /// 反向通道；App 壳本身只会在 `expandOverlay` 成功时才把用户送进面板。
  ///
  /// 返回 false = 这一件已经不在了（只发提示，没有可翻的页）；调用方别拿
  /// [focusPage] 当目标——那是上一次定位留下的值。
  bool locateTask(String taskId) {
    final task = service.byId(taskId, includeAbandoned: true);
    if (task == null) {
      _pendingNotice = '已删除，可在回收找回';
    } else if (task.isCompleted || task.isAbandoned) {
      _focusedTaskId = taskId;
      _focusPage = PanelPage.completed.index;
      final status = task.isAbandoned ? '已废弃' : '已完成';
      _pendingNotice = '已定位到「${task.title}」（$status）';
    } else {
      final inToday = todayView;
      final inTodayList = [
        ...inToday.inProgress,
        ...inToday.overdue,
        ...inToday.fixed,
        ...inToday.pinned,
        ...inToday.flex,
        ...inToday.routines,
        if (inToday.picked != null) inToday.picked!,
      ].any((t) => t.id == taskId);
      _focusedTaskId = taskId;
      _focusPage = inTodayList ? PanelPage.today.index : PanelPage.pool.index;
      _pendingNotice = '已定位到「${task.title}」';
    }
    notifyListeners();
    return task != null;
  }

  /// 面板里翻到指定页（反向通道的 `page` 参数）。没有具体条目可高亮。
  ///
  /// 只有悬浮面板壳消费它（翻自己的 `PageController`）；App 壳里四页不存在。
  void requestPanelPage(PanelPage page) {
    _focusPage = page.index;
    _panelPageRequest++;
    notifyListeners();
  }

  /// 面板里的日签定位：翻今日页，并让日期行下面那一行高亮一次。
  ///
  /// 不是今天（或日期认不出）只落今日页、不设高亮；`noteRowVisible == false`
  /// 时 TodayPanel 也拿不到那一行，它会自己把 focus 清掉。
  void locateNoteDay(DateTime day) {
    _focusPage = PanelPage.today.index;
    if (isSameDay(day, DateTime.now())) {
      _focusedNoteDay = dayMark(day);
    }
    notifyListeners();
  }

  /// 高亮用完了：TodayPanel 在动画结束后调它。
  void clearNoteFocus() {
    if (_focusedNoteDay == null) return;
    _focusedNoteDay = null;
    notifyListeners();
  }

  /// 只重读记录册（面板展开 / 收到定位时用）。
  ///
  /// 两个引擎各持一份 `记录.md`：面板里刚写的那句话，主引擎要立刻看见。
  /// 读失败保留内存态（与 [refresh] 同一条降级）。
  Future<void> reloadLogBook() async {
    try {
      await logBookService?.load();
    } catch (_) {
      // 保留上次内存态
    }
    notifyListeners();
  }

  String? consumeNotice() {
    final n = _pendingNotice;
    _pendingNotice = null;
    return n;
  }

  void clearFocus() {
    if (_focusedTaskId == null) return;
    _focusedTaskId = null;
    notifyListeners();
  }

  /// 悬浮窗把用户送进应用（"打开设置"）：App 壳落到设置屏。
  void openSettingsPage() {
    _settingsOpenRequest++;
    notifyListeners();
  }

  /// 侧边栏里点『编辑规则』：App 壳落设置屏并定位到该规则（决议 23）。
  ///
  /// 悬浮窗宿主（系统级面板）不是应用主体，本地没有设置页可翻——
  /// 装配点给它注入 [onOpenSettingsRequested]，改成"打开应用并定位"。
  void focusRoutineInSettings(String routineId) {
    _settingsFocusRoutineId = routineId;
    _settingsOpenRequest++;
    notifyListeners();
    onOpenSettingsRequested?.call(routineId);
  }

  /// 装配点注入：悬浮窗宿主要求"打开应用设置页并定位到该规则"。
  void Function(String routineId)? onOpenSettingsRequested;

  void clearSettingsFocus() {
    if (_settingsFocusRoutineId == null) return;
    _settingsFocusRoutineId = null;
    notifyListeners();
  }
}
