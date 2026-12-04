import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/routine.dart';
import '../../domain/task.dart';
import '../app_controller.dart';
import '../motion.dart';
import '../theme.dart';
import '../widgets/month_calendar.dart';
import '../widgets/task_actions.dart';
import '../widgets/task_tile.dart';
import 'app_dialog.dart';
import 'date_pick.dart' show atDefaultHour, pickDateTime;
import 'routine_edit_dialog.dart' show routineSubtitle;

/// 六行网格之外还要摆下的高度：组件自己的页头与星期行、分隔线、输入行，再加
/// 当天列表最小的可见高度。键盘抬起后可用高度变小，网格按它再夹一道
/// （`build` 里传给 [MonthCalendar.gridMaxHeight]）。
const double _kNonGridHeight = 200;

/// 输入行尾那两颗按钮：M3 默认 48dp 见方，一行里横向吃掉近 100dp；收到 34dp。
final ButtonStyle _compactIcon = IconButton.styleFrom(
  minimumSize: const Size(34, 34),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: EdgeInsets.zero,
);

/// 当天列表按截止时刻排，例行规则的发生由单独的条目展示。
List<Task> _listTasks(List<Task> tasks, {required bool completed}) {
  return tasks
      .where((t) => t.isCompleted == completed && t.type != TaskType.routine)
      .toList()
    ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
}

/// 日历弹窗（ui-interaction.md §6.4）：
/// - 月历，有安排的日子打点：开始型 / 截止型 / 已经干完的三种点，色值随主题预设走
///   （§8 的日历点色板），一天最多三点；
/// - 点某天 → 当天列表从弹窗底部下滑展开（同一弹窗内联动，不叠层）；
/// - **长按某天** → 顶部升起一行输入，回车即在那天落一件（截止型 + 有截止）；
/// - 当天列表里**点条目改期**、**长按条目开菜单**（完成 / 推迟 / 编辑 / 废弃，
///   编辑走与别处同一张表单），改完调度自动重锚（决议 24：例行实例只读、
///   散件无日期不进日历——例行未落地前无需处理）。
Future<void> showCalendarDialog(
    BuildContext context, AppController controller) {
  return showDialog<void>(
    context: context,
    builder: (_) => _CalendarDialog(controller: controller),
  );
}

class _CalendarDialog extends StatefulWidget {
  final AppController controller;

  const _CalendarDialog({required this.controller});

  @override
  State<_CalendarDialog> createState() => _CalendarDialogState();
}

class _CalendarDialogState extends State<_CalendarDialog> {
  final _cardKey = GlobalKey();
  double? _initialCardHeight;
  DateTime? _selected;
  Map<DateTime, List<Task>>? _tasksByDay;
  final _occurrencesByDay = <DateTime, List<RoutineOccurrence>>{};

  /// 当天列表顶部那行输入框是否升起（长按某天进来，加完或取消就收）。
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  /// 弹窗是独立路由，不随侧边栏重建：任务在里面被改（改期、菜单里的完成 / 编辑 /
  /// 废弃）之后，当天列表与月历上的点都得自己跟一次。
  void _onChanged() {
    if (!mounted) return;
    setState(() {
      _tasksByDay = null;
      _occurrencesByDay.clear();
    });
  }

  Map<DateTime, List<Task>> _indexTasks() {
    final index = <DateTime, List<Task>>{};
    for (final task in widget.controller.tasks) {
      final deadline = task.deadline;
      if (deadline == null) continue;
      final day = DateTime(deadline.year, deadline.month, deadline.day);
      (index[day] ??= []).add(task);
    }
    return index;
  }

  List<Task> _tasksOf(DateTime day) =>
      (_tasksByDay ??= _indexTasks())[day] ?? const [];

  List<RoutineOccurrence> _routinesOf(DateTime day) => _occurrencesByDay
      .putIfAbsent(day, () => widget.controller.occurrencesOn(day));

  DayDots _dotsOf(DateTime day) {
    final tasks = _tasksOf(day);
    return DayDots(
      start:
          _routinesOf(day).isNotEmpty ||
          tasks.any((task) => !task.isCompleted && task.type != TaskType.flex),
      deadline: tasks.any(
        (task) => !task.isCompleted && task.type == TaskType.flex,
      ),
      done: tasks.any((task) => task.isCompleted),
    );
  }

  void _selectDay(DateTime day, {bool adding = false}) {
    if (adding) HapticFeedback.selectionClick();
    final card = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    setState(() {
      _initialCardHeight ??= card?.size.height;
      _selected = day;
      _adding = adding;
    });
  }

  Future<void> _submitAdd(String title, TaskType type) async {
    final text = title.trim();
    final day = _selected;
    if (text.isEmpty || day == null) return;
    setState(() => _adding = false); // 输入行先收，键盘随之落下
    await widget.controller.createTask(
      title: text,
      type: type,
      // 时刻跟着类型走（截止 18:00 / 开始 12:00）——这一行不问时刻，落点只能
      // 取默认；默认值仍与新建流程那颗滚轮的起点同一处（[atDefaultHour]）。
      deadline: atDefaultHour(day, type),
    );
    _onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.of(context).size;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final availableH = size.height - keyboard;

    return AppDialog(
      centeredHeight: _initialCardHeight,
      child: Column(
        key: _cardKey,
        mainAxisSize: MainAxisSize.min,
        children: [
          MonthCalendar(
            selected: _selected,
            dots: _dotsOf,
            onPick: _selectDay,
            onLongPress: (day) => _selectDay(day, adding: true),
            // 切月清空当天选中（§6.4）：展开的当天列表收回去。
            onMonthChanged: (_) => setState(() {
              _selected = null;
              _adding = false;
            }),
            gridMaxHeight: availableH - _kNonGridHeight,
          ),
          const Divider(height: 1),
          Flexible(
            child: AnimatedSize(
              duration: Motion.settle,
              curve: Motion.standard,
              alignment: Alignment.topCenter,
              child: _selected == null
                  ? Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        '点某天看安排，长按某天加一件',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : _DayList(
                      tasks: _tasksOf(_selected!),
                      occurrences: _routinesOf(_selected!),
                      controller: widget.controller,
                      adding: _adding,
                      onCreate: _submitAdd,
                      onCancelAdd: () => setState(() => _adding = false),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayList extends StatelessWidget {
  final List<Task> tasks;
  final List<RoutineOccurrence> occurrences;
  final AppController controller;

  /// 顶部输入行是否升起（长按某天进来）。
  final bool adding;
  final void Function(String title, TaskType type) onCreate;
  final VoidCallback onCancelAdd;

  const _DayList({
    required this.tasks,
    required this.occurrences,
    required this.controller,
    required this.adding,
    required this.onCreate,
    required this.onCancelAdd,
  });

  @override
  Widget build(BuildContext context) {
    final open = _listTasks(tasks, completed: false);
    // 已完成件排末尾、不可点（与月历完成点同一条口径，不按今天划线）。
    final done = _listTasks(tasks, completed: true);

    if (open.isEmpty && done.isEmpty && occurrences.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (adding) _AddRow(onSubmit: onCreate, onCancel: onCancelAdd),
          if (!adding)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text('这一天没有安排',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (adding) _AddRow(onSubmit: onCreate, onCancel: onCancelAdd),
        // 条目多了要能滚：输入行吃掉的高度不能让列表溢出（弹窗高度有上限）。
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
            children: [
              for (final o in occurrences)
                Card(
                  margin: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 3),
                  child: ListTile(
                    dense: true,
                    leading:
                        Icon(Icons.repeat, size: 18, color: AppColors.accent),
                    title: Text(o.routine.title, maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    subtitle: Text(routineSubtitle(context, o.routine)),
                    trailing:
                        const Text('例行', style: TextStyle(fontSize: 11.5)),
                    onTap: () async {
                      Navigator.of(context).pop();
                      controller.focusRoutineInSettings(o.routine.id);
                    },
                  ),
                ),
              for (final t in open)
                TaskTile(
                  controller: controller,
                  task: t,
                  // 当天列表里时间才是新信息（日期整页都在说）——同款时间签。
                  trail: TileTrail.time,
                  onTap: () async {
                    final dt = await pickDateTime(context,
                        initial: t.deadline, title: '改期到哪天？');
                    if (dt == null) return;
                    await controller.updateTask(t.id, deadline: dt);
                  },
                  // 点按是改期（这一页的主动作），长按才给其余动作：完成 / 推迟 /
                  // 编辑 / 废弃。日历里没有"最前"这个序，所以菜单里也不给插队。
                  onLongPress: () =>
                      showTaskMenu(context, controller, t,
                          kind: TaskMenuKind.calendar),
                ),
              for (final t in done) _DoneRow(task: t),
            ],
          ),
        ),
      ],
    );
  }
}

/// 当天列表顶部那一行：敲标题、回车即落账（§6.4）。
///
/// 行首那颗按钮是**类型开关**（默认「截止」）。原来这里是日期标签——日期已经在
/// 月历上选过、那一格还亮着，写在这里是重复；同一块地方不如拿来多给一个判断。
class _AddRow extends StatefulWidget {
  final void Function(String title, TaskType type) onSubmit;
  final VoidCallback onCancel;

  const _AddRow({
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<_AddRow> createState() => _AddRowState();
}

class _AddRowState extends State<_AddRow> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();

  /// 这一件落成什么类型。**每一件都从「截止」开始**：输入行每次升起都是新的
  /// `_AddRowState`，初值就是这个字段——不记上一件的选择，省得混着加的时候猜错。
  TaskType _type = TaskType.flex;

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() => widget.onSubmit(_ctrl.text, _type);

  void _toggleType() {
    HapticFeedback.selectionClick();
    setState(() {
      _type = _type == TaskType.flex ? TaskType.fixed : TaskType.flex;
    });
    // 换类型不该把键盘收走：焦点还给输入框，接着敲标题。
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Row(
        children: [
          _TypeChip(type: _type, onTap: _toggleType),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _ctrl,
              focusNode: _focus,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                isDense: true,
                hintText: '加一件，回车确认',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          IconButton(
            tooltip: '取消',
            visualDensity: VisualDensity.compact,
            style: _compactIcon,
            icon: const Icon(Icons.close, size: 18),
            onPressed: widget.onCancel,
          ),
          IconButton(
            tooltip: '加在这一天',
            visualDensity: VisualDensity.compact,
            style: _compactIcon,
            icon: const Icon(Icons.check),
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

/// 类型开关：显示「截止」或「开始」，点一下换另一个。
///
/// 文字取**日历点色**（橙 = 开始、靛蓝 = 截止，见 ui-interaction.md §8 的色板）：
/// 月历格子里那颗粒子、当天列表的时间签已经是这套语言，这里再讲一遍不用学第二套；
/// 切到「开始」时颜色由靛蓝变橙，本身就是"分类刚改过"的反馈。字号与时间签同档
/// （11.5）——它是这一行里的标签，不是主按钮。
class _TypeChip extends StatelessWidget {
  final TaskType type;
  final VoidCallback onTap;

  const _TypeChip({required this.type, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dots = AppColors.preset.dotsFor(Theme.of(context).brightness);
    final fixed = type == TaskType.fixed;
    final color = fixed ? dots.start : dots.deadline;
    final label = fixed ? '开始' : '截止';

    return Semantics(
      button: true,
      label: '任务类型：$label，点按切换',
      // 按钮自己会念一遍，别再让里面那个 Text 叠一句「截止 button」。
      excludeSemantics: true,
      child: Material(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.40)),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 当天列表里的已完成件：勾 + 删除线 + "已完成"，**不可点**——改期对已经
/// 干完的活没有意义，要恢复去已完成页。
class _DoneRow extends StatelessWidget {
  final Task task;

  const _DoneRow({required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 勾用日历上那颗完成色（3.6:1，图形元素够用）；"已完成"三个字仍取正文灰——
    // 11.5px 的文字要 4.5:1，完成色那档偏淡。
    final done = AppColors.preset.dotsFor(theme.brightness).done;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
        child: Row(
          children: [
            Icon(Icons.check_circle, size: 16, color: done),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                task.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: theme.colorScheme.onSurfaceVariant,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text('已完成',
                style: TextStyle(
                    fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
