import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/routine.dart' show weekdayLabels;
import '../../domain/task.dart';
import '../app_controller.dart';
import '../motion.dart';
import '../theme.dart';
import '../widgets/month_calendar.dart';
import 'app_dialog.dart';
import 'date_pick.dart' show atDefaultHour;
import 'task_form.dart';
import 'time_pick.dart';

/// 新建流程：**先问什么时候，再填内容**。
///
/// 日期不再是表单里的一行档位：绝大多数任务都有日期，把它挪到第一步，
/// 剩下的类型/工时/重要度才落进表单。两页住同一个 sheet 里——
/// 选完日期原地切页，不另弹一层；只有时刻那一层是往上叠的时间滚轮（与编辑
/// 页改时刻同一颗 [pickTime]）。
///
/// 第 1 页是月历（与日历弹窗共用 [MonthCalendar]，这里不打点）：点某天先问
/// 几点，确定才翻到第 2 页。时刻不设隐式默认——18:00 只是滚轮的起点，得
/// 人点一下『确定』；取消就退回月历，那天保持高亮。
/// 日期与时刻在第 2 页仍然看得见、改得动——『改日期』回月历只换日，沿用
/// 已经定下的时刻。
/// 『不排期』从"第四档"挪到标题行右侧，仍然是要显式点一下的那一档。
///
/// 选日期页按窗口居中，填内容页贴底。两个页面共享当前草稿。
Future<void> showCreateFlow(
  BuildContext context,
  AppController controller,
) async {
  final created = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    constraints: const BoxConstraints(),
    builder: (_) => _CreateFlowSheet(controller: controller),
  );
  if (created != true || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('已创建'), duration: Duration(seconds: 2)),
  );
}

class _CreateFlowSheet extends StatefulWidget {
  final AppController controller;

  const _CreateFlowSheet({required this.controller});

  @override
  State<_CreateFlowSheet> createState() => _CreateFlowSheetState();
}

class _CreateFlowSheetState extends State<_CreateFlowSheet> {
  final _titleCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _workCtrl = TextEditingController();

  /// true = 第 1 页（挑日期），false = 第 2 页（填内容）。
  bool _pickingWhen = true;

  /// 时刻问过没有：问过之后『改日期』只换日，不再弹一次——那一步要改的是
  /// 哪天，不是几点。
  bool _timeAsked = false;

  // 初值读设置里的『新任务默认开闹钟』——默认是关（普通提醒本来就响）。
  late TaskFormValue _value =
      TaskFormValue(alarm: widget.controller.settings.defaultTaskAlarm);
  bool _saving = false;

  /// 月历上高亮的那天（回第 1 页时保持选中，选的是哪天一目了然）。
  DateTime? _picked;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    _workCtrl.dispose();
    super.dispose();
  }

  /// 落定日期并翻到表单页。[when] 为 null = 不排期。
  void _enterForm(DateTime? when) {
    setState(() {
      _value = _value.copyWith(deadline: when, longTerm: when == null);
      _picked = when;
      _pickingWhen = false;
    });
  }

  /// 点某天：先问几点，确定才翻页。
  ///
  /// 取消 = 停在月历，那天仍是高亮——时刻和日期一样，落定要人自己点，不替
  /// 人拍 18:00 的板。问过一次之后再进来（『改日期』、或第 2 页点过时刻）
  /// 只换日，沿用原来那一刻。
  Future<void> _pickDay(DateTime day) async {
    // 先高亮再弹：时间滚轮盖住下半屏时，人还得看得见自己点的是哪天。
    setState(() => _picked = day);
    final prev = _value.deadline;
    if (_timeAsked && prev != null) {
      _enterForm(
          DateTime(day.year, day.month, day.day, prev.hour, prev.minute));
      return;
    }
    final time = await pickTime(
      context,
      // 已经有过时刻（散件切开始型就地补的那一小时）就沿用它，别跳回 18:00。
      initial: TimeOfDay.fromDateTime(prev ?? atDefaultHour(day, _value.type)),
      // 滚轮盖住了月历，标题得自己说清是哪天。
      title: '${day.month}-${day.day} 周${weekdayLabels[day.weekday - 1]} 几点？',
    );
    if (time == null || !mounted) return;
    _timeAsked = true;
    _enterForm(
        DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  /// 第 2 页改时刻：弹时间选择器，落定即钉住——之后切类型不跟着换。
  Future<void> _pickTime() async {
    final deadline = _value.deadline;
    if (deadline == null) return;
    final picked = await pickTime(
      context,
      initial: TimeOfDay(hour: deadline.hour, minute: deadline.minute),
      title: _value.type == TaskType.fixed ? '开始时间' : '截止时间',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _timeAsked = true;
      _value = _value.copyWith(
        deadline: DateTime(deadline.year, deadline.month, deadline.day,
            picked.hour, picked.minute),
      );
    });
  }

  Future<void> _submit() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty || _saving) return;
    // 开始型不进调度、'长期'不估工时：两种都不传分钟数。
    // 截止型 + 按时长却空着：有截止让服务补 30；不排期这边自己补，
    // 否则"按时长"会被服务折回'长期'，用户选的那档就没了。
    final work = _value.type == TaskType.fixed || _value.longTerm
        ? null
        : (int.tryParse(_workCtrl.text.trim()) ?? (_value.isLoose ? 30 : null));
    setState(() => _saving = true);
    try {
      final task = await widget.controller.createTask(
        title: title,
        type: _value.type,
        deadline: _value.deadline,
        estimatedWorkMinutes: work,
        importance: _value.importance,
        description: _noteCtrl.text,
      );
      // 散件永不提醒（§7.0），标准档的截止型走软提醒（不摆那一行）——两种情况
      // 都别留一个用不上的标记。
      if (_value.alarm &&
          _value.alarmRowVisible(manualSort: widget.controller.isManualSort)) {
        await widget.controller.setTaskAlarm(task.id, enabled: true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('创建失败：$e')),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_pickingWhen) {
      return LayoutBuilder(
        builder: (context, constraints) => Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
            ),
            MediaQuery(
              data: MediaQuery.of(context).copyWith(size: constraints.biggest),
              child: AppDialog(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: constraints.maxWidth < 300 ? 8 : 16,
                    vertical: 12,
                  ),
                  child: _buildWhenPage(theme),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return BottomSheet(
      enableDrag: false, // 外层路由处理拖动关闭。
      backgroundColor: theme.bottomSheetTheme.modalBackgroundColor,
      elevation: theme.bottomSheetTheme.modalElevation,
      onClosing: () => Navigator.of(context).maybePop(),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: AnimatedSize(
          duration: Motion.settle,
          curve: Motion.standard,
          alignment: Alignment.topCenter,
          child: _buildFormPage(theme),
        ),
      ),
    );
  }

  Widget _buildWhenPage(ThemeData theme) {
    return LayoutBuilder(
      key: const ValueKey('when'),
      builder: (context, constraints) {
        // 月历之外还要摆下的：标题行、组件自己的页头与星期行、底部那行提示、
        // 上下内边距。可用高度不够时先压格子；压到 96 还是不够（键盘抬起来 +
        // 极矮的容器），整页可滚，不硬撑出溢出条。
        const chrome = 190.0;
        final gridMax = constraints.maxHeight.isFinite
            ? math.max(96.0, constraints.maxHeight - chrome)
            : null;
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('什么时候？', style: theme.textTheme.titleMedium),
                  ),
                  // 三无是少数派，但必须留一条路：桌面壳建三无只有这里
                  // （快记只在系统级悬浮把手上）。
                  TextButton(
                    onPressed: () => _enterForm(null),
                    child: const Text('不排期'),
                  ),
                ],
              ),
              MonthCalendar(
                selected: _picked,
                gridMaxHeight: gridMax,
                onPick: _pickDay,
              ),
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  '点某天，选个时刻，接着填内容',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFormPage(ThemeData theme) {
    // 问多少由档位与开关决定（§5.1）：无排序档只问标题和日期，标准档多问工时，
    // 重要度看设置里的『问重要度』（关掉时整个维度不参与，表单里就没有这一行）。
    // 『闹钟』不按档裁，按"这件会不会走到时点提醒"裁（见 alarmRowVisible）。
    final mode = widget.controller.scheduleMode;
    // 键盘起来后弹窗高度会缩：字段多的时候要能滚，别把『创建』挤出去。
    return SingleChildScrollView(
      key: const ValueKey('form'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TaskFormBody(
            value: _value,
            onChanged: (v) => setState(() => _value = v),
            titleCtrl: _titleCtrl,
            noteCtrl: _noteCtrl,
            workCtrl: _workCtrl,
            autofocusTitle: true,
            onSubmit: _submit,
            onEditTime: _pickTime,
            showWorkStrength: !mode.isManual,
            showImportance: widget.controller.askImportance,
            manualSort: mode.isManual,
            deadlineActions: [
              TextButton(
                onPressed: () => setState(() => _pickingWhen = true),
                child: const Text('改日期'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _value.title.trim().isEmpty || _saving ? null : _submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: AppColors.accent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              '✱ 创建',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
