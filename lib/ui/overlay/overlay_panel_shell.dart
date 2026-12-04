import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../app_controller.dart';
import '../app_surface.dart';
import '../dialogs/calendar_dialog.dart';
import '../motion.dart';
import '../panel_pages.dart';
import '../panels/side_panel.dart';
import 'overlay_bridge.dart';
import 'quick_note_morph.dart';

/// 悬浮面板的宿主：展开 = 画遮罩 + 面板；收起 = 什么都不画（只剩原生把手）。
class OverlayPanelShell extends StatefulWidget {
  final AppController controller;
  final OverlayBridge bridge;

  const OverlayPanelShell({
    super.key,
    required this.controller,
    required this.bridge,
  });

  @override
  State<OverlayPanelShell> createState() => _OverlayPanelShellState();
}

class _OverlayPanelShellState extends State<OverlayPanelShell>
    with TickerProviderStateMixin {
  /// 起手页 = 设置里的默认页（§9 第 12 条）。装配点在装配完核心（含设置）之后
  /// 才建这个宿主，所以构造时读到的就是真值，没有"先落今日再跳走"的闪。
  ///
  /// 但 `initialPage` 是建控制器那一刻定死的：设置里改过默认页之后它不会跟着
  /// 变，而收起时 PageView 会被拆掉、拖出来是重新挂上的——于是跟手拖出的那几帧
  /// 落在**老**默认页上，直到松手补满广播 expanded 才被 [_landOnDefaultPage]
  /// 纠正（现象：拖的时候是今日清单，一松手变任务池）。所以拖动起手时要
  /// [_syncLandingPage] 一次。
  late PageController _pageCtrl;
  StreamSubscription<OverlayWindowState>? _stateSub;
  StreamSubscription<OverlayDragEvent>? _dragSub;

  bool _expanded = true; // 原生 notifyReady 后会立刻纠正
  bool _dockedRight = true;

  /// 快记态（§6.8）：方块跟手，面板在同一个窗口内淡出。
  Rect? _quickReturnBounds;
  bool get _quickDrag => _quickReturnBounds != null;

  bool _quickOpen = false;
  bool get _quickActive => _quickDrag || _quickOpen;

  /// 跟手坐标单独通知方块，拖动时无需重建背后的面板。
  final _quickPosition = ValueNotifier(Offset.zero);
  Rect? _quickReturningBounds;
  late final AnimationController _quickMorph;

  Rect? _reportedPanelBounds;

  /// 原生把手的中心 Y（逻辑像素）：面板垂直居中于它（§6.0）；null = 贴顶。
  double? _handleCenterY;

  /// 跟手拉开进度：null = 没在拖；0 = 滑出屏外，1 = 全展开。
  /// 只活在本次展开里——补满后交回 [_expanded]，滑回后置 null。
  double? _dragProgress;

  /// 原生是否把面板窗口留在**预热**态（§6.0）。
  ///
  /// 它决定收起之后还要不要留着这棵树：真拉开（progress 来了）就作废，
  /// 原生摘窗口（`panelCooldown`）才回到"没挂"。
  bool _warm = false;

  /// 应用发来、还没落地的"展开并定位"请求（反向通道）。
  ///
  /// 收起时先存着，`state{expanded}` 那一拍再落页：这样能跳过"默认页 + 先亮编排"，
  /// 不会先闪一下别的页。真落地了就清空。
  PanelFocusRequest? _pendingFocus;

  /// 这一轮展开已经带过定位：状态晚到时不要再落默认页/编排。
  ///
  /// 原生是**先发定位、后发状态**，所以通常 `_pendingFocus` 会先拦住；这个标记兜的是
  /// 消息乱序或 focus 已经落地、状态才到的那一拍。收起时清掉。
  bool _skipDefaultLanding = false;

  StreamSubscription<PanelFocusRequest>? _focusSub;
  StreamSubscription<void>? _backSub;

  /// 松手后的补满/滑回动画（剩余越多动得越久，都在 60–220ms 一档）。
  late final AnimationController _settleCtrl;
  bool _settleOpen = false;

  AppController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController(initialPage: defaultPanelPageIndex(_c.settings));
    _c.addListener(_onChange);
    _settleCtrl = AnimationController(
        vsync: this, duration: Motion.base)
      ..addListener(_onSettleTick)
      ..addStatusListener(_onSettleStatus);
    _quickMorph = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) setState(() {});
        if (status == AnimationStatus.dismissed &&
            _quickReturningBounds != null) {
          setState(() => _quickReturningBounds = null);
        }
      });
    _stateSub = widget.bridge.states.listen((s) {
      if (!mounted) return;
      final wasExpanded = _expanded;
      setState(() {
        _expanded = s.expanded;
        _dockedRight = s.dockedRight;
        _handleCenterY = s.handleCenterY;
        if (!s.expanded) {
          // 收起 = 跟手/快记都结束（原生已经摘窗口，别留着残影）。
          _quickReturnBounds = null;
          _quickReturningBounds = null;
          _quickOpen = false;
          _dragProgress = null;
          // 这一轮定位结束：下次展开不落回上一条通知的目标。
          _pendingFocus = null;
          _skipDefaultLanding = false;
        }
      });
      if (!s.expanded) _quickMorph.reset();
      // 收起 = 这一轮定位看完了：高亮不留到下一次展开。点过一次通知之后，
      // 那条任务不该一直是"刚定位到"的样子（日签那一行也是亮完就清）。
      if (!s.expanded) widget.controller.clearFocus();
      // 每次展开都落一遍默认页：跟手拖出那一路的起手页已由 [_syncLandingPage]
      // 摆对，但原生也可能不经拖动直接广播展开（降级打开 / 通知拉起），
      // 那一路上没有拖动起手——这里兜住。
      // 编排也在这一拍先立起来（§6.11）：等帧后再亮的话，面板的第一帧是今日
      // 清单，随后才被覆盖页盖住——那一下正是"滑出来先看见清单"。
      // **带定位的展开例外**：通知/反向通道指定了目标，默认页与编排都要让位，
      // 否则用户点的是"今日"，先闪出来的却是编排。
      if (s.expanded && !wasExpanded) {
        // 不经拖动直接展开（原生的 `expand`）：预热留下的 progress=0 不能留着，
        // 否则面板停在屏外。拖动那一路此刻正跑补满动画，跳过（它自己会收拾）。
        _warm = false;
        if (_dragProgress != null && !_settleCtrl.isAnimating) {
          setState(() => _dragProgress = null);
        }
        if (_pendingFocus != null) {
          _applyFocus();
        } else if (!_skipDefaultLanding) {
          // 手动拉开也要重读一次记录册：文件监听在个别 ROM 上不可靠，而面板
          // 一展开就该看见 App 里刚写的那句（A2 的跨引擎口径）。
          unawaited(_c.reloadLogBook());
          _c.landOnPlanForToday();
          _landOnDefaultPage();
        }
      }
      if (s.expanded) _maybeOnboard();
    });
    _dragSub = widget.bridge.drags.listen(_onDrag);
    _focusSub = widget.bridge.focuses.listen(_onFocus);
    _backSub = widget.bridge.backs.listen((_) => _handleBack());
  }

  @override
  void dispose() {
    _dragSub?.cancel();
    _focusSub?.cancel();
    _backSub?.cancel();
    _stateSub?.cancel();
    _quickPosition.dispose();
    _quickMorph.dispose();
    _settleCtrl.dispose();
    _c.removeListener(_onChange);
    _pageCtrl.dispose();
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
  }

  void _reportPanelBounds() {
    final bounds = FloatingPanel.expandedBounds(
      context,
      _c.settings,
      dockLeft: !_dockedRight,
      anchorCenterY: _handleCenterY,
    );
    if (bounds == _reportedPanelBounds) return;
    _reportedPanelBounds = bounds;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && bounds == _reportedPanelBounds) {
        unawaited(widget.bridge.notifyPanelBounds(bounds));
      }
    });
  }

  /// 落到设置里选的默认页（§9 第 12 条）：用 `jumpToPage`——面板正在跟手/补满，
  /// 再来一道横扫就是两段动作。
  void _landOnDefaultPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageCtrl.hasClients) return;
      _pageCtrl.jumpToPage(defaultPanelPageIndex(_c.settings));
    });
  }

  /// 把控制器的起手页对齐到当前设置（§9 第 12 条）。
  ///
  /// 只在 PageView **没挂上**时换（收起态 / 拖动起手那一瞬）：起手页是
  /// `initialPage` 的一部分，换不了只能换控制器；正开着面板时不动——用户可能
  /// 正看着某一页，改设置不该当场把他甩走。
  void _syncLandingPage() {
    final target = defaultPanelPageIndex(_c.settings);
    if (_pageCtrl.hasClients || target == _pageCtrl.initialPage) return;
    final stale = _pageCtrl;
    _pageCtrl = PageController(initialPage: target);
    stale.dispose();
  }

  /// 系统返回键：**两步收**（§6.9 / §6.11 / §6.13 / §6.14）。
  ///
  /// 两个入口都汇到这里：原生在覆盖窗口上扣下的 `KEYCODE_BACK`
  /// （[OverlayBridge.backs]），以及框架的 `PopScope`——后者只有带 Activity 的壳
  /// 才会被叫到，覆盖窗口上永远不会。
  void _handleBack() {
    if (!mounted) return;
    // 弹层先收：对话框与底部 sheet 是 Navigator 路由，`canPop: false` 拦不住它们。
    // 不在这里显式 pop，返回键会越过弹层直接把整个面板收掉。
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    // 快记输入条：面板这时本来就不在，先摘它。
    if (_quickOpen) {
      unawaited(_closeQuickNote());
      return;
    }
    // 覆盖页开着：返回键只收它，面板留在原地。
    if (widget.controller.speedNoteOpen) {
      unawaited(widget.controller.closeSpeedNote());
      return;
    }
    if (widget.controller.trashOpen) {
      widget.controller.closeTrash();
      return;
    }
    if (widget.controller.planOpen) {
      widget.controller.closePlan();
      return;
    }
    if (widget.controller.mainlineOpen) {
      widget.controller.closeMainline();
      return;
    }
    // 任务池的搜索框是页内的一条（§6.3），不是覆盖页：同样先收它，再按才收面板。
    if (widget.controller.poolSearchOpen) {
      widget.controller.closePoolSearch();
      return;
    }
    _collapse();
  }

  Future<void> _collapse() async {
    // 覆盖页开着就先收它（§6.9 / §6.11 / §6.13）；编辑态由 mainlineCloseGuard
    // 拦一道，速记的编辑态没有守卫——收起即自动保存（closeSpeedNote 会先落盘）。
    await widget.controller.closeMainline();
    await widget.controller.closeSpeedNote();
    widget.controller.closePlan();
    if (!mounted) return;
    setState(() {
      _expanded = false;
      _quickReturnBounds = null;
      _quickReturningBounds = null;
      _quickOpen = false;
    });
    _quickMorph.reset();
    await widget.bridge.collapse();
  }

  // ------------------------------------------------------- 跟手拉开（§6.0）

  /// 原生把手的跟手事件：progress = 手指进度；end = 松手判定（原生说了算）。
  void _onDrag(OverlayDragEvent e) {
    if (!mounted) return;
    if (e is PanelDragProgress) {
      // 面板即将挂上（收起时 PageView 是拆掉的）：先把起手页摆对，跟手拖出来
      // 的第一帧就落在设置里的默认页，别等松手补满才纠（§9 第 12 条）。
      if (_dragProgress == null) {
        _syncLandingPage();
        // 编排同样要先立起来（§6.11）：跟手拖出来的每一帧都该是编排，
        // 不能先让人看见清单。带定位的展开让位给目标页（反向通道）。
        if (_pendingFocus == null && !_skipDefaultLanding) {
          _c.landOnPlanForToday();
        }
      }
      // 真拉开了：预热到此为止（原生那边同时会把 flag 放开）。
      _warm = false;
      setState(() => _dragProgress = _progressFor(e.dx));
    } else if (e is PanelDragEnd) {
      _settle(e.open, velocity: e.velocity);
    } else if (e is PanelWarmup) {
      // 原生在按下把手时就把窗口挂上了（屏外、不接触摸，§6.0）：这里把树建起来，
      // 真拉开时只是现有树上的 setState。准备动作与第一次 progress 完全一致
      // （起手页 + 编排），否则预热出来的树和拖出来的不是同一棵。
      if (_quickActive) return;
      if (_dragProgress != null) return; // 已经在跟手/补满：这一拍不是预热
      _warm = true;
      _syncLandingPage();
      if (_pendingFocus == null && !_skipDefaultLanding) {
        _c.landOnPlanForToday();
      }
      setState(() => _dragProgress = 0);
    } else if (e is PanelCooldown) {
      // 原生摘窗口：树卸掉，下次按下重新预热。补满/滑回的动画里不动它。
      _warm = false;
      if (_quickActive) return;
      if (_settleCtrl.isAnimating) return;
      setState(() => _dragProgress = null);
    } else if (e is QuickNoteStart) {
      _quickPosition.value = e.position;
      setState(() {
        _quickReturnBounds = e.returnBounds;
        _quickReturningBounds = null;
      });
      _quickMorph.duration = Motion.base;
      if (_quickMorph.duration == Duration.zero) {
        _quickMorph.value = 1;
      } else {
        _quickMorph.forward();
      }
    } else if (e is QuickNoteMove) {
      if (_quickDrag) _quickPosition.value = e.position;
    } else if (e is QuickNoteReturn) {
      _quickPosition.value = e.position;
      final duration = Motion.base;
      setState(() {
        // 命中框的一刻侧边栏已恢复跟手，动画只继续画出退场轮廓。
        _quickReturningBounds =
            duration > Duration.zero && _quickMorph.value > 0
            ? _quickReturnBounds
            : null;
        _quickReturnBounds = null;
      });
      if (_quickReturningBounds != null) {
        _quickMorph.duration = duration;
        _quickMorph.reverse();
      } else {
        _quickMorph.reset();
      }
    } else if (e is QuickNoteCancel) {
      setState(() {
        _quickReturnBounds = null;
        _quickReturningBounds = null;
      });
      _quickMorph.reset();
    } else if (e is QuickNoteOpen) {
      _quickPosition.value = e.position;
      setState(() {
        _quickReturnBounds = null;
        _quickReturningBounds = null;
        _quickOpen = true;
      });
      _quickMorph.reset();
    }
  }

  /// 先保存三无任务，成功后再把它的 id 挂到所选支线。
  Future<String?> _quickSubmit(
      String title, ({int index, String name})? branch) async {
    final task = await _c.createTask(title: title);
    if (_c.service.persistFailures
        .any((failure) => failure.startsWith('${task.id}:'))) {
      throw StateError('快记任务未能落盘');
    }
    if (branch == null) return null;
    try {
      await _c.addTaskToBranch(branch.index, task.id, expectedName: branch.name);
      return null;
    } catch (error) {
      debugPrint('快记归入支线失败：${error.runtimeType}');
      return '已入池，归入支线失败。可从任务菜单重试。';
    }
  }

  /// 收输入条时清掉上一次拖动的进度，再让原生恢复把手。
  Future<void> _closeQuickNote() async {
    if (!_quickOpen) return;
    setState(() {
      _quickOpen = false;
      _expanded = false;
      _dragProgress = null;
    });
    await widget.bridge.collapse();
  }

  // ------------------------------------------------- 反向通道：展开并定位（A2）

  /// 每次定位 +1：连点两条通知时只让最后一次落地，先到的那次在 await 后作废。
  int _focusSeq = 0;

  void _onFocus(PanelFocusRequest request) {
    if (!mounted) return;
    _pendingFocus = request;
    // 这一轮展开带定位：状态晚到时别再落默认页/编排。
    _skipDefaultLanding = true;
    // 收起时先存着：等 state{expanded} 那一拍再落页（那边会跳过默认页/编排）。
    if (_expanded || _dragProgress != null) _applyFocus();
  }

  /// 落一次定位：先重读记录册，再按任务 / 日签 / 页翻过去。
  Future<void> _applyFocus() async {
    final focus = _pendingFocus;
    if (focus == null) return;
    _pendingFocus = null;
    final seq = ++_focusSeq;
    // 两个引擎各持一份 `记录.md`：另一个引擎刚写的那句要先捞回来再落页。
    await _c.reloadLogBook();
    if (!mounted || seq != _focusSeq) return;
    // 定位优先于默认页与"今日先亮编排"：覆盖页先收掉，否则目标被盖在下面。
    if (_c.planOpen) _c.closePlan();
    final taskId = focus.taskId;
    final noteDay = focus.noteDay;
    if (taskId != null && taskId.isNotEmpty) {
      if (!_c.locateTask(taskId)) {
        // 已删除：只弹现有提示，不翻页（focusPage 是上一次定位的残值）。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showNotice();
        });
        return;
      }
    } else if (noteDay != null && noteDay.isNotEmpty) {
      final day = _parseDay(noteDay);
      if (day == null) {
        _c.requestPanelPage(PanelPage.today);
      } else {
        _c.locateNoteDay(day);
      }
    } else {
      switch (focus.page) {
        case 'today':
          _c.requestPanelPage(PanelPage.today);
        case 'notes':
          _c.requestPanelPage(PanelPage.notes);
        case 'pool':
          _c.requestPanelPage(PanelPage.pool);
        case 'completed':
          _c.requestPanelPage(PanelPage.completed);
        case 'plan':
          _c.requestPanelPage(PanelPage.today);
          _c.openPlan();
        default:
          _c.requestPanelPage(_c.defaultPanelPage);
      }
    }
    final index = _c.focusPage;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || seq != _focusSeq) return;
      if (_pageCtrl.hasClients && _pageCtrl.page?.round() != index) {
        _pageCtrl.jumpToPage(index);
      }
      _showNotice();
    });
  }

  /// `yyyy-MM-dd` → 当天零点；认不出（含 2 月 31 日这种归一过的）→ null。
  static DateTime? _parseDay(String raw) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    if (m == null) return null;
    final year = int.tryParse(m.group(1)!);
    final month = int.tryParse(m.group(2)!);
    final day = int.tryParse(m.group(3)!);
    if (year == null || month == null || day == null) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  /// 定位产生的提示（已删除 / 已定位到…）：悬浮面板是独立引擎，得自己消费。
  void _showNotice() {
    final notice = _c.consumeNotice();
    if (notice == null || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(notice)));
  }

  /// 尺寸固定后面板内侧把手的**跟手收起**（§6.0）：与上面那条拉开共用同一条
  /// 进度轴——面板滑出量就是 [pull]，所以 progress = 1 − pull/面板宽。
  void _onPanelCollapsePull(double pull) {
    final width =
        panelWidthFor(_c.settings, MediaQuery.of(context).size.width);
    if (width <= 0) return;
    setState(() => _dragProgress = (1 - pull / width).clamp(0.0, 1.0));
  }

  /// 松手：判定缩回就走"滑回"那条路（动画到 0 → 原生摘窗口），否则补满。
  void _onPanelCollapseRelease(bool close) => _settle(!close);

  /// 手指进度 → 面板滑出比例：露多少 = dx / 面板宽（夹 0..1，拖不滑出头）。
  double _progressFor(double dxLogical) {
    final width =
        panelWidthFor(_c.settings, MediaQuery.of(context).size.width);
    if (width <= 0) return 0;
    return (dxLogical / width).clamp(0.0, 1.0);
  }

  /// 松手：从当前进度补满（开）或滑回（关）。
  ///
  /// [velocity] 是原生送来的横向速度（逻辑像素/秒，朝屏内为正）。除以面板宽得到
  /// "每秒推进多少 progress"，交给临界阻尼弹簧当初始速度——甩着松手，面板接着
  /// 那个速度走完；拖到一半停住再松手（速度≈0）仍走固定时长的缓出。
  ///
  /// 用弹簧而不是统一时长，是因为"甩"和"拖到一半放开"本来就该有快慢差别：
  /// 原来两者共用 60–220ms 的缓出，甩得再快也是从该曲线的起点重新起步，
  /// 松手那一帧必然一顿。
  void _settle(bool open, {double velocity = 0}) {
    final start = (_dragProgress ?? (open ? 1.0 : 0.0)).clamp(0.0, 1.0);
    _settleOpen = open;
    final target = open ? 1.0 : 0.0;
    final width =
        panelWidthFor(_c.settings, MediaQuery.of(context).size.width);
    final v = width <= 0 ? 0.0 : (velocity / width).clamp(-10.0, 10.0);
    // 只接"朝目标方向"的速度。反向甩（拖过了又回抽）若照物理算，面板会先退
    // 一段再回来——判定在松手那一刻已经定了，收尾不该再犹豫。
    final grab = v * (target - start).sign > 0 ? v : 0.0;
    _settleCtrl.stop();
    _settleCtrl.value = start;
    if ((start - target).abs() < 0.002 || grab.abs() < 0.05) {
      // 静止松手：没有可接的速度，走缓出。时长下限拉到 120ms——原来 60ms 起，
      // 快拖到头（start≈0.9）松手只剩二十来 dp，几乎是一帧跳过去的。
      _settleCtrl.duration = Motion.settleSweep(start);
      _settleCtrl.animateTo(target, curve: Motion.standard);
      return;
    }
    _settleCtrl.animateWith(SpringSimulation(
      // 临界阻尼（ζ=1）：收到终点即停，不越过、不回弹。初速上限 10 progress/s
      // 远小于 ω 乘剩余距离，正常手势下不会冲过终点。
      const SpringDescription(mass: 1, stiffness: 600, damping: 49),
      start,
      target,
      grab,
      // 判"停下"的阈值放宽到半 dp 级：弹簧的尾巴很长，按默认 1e-3 收，
      // 最后那一个看不见的像素会多爬一百多毫秒，反而显得粘。
      tolerance: const Tolerance(distance: 0.004, velocity: 0.05),
    ));
  }

  void _onSettleTick() {
    if (!mounted || !_settleCtrl.isAnimating) return;
    setState(() => _dragProgress = _settleCtrl.value);
  }

  void _onSettleStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_settleOpen) {
      // 补满：交回 _expanded 驱动（原生已在松手时广播 expanded=true）。
      if (mounted) setState(() => _dragProgress = null);
    } else {
      // 滑回：动画到 0 之后才让原生摘窗口（把手回来）；期间保持 progress=0，
      // 否则面板会闪回全展开。
      _collapseFromDrag();
    }
  }

  /// 滑回屏外后收起：与点遮罩收起同一条路（原生摘窗口 + 广播状态）。
  Future<void> _collapseFromDrag() async {
    widget.controller.closeMainline();
    await widget.controller.closeSpeedNote();
    // 拖出去又拖回来的那一路：拖着的时候已经把编排立起来了，这里收回，
    // 免得下一次拉出来还挂着一块上次没看成的东西。
    widget.controller.closePlan();
    await widget.bridge.collapse();
    // 原生可能把窗口留在预热态（它已经让 Dart 在 progress=0 建好树了）：
    // 那一拍别再把它卸掉，否则下一次拉开又要重建。
    if (mounted && !_warm) setState(() => _dragProgress = null);
  }

  void _maybeOnboard() {
    if (_c.settings.guideSeen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _c.settings.guideSeen) return;
      await showDialog<void>(
          context: context, builder: (_) => const PanelOnboardDialog());
      await _c.updateSettings(_c.settings.copyWith(guideSeen: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    _reportPanelBounds();
    final showPanel = _expanded || _dragProgress != null;
    if (!showPanel && !_quickActive) return const SizedBox.shrink();
    // 透明 Scaffold：SnackBar / 对话框有宿主，背景仍是"下面的 App"。
    // PopScope：面板是全屏窗口，系统返回键应该"收起面板"而不是穿透到下面的 App。
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (showPanel)
              IgnorePointer(
                ignoring: _quickActive,
                // 预热时连贴在屏边的面板阴影也要藏住。
                child: Opacity(
                  opacity: _warm ? 0 : 1,
                  child: AnimatedOpacity(
                    opacity: _quickActive ? 0 : 1,
                    duration: Motion.base,
                    child: FloatingPanel(
                      controller: _c,
                      pageCtrl: _pageCtrl,
                      onCollapse: _collapse,
                      onOpenCalendar: () => showCalendarDialog(context, _c),
                      onOpenSettings: () =>
                          widget.bridge.openApp(target: 'settings'),
                      dockLeft: !_dockedRight,
                      anchorCenterY: _handleCenterY,
                      progress: _dragProgress ?? 1,
                      onCollapsePull: _onPanelCollapsePull,
                      onCollapseRelease: _onPanelCollapseRelease,
                    ),
                  ),
                ),
              ),
            if ((_quickReturnBounds ?? _quickReturningBounds)
                case final bounds?)
              Positioned.fromRect(
                rect: bounds,
                child: IgnorePointer(
                  child: FadeTransition(
                    opacity: _quickMorph.drive(
                      CurveTween(curve: const Interval(0, 0.7)),
                    ),
                    child: CustomPaint(
                      foregroundPainter: DashedBorderPainter(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.70),
                        radius: 16,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surface.withValues(alpha: 0.52),
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if ((_quickReturnBounds ?? _quickReturningBounds) case final bounds?
                when !_quickMorph.isCompleted || _quickReturningBounds != null)
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: QuickNoteMorphPainter(
                      progress: _quickMorph,
                      position: _quickPosition,
                      bounds: bounds,
                      surface: Theme.of(context).colorScheme.surface,
                      returning: _quickReturningBounds != null,
                    ),
                  ),
                ),
              ),
            if (_quickActive)
              ValueListenableBuilder<Offset>(
                valueListenable: _quickPosition,
                builder: (context, position, _) => QuickNoteLayer(
                  origin: position,
                  dragging: _quickDrag,
                  branchNames: _quickOpen && _c.hasBranches
                      ? [for (final branch in _c.branches) branch.name]
                      : null,
                  onSubmit: _quickSubmit,
                  onClose: _closeQuickNote,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
