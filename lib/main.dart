import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'application/branch_service.dart';
import 'application/daily_digest.dart';
import 'application/daily_note.dart';
import 'application/event_log.dart';
import 'application/logbook_service.dart';
import 'application/mainline_service.dart';
import 'application/notification_window.dart';
import 'application/plan_service.dart';
import 'application/reminder_dispatcher.dart';
import 'application/routine_service.dart';
import 'application/shell_capabilities.dart';
import 'application/speednote_service.dart';
import 'application/task_service.dart';
import 'application/today_view.dart';
import 'domain/plan.dart';
import 'domain/time_context.dart';
import 'platform/android_adapters.dart';
import 'platform/app_adapters.dart';
import 'platform/desktop_adapters.dart';
import 'platform/lan_sync.dart';
import 'repository/markdown_branch_repository.dart';
import 'repository/markdown_logbook_repository.dart';
import 'repository/markdown_routine_repository.dart';
import 'repository/markdown_mainline_repository.dart';
import 'repository/markdown_plan_repository.dart';
import 'repository/markdown_speednote_repository.dart';
import 'repository/markdown_task_repository.dart';
import 'scheduler/scheduler_registry.dart';
import 'scheduler/slack_priority_scheduler.dart';
import 'scheduler/slack_scheduler.dart';
import 'ui/app_controller.dart';
import 'ui/app_locale.dart';
import 'ui/shells/android_shell.dart';
import 'ui/shells/desktop_shell.dart';
import 'ui/theme.dart';

/// **不要删这一行**：系统级悬浮面板跑在原生前台服务的第二个 Flutter 引擎里，
/// 入口是 `overlay_main.dart` 的 `overlayMain`（@pragma('vm:entry-point')）。
/// Dart 只编译从 main.dart **可达**的库——这里 export 一下，那个库才会进 kernel；
/// 否则原生侧解析 entrypoint 会直接失败：
/// `Dart_LookupLibrary: library 'package:qixing/overlay_main.dart' not found`。
/// （原生两种解析形式都试：先显式库 URI，再纯函数名——export 让两者都成立。）
export 'overlay_main.dart';

/// 组装点（§5.3）：全项目唯一允许问"当前是什么平台"和挑选具体实现的地方。
/// 平台能力全部走插座：安卓 = 原生适配器（系统闹钟/通知/权限/目录选择），
/// 桌面 = Timer 闹钟 + 应用内弹窗回流。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final isAndroid = Platform.isAndroid;

  // 任务目录与引导配置：与悬浮窗引擎共用同一份解析（platform/app_adapters.dart）。
  final resolved = await resolveTaskDir();
  final taskDir = resolved.taskDir;
  final bootstrap = resolved.bootstrap;
  final repo = MarkdownTaskRepository(taskDir);

  // 局域网同步（§4.4）：纯 dart:io 实现，**只挂主引擎**（悬浮引擎没有写入
  // 职责，主机服务也只需一份）。"上次握手清单"放应用支持目录——任务目录
  // 本身是要同步的内容，不能把同步状态也同步过去。
  final sync = LanSyncAdapter(taskDir: taskDir, stateDir: resolved.supportDir);

  // 具体算法在这里选择（application 不 import 具体实现，§2）。
  // v1.9：**默认 = 时间裕度优先**（`priority = risk × importance`）；旧 `slack.v1`
  // 一起注册，供对照与影子运行用。乘数里的 importance 由设置『问重要度』控制
  // （关掉时 TaskService 传 weightImportance: false，乘数取 1）。
  final registry = SchedulerRegistry(
    schedulers: [const SlackPriorityScheduler(), const SlackScheduler()],
    defaultId: SlackPriorityScheduler.defaultId,
  );

  final service = TaskService(
    repo: repo,
    scheduler: registry.defaultScheduler,
    // 工时日历是设置项（v1.26），而设置是异步读的：先按默认值起来，
    // `controller.bootstrap()` 读完设置后经 onWorkRuleChanged 换成用户那份。
    workRule: WorkTimeRule.standard,
  );
  await service.refreshSchedule();

  // 周期任务规则（routines.md，决议 10）与当天实例生成（决议 5）。
  final routineService = RoutineService(
    repo: MarkdownRoutineRepository(taskDir),
    tasks: service,
  );
  await routineService.load();
  await routineService.generateTodayInstances();

  // 主线（§6.9）：与任务、周期两套都不相交的第三份数据，住在 `主线.md`。
  // 读失败不阻塞启动（顶栏先显示『＋ 新建主线』，回前台再读一次）。
  final mainlineService = MainlineService(
    repo: MarkdownMainlineRepository(taskDir),
  );
  await mainlineService.load();

  // 记录册（panels/record.md）：另一份数据（`记录.md`）。**与主线不相交**——没有主线
  // 也照写，归档主线不改它一行。读失败不阻塞启动（记录页先空着）。
  final logBookService = LogBookService(repo: MarkdownLogBookRepository(taskDir));
  await logBookService.load();

  // 今日编排（§6.11）：第四份数据（`编排.md`），与任务、周期、主线都不相交。
  // 读失败不阻塞启动（时间轴先空着，回前台再读一次）。
  final planService = PlanService(repo: MarkdownPlanRepository(taskDir));
  await planService.load();
  // 每日循环（panels/plan.md『每日循环』）：今天和明天没有段就照模板落一份。
  // 放在启动这一趟里，`landOnPlanForToday` 才认得出"今天已经排过"。
  await planService.ensureRepeatAround(DateTime.now());

  // 支线（§6.12）：第五份数据（`支线.md`），条目是任务 id 的引用。标题由服务在
  // 落盘时按任务的实时值重写——application 层不认识 TaskService，靠这个函数注入。
  final branchService = BranchService(
    repo: MarkdownBranchRepository(taskDir),
    titleOf: (id) => service.byId(id)?.title,
  );
  await branchService.load();

  // 速记（§6.13）：第六份数据（`速记.md`），一条速记一个标签页。与前面五份都不
  // 相交——不产生任务、不进调度。读失败不阻塞启动（标签栏先空着，打开时再读）。
  final speedNoteService =
      SpeedNoteService(repo: MarkdownSpeedNoteRepository(taskDir));
  await speedNoteService.load();

  // 交付层（§4.2/§4.3）：安卓走自建原生适配器；桌面用前台适配器
  // （Timer 闹钟 + 应用内弹窗回流）。
  //
  // `controller` 先声明、后构造：闹钟适配器要在**挂闹钟那一刻**读响铃时长
  // （`alarm_ring_seconds`），而设置是控制器读完盘才有的——这个闭包只在
  // `dispatcher.start()` 之后被调用，那时 controller 早已到位。
  late final AppController controller;
  final bridge = isAndroid ? AndroidNativeBridge() : null;
  final alarm = bridge != null
      ? AndroidAlarmPort(
          bridge,
          ringSeconds: () => controller.settings.alarmRingSeconds,
        )
      : TimerAlarmPort();
  final notifications = bridge != null
      ? AndroidNotificationPort(bridge, lookup: service.byId)
      : StreamNotificationPort();
  // 持续响铃（§7.2）：只有安卓有这条通道；桌面注入 null，分发器就只投通知。
  final ring = bridge != null
      ? AndroidAlarmRingPort(bridge, lookup: service.byId)
      : null;
  final permissions =
      bridge != null ? AndroidPermissionPort(bridge) : GrantedPermissionPort();
  final folderPicker = bridge != null
      ? AndroidFolderPickerPort(permissions as AndroidPermissionPort, bridge)
      : DesktopFolderPickerPort();

  late final ReminderDispatcher dispatcher;
  controller = AppController(
    service: service,
    taskDir: taskDir,
    routineService: routineService,
    mainlineService: mainlineService,
    logBookService: logBookService,
    planService: planService,
    branchService: branchService,
    speedNoteService: speedNoteService,
    settingsPort: FileSettingsPort(taskDir),
    bootstrapPort: bootstrap,
    permissions: permissions,
    folderPicker: folderPicker,
    // 壳能力表（ui-interaction §9 / arch §5.1）：安卓是贴屏悬浮壳，桌面是普通
    // 窗口——设置页据此把"这套壳没有的东西"整行裁掉，UI 自己不判断平台。
    caps: isAndroid
        ? ShellCapabilities.overlayShell
        : ShellCapabilities.plainWindow,
    onWindowsChanged: (rule) => dispatcher.updateWindows(rule),
    onRingSecondsChanged: (seconds) => dispatcher.updateRingSeconds(seconds),
    onScheduleModeChanged: (mode) => service.updateScheduleMode(mode),
    onWorkRuleChanged: (rule) => service.updateWorkRule(rule),
    onDailyReminderChanged: (enabled, minutes) =>
        dispatcher.updateDaily(enabled: enabled, minutes: minutes),
    onNoteReminderChanged: (enabled, minutes) =>
        dispatcher.updateNote(enabled: enabled, minutes: minutes),
    notificationSurface: notifications.shown,
  );
  // 灵感文件路径随设置实时生效（读写同一篇 Markdown 的正文段）。
  controller.notesPort =
      FileNotesPort(() => controller.settings.notesPath);
  // 局域网同步（§4.4）：本机名进 UDP 广播与冲突存档文件名。
  controller.attachSync(sync, Platform.localHostname);
  // 系统级贴屏把手（安卓原生；桌面无此能力）。**恒开**，没有开关：
  // 启动时拉一次；之后授予权限 / 回前台由原生侧自己恢复，App 只刷新"面板可用"的判据。
  controller.overlayHandleControl =
      bridge == null ? null : (enabled) => bridge.setOverlayHandle(enabled);
  // 应用 → 面板的反向通道（delivery.md）：通知与 App 内的任务行都靠它把面板
  // 拉出来并定位；桌面没有悬浮面板，保持 null（expandOverlay 恒 false）。
  controller.panelExpander = bridge?.expandOverlay;
  // 厂商后台保活设置页（国产 ROM 的自启动 / 后台运行没有标准权限可申请）。
  controller.backgroundSettingsOpener =
      bridge == null ? null : () => bridge.openBackgroundSettings();
  // 把手位置上锁（§6.0）：桌面无系统级把手 = null，设置项只落 settings.json。
  controller.handleLockControl =
      bridge == null ? null : (locked) => bridge.setHandleLocked(locked);
  // 把手热区宽度（§6.0 / §9 第 10 条）：同上，桌面 = null。
  controller.handleHotWidthControl =
      bridge == null ? null : (dp) => bridge.setHandleHotWidth(dp);
  // 版本号（§9 第 14 条）：安卓原生读安装包元数据；桌面那张关于卡整块不摆，
  // 不去问平台（也不为它引插件）。
  controller.appVersionReader = bridge?.appVersion;

  dispatcher = ReminderDispatcher(
    service: service,
    alarm: alarm,
    notifications: notifications,
    // 编排是第三个提醒源：条目到点发一条静音消息（决定卡 2026-10-29-plan-reminder）。
    // 只挂主引擎——悬浮引擎没有自己的站点表。
    plans: planService,
    // 持续响铃（§7.2）：桌面 null，只投通知。
    ring: ring,
    windows: NotificationWindowRule.defaultRule,
    ringSeconds: controller.settings.alarmRingSeconds,
    // 每日收尾（决定卡 2026-11-26）：默认开、18:00；bootstrap 后再按设置推一次。
    dailyReminderEnabled: controller.settings.dailyReminderEnabled,
    dailyReminderMinutes: controller.settings.dailyReminderMinutes,
    // 日签（决定卡 2026-11-28）：第五源要读"那天写了没有"，写完整份册子会自己重排。
    logbook: controller.logBookService,
    noteReminderEnabled: controller.settings.noteReminderEnabled,
    noteReminderMinutes: controller.settings.noteReminderMinutes,
  );

  // 原生事件回流：通知按钮（含应用被杀后补做）、点通知定位、把手拖出、
  // 悬浮面板的"进应用"请求。
  //
  // 点通知一律先走反向通道（delivery.md）：面板就地展开并定位；只有
  // `expandOverlay` 回 false（没权限 / 服务起不来）才回落到抽屉。
  Future<void> openFromNotification(String tapped) async {
    if (isPlanReminderId(tapped)) {
      // 编排条目没有任务 id，按任务定位只会得到"已删除"。
      if (await controller.expandOverlay(page: 'plan')) return;
      controller.openPlanFromNotification();
      return;
    }
    if (isDailyDigestId(tapped)) {
      // 收尾提醒没有任务：落到今日清单，不定位具体某一件。
      if (await controller.expandOverlay(page: 'today')) return;
      controller.openTodayFromNotification();
      return;
    }
    if (isNoteStationId(tapped)) {
      final day = dailyNoteDayOf(tapped);
      final mark = day == null ? null : dayMark(day);
      // 认不出日期就只落今日页；认得出就带上那一天，让面板高亮那一行。
      if (await controller.expandOverlay(
        focusNoteDay: mark,
        page: mark == null ? 'today' : null,
      )) {
        return;
      }
      controller.openTodayFromNotification();
      return;
    }
    if (await controller.expandOverlay(focusTaskId: tapped)) return;
    controller.locateTask(tapped);
  }

  bridge?.events.listen((event) {
    switch (event['type']) {
      case 'action':
        controller.handleReminderAction(
          event['actionId'] as String? ?? '',
          event['taskId'] as String? ?? '',
        );
      case 'notificationTap':
        unawaited(openFromNotification(event['taskId'] as String? ?? ''));
      case 'overlayHandleOpened':
        {
          // 原生降级：面板的引擎/窗口起不来，改走抽屉。事件带着这一轮的定位，
          // 别把它丢成"只打开默认页"。
          // `legacy` = 升级前的旧 PendingIntent（只表示"打开应用内面板"），
          // 不代表面板坏了，不参与"不可用"的判定。
          if (event['legacy'] != true) controller.markPanelUnavailable();
          final taskId = event['taskId'] as String?;
          final noteDay = event['noteDay'] as String?;
          final page = event['page'] as String?;
          if (taskId != null && taskId.isNotEmpty) {
            controller.locateTask(taskId);
          } else if (noteDay != null && noteDay.isNotEmpty) {
            final day = DateTime.tryParse('${noteDay}T00:00:00');
            if (day != null) {
              controller.locateNoteDay(day);
            } else {
              controller.openTodayFromNotification();
            }
          } else if (page == 'plan') {
            controller.openPlanFromNotification();
          } else if (page == 'today') {
            controller.openTodayFromNotification();
          } else {
            controller.requestOpenPanel();
          }
        }
      case 'overlayHandleFailed':
        // 把手视图挂不上：没有悬浮入口了，把抽屉露出来（ui-interaction §10）。
        controller.markPanelUnavailable();
      case 'panelCollapsed':
        // 面板可能刚写过任务 / 记录 / 编排：主引擎重读一遍，首页/各清单立刻看见
        // （app-home.md 的跨引擎口径；文件监听在个别 ROM 上不可靠）。
        unawaited(controller.refresh());
      case 'openSettings':
        controller.openSettingsPage();
      case 'focusRoutine':
        final id = event['routineId'] as String? ?? '';
        if (id.isNotEmpty) controller.focusRoutineInSettings(id);
    }
  });

  await controller.bootstrap(); // 设置 + 周期实例 + 定期挑（system 订阅者语义）
  await dispatcher.start();
  await dispatcher.updateWindows(controller.notificationWindowRule);
  await dispatcher.updateDaily(
    enabled: controller.settings.dailyReminderEnabled,
    minutes: controller.settings.dailyReminderMinutes,
  );
  await dispatcher.updateNote(
    enabled: controller.settings.noteReminderEnabled,
    minutes: controller.settings.noteReminderMinutes,
  );

  // 操作流水（决议 37）：`log` 数据单独一个文档 `.gtd/log.md`，append-only。
  // 走事件流订阅者（§3.3），不碰 TaskService。
  //
  // **只在主引擎挂**：悬浮面板跑在第二个引擎里，两个引擎都挂会把同一件事记两遍
  // （§4.2 的边界精神——交付/观察类构件归主引擎）。
  EventLog(
    port: FileEventLogPort(taskDir),
    tasks: () => service.tasks,
  ).attach(service.events);
  AppColors.applyPreset(controller.themePreset);
  await bridge?.markReady(); // 取回应用被杀期间入队的事件
  // 贴屏把手**恒开**（§6.0）：启动就把原生那套拉起来。设置页里没有开关；
  // 拉不起来（没给悬浮窗权限 / 系统拒绝前台服务）= 没有悬浮入口，把抽屉露出来。
  final handleReady = await controller.ensureOverlayHandle();
  // 桌面没有悬浮壳（bridge == null），别把"没有这个能力"当成"面板坏了"。
  if (bridge != null && !handleReady) controller.markPanelUnavailable();

  controller.startTicking(); // 前台兜底轮询（C2：只在到点后重锚 + 跨日生成）
  // Obsidian 手改实时回流（事件驱动重锚）；watch() 返回 null 时
  // （安卓 SAF 等）降级为"回到前台刷新"。
  repo.watch()?.listen((_) => controller.refresh());

  // 回到前台：刷新 + 补当天周期实例（附录 B 的降级路径）。
  final lifecycle = _LifecycleBridge(controller);
  WidgetsBinding.instance.addObserver(lifecycle);

  runApp(GtdTodoApp(controller: controller));
}

/// 生命周期桥：回到前台刷新（附录 B：SAF 无文件监听时的降级）+ 补当天实例。
class _LifecycleBridge with WidgetsBindingObserver {
  final AppController controller;

  _LifecycleBridge(this.controller);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      controller.onResumed();
    }
  }
}

class GtdTodoApp extends StatelessWidget {
  final AppController controller;

  const GtdTodoApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    // 主题预设 / 明暗模式切换 → 整体重建（AppColors.accent 是进程内当前强调色；
    // themeMode 直接读设置，深色底与语义色都在 ThemeData 里）。
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final preset = controller.themePreset;
        AppColors.applyPreset(preset);
        return MaterialApp(
          title: '启行',
          locale: appLocale,
          supportedLocales: appSupportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          theme: buildAppTheme(Brightness.light, preset: preset),
          darkTheme: buildAppTheme(Brightness.dark, preset: preset),
          themeMode: controller.themeMode,
          home: Platform.isAndroid
              ? AndroidShell(controller: controller)
              : DesktopShell(controller: controller),
        );
      },
    );
  }
}
